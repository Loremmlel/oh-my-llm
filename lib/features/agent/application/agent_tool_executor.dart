import 'dart:async';
import 'dart:convert';

import 'package:oh_my_llm/core/llm/llm_content.dart';
import 'package:oh_my_llm/core/utils/app_utils.dart';
import 'package:oh_my_llm/features/agent/application/agent_context.dart';
import 'package:oh_my_llm/features/agent/application/agent_harness.dart';
import 'package:oh_my_llm/features/agent/application/agent_model.dart';
import 'package:oh_my_llm/features/agent/application/agent_script_context.dart';
import 'package:oh_my_llm/features/agent/data/sqlite_agent_store.dart';
import 'package:oh_my_llm/features/agent/domain/agent_context_batch.dart';
import 'package:oh_my_llm/features/agent/domain/agent_models.dart';
import 'package:oh_my_llm/features/agent/domain/agent_story_state.dart';

class AgentLimits {
  const AgentLimits({
    this.totalModelCalls = 24,
    this.mainRounds = 12,
    this.childRounds = 12,
    this.totalToolCalls = 64,
    this.children = 10,
    this.concurrentChildren = 2,
    this.duration = const Duration(minutes: 10),
  });
  final int totalModelCalls,
      mainRounds,
      childRounds,
      totalToolCalls,
      children,
      concurrentChildren;
  final Duration duration;
}

class AgentToolExecutor {
  AgentToolExecutor({
    required this.store,
    required this.workspace,
    required this.roleModels,
    required this.limits,
    required this.executeChild,
    required this.checkCancelled,
  });
  final SqliteAgentStore store;
  AgentWorkspace workspace;
  final Map<AgentRole, AgentModel> roleModels;
  final AgentLimits limits;
  final _children = <String, _Child>{};
  late AgentWorkspace beforeRound;
  String? rootId;
  final _waiting = <String>{};
  final _reviewDocuments = <String, AgentDocument>{};
  final _reviewResults = <String, ({bool approved, String feedback})>{};
  final _approvedDocuments = <String, AgentDocument>{};
  final _characterCards = <String, String>{};
  final _characterStates = <String, AgentStoryState>{};
  final _stateBindings = <String, AgentStoryRound>{};
  final void Function() checkCancelled;
  final Future<AgentRunRecord> Function(AgentRunRecord, List<LlmInputItem>)
  executeChild;
  Future<void> waitForChildren() =>
      Future.wait(_children.values.map((child) => child.future));
  bool needsReview(String id) => _reviewDocuments.containsKey(id);
  String? reviewFeedback(String id) => _reviewResults[id]?.feedback;
  Future<List<Object?>> collectChildren(String ownerId) async {
    final results = <Object?>[];
    for (final child
        in _children.values
            .where(
              (child) => child.record.parentId == ownerId && !child.collected,
            )
            .toList()) {
      final finished = await _waitFor(ownerId, child);
      checkCancelled();
      results.add(_childResult(finished));
    }
    return results;
  }

  AgentRunRecord newRunRecord(
    String prompt,
    AgentRole role, {
    String? parentId,
    AgentContextBatch? summaryBatch,
  }) => AgentRunRecord(
    id: generateEntityId(),
    workspaceId: workspace.id,
    request: AgentRunRequestSnapshot(
      modelId: modelFor(role).id,
      modelLabel: modelFor(role).label,
      tools: agentToolsFor(role),
    ),
    prompt: prompt,
    role: role,
    parentId: parentId,
    summaryBatch: summaryBatch,
    rootRunId: parentId == null ? null : rootId,
    startedAt: DateTime.now(),
  );

  Future<LlmToolResult> executeTool(
    LlmToolCall call,
    AgentRunRecord owner,
  ) async {
    try {
      final allowed = agentToolsFor(owner.role);
      final definition = allowed
          .where((tool) => tool.name == call.name)
          .firstOrNull;
      if (definition == null) {
        throw const AgentWorkspaceException('该工具不存在或当前 Agent 无权调用。');
      }
      final properties = definition.parameters['properties']! as Map;
      if (!call.arguments.keys.every(properties.containsKey) ||
          !(definition.parameters['required']! as List).every(
            call.arguments.containsKey,
          )) {
        throw const AgentWorkspaceException('工具参数字段不匹配，拒绝缺失或额外字段。');
      }
      final adoptedRound = store.readStoryRound(workspace.id, owner.roundRunId);
      if (adoptedRound?.status == AgentStoryRoundStatus.committed &&
          call.name != 'collect_subagent') {
        throw const AgentWorkspaceException('本轮已交付，后续工具不再执行。');
      }
      final args = call.arguments;

      Object? output;
      switch (call.name) {
        case 'read_script':
          final script = _script(args.string('script_id'));
          output = {
            'script_id': script.id,
            'name': script.name,
            'fingerprint': agentScriptFingerprint(script),
            'content': script.content,
          };
        case 'record_script_progress':
          output = _recordScriptProgress(args);
        case 'read_story_state':
          output =
              (owner.role == AgentRole.state
                      ? _stateBindings[owner.id]!.beforeState
                      : _characterStates[owner.id] ??
                            store.readStoryState(workspace.id))
                  .toolData;
        case 'update_story_state':
          output = await _updateStoryState(owner, args);
        case 'commit_story_state':
          output = _commitStoryState(owner, args);
        case 'list_documents':
          output = [
            for (final doc in _workspaceDocuments(owner))
              {'id': doc.id, 'name': doc.name, 'kind': doc.kind.name},
          ];
        case 'read_document':
          final document = _workspaceDocuments(owner)
              .where((d) => d.name == args.string('name'))
              .firstOrNull;
          if (document == null) {
            throw const AgentWorkspaceException('当前作品中找不到这份资料。');
          }
          output = {'name': document.name, 'content': document.content};
        case 'write_document':
          output = _writeDocument(owner, args);
        case 'review_document':
          output = await _reviewDocument(owner, args);
        case 'submit_review':
          if (!_reviewDocuments.containsKey(owner.id)) {
            throw const AgentWorkspaceException('没有绑定待审稿件。');
          }
          _reviewResults[owner.id] = (
            approved: args.boolean('approved'),
            feedback: args.string('feedback'),
          );
          output = {'submitted': true};
        case 'spawn_subagent':
        case 'spawn_character':
          output = await _spawnSubagent(call, owner, args);
        case 'collect_subagent':
          output = await _collectSubagent(owner, args);
      }
      return LlmToolResult(
        callId: call.callId,
        name: call.name,
        output: jsonEncode(output),
      );
    } on AgentWorkspaceException catch (error) {
      return LlmToolResult(
        callId: call.callId,
        name: call.name,
        output: jsonEncode({'error': error.message}),
        isError: true,
      );
    }
  }

  Map<String, Object?> _recordScriptProgress(Map<String, Object?> args) {
    final script = _script(args.string('script_id'));
    final fingerprint = agentScriptFingerprint(script);
    final hasRead = workspace.history.whereType<LlmToolResult>().any((item) {
      if (item.name != 'read_script' || item.isError) return false;
      final value = jsonDecode(item.output);
      return value is Map &&
          value['script_id'] == script.id &&
          value['fingerprint'] == fingerprint;
    });
    if (!hasRead) {
      throw const AgentWorkspaceException('请先读取当前剧本全文，再记录备忘。');
    }
    final progress = validateAgentScriptProgress(
      document: script,
      status: args.string('status'),
      notes: args.string('notes'),
      sourceRoundIds: args['source_round_ids'],
      rounds: storyRounds,
    );
    workspace = workspace.copyWith(
      scriptProgress: {...workspace.scriptProgress, script.id: progress},
    );
    return {'script_id': script.id, ...progress.toJson(), 'saved': true};
  }

  Future<Map<String, Object?>> _updateStoryState(
    AgentRunRecord owner,
    Map<String, Object?> args,
  ) async {
    final document = store.readDocument(workspace.id, args.string('name'));
    if (document == null || document.kind != AgentDocumentKind.document) {
      throw const AgentWorkspaceException('请先保存审查通过的普通正文，再提供文档名。');
    }
    if (_approvedDocuments[owner.id] != document) {
      throw const AgentWorkspaceException(
        '当前稿件尚未通过审查，请先调用 review_document；修改后需重新审查。',
      );
    }
    final existing = store.readStoryRound(workspace.id, owner.roundRunId);
    if (existing != null &&
        existing.writerRunId !=
            (owner.role == AgentRole.writer ? owner.id : null)) {
      throw const AgentWorkspaceException('该轮正文已由另一任务绑定，请重试原状态任务或放弃本轮。');
    }
    final selected =
        existing ??
        AgentStoryRound(
          id: owner.roundRunId,
          writerRunId: owner.role == AgentRole.writer ? owner.id : null,
          beforeWorkspace: beforeRound,
          document: document,
          beforeState: store.readStoryState(workspace.id),
          stateAgentId: '',
        );
    if (selected.document != document) {
      throw const AgentWorkspaceException('本轮已绑定正文，请先放弃本轮再重新写作。');
    }
    // 先保存待更新轮次，模型不可用或预算耗尽时仍可单独重试。
    if (existing == null) store.prepareStoryRound(selected);
    return updateStory(selected, owner);
  }

  Map<String, Object?> _commitStoryState(
    AgentRunRecord owner,
    Map<String, Object?> args,
  ) {
    final operations = args['operations'];
    if (operations is! List) {
      throw const AgentWorkspaceException('operations 必须是数组。');
    }
    final binding = _stateBindings[owner.id];
    if (binding == null || binding.id != owner.roundRunId) {
      throw const AgentWorkspaceException('状态任务没有绑定正文。');
    }
    checkCancelled();
    final saved = store.commitStoryRound(
      workspace.id,
      binding.id,
      owner.id,
      operations.map(AgentStateOperation.fromJson).toList(),
    );
    return _storyResult(saved);
  }

  Map<String, Object?> _writeDocument(
    AgentRunRecord owner,
    Map<String, Object?> args,
  ) {
    final adopted = store.readStoryRound(workspace.id, owner.roundRunId);
    if (adopted != null && adopted.document.name == args.string('name')) {
      throw const AgentWorkspaceException(
        '本轮正文已选定，不能在状态更新后继续改写。需要重写时先撤回或放弃本轮。',
      );
    }
    final currentDocument = store.readDocument(
      workspace.id,
      args.string('name'),
    );
    if (currentDocument != null &&
            currentDocument.kind != AgentDocumentKind.document ||
        workspace.references.any((d) => d.name == args.string('name'))) {
      throw const AgentWorkspaceException('世界书、人物卡和剧本只能由用户编辑；请将修改建议保存为普通文档。');
    }
    checkCancelled();
    final document = store.writeDocument(
      workspace.id,
      args.string('name'),
      args.string('content'),
      sourceRunId: owner.id,
    );
    return {'name': document.name, 'saved': true};
  }

  Future<Map<String, Object?>> _reviewDocument(
    AgentRunRecord owner,
    Map<String, Object?> args,
  ) async {
    final document = store.readDocument(workspace.id, args.string('name'));
    if (document == null || document.kind != AgentDocumentKind.document) {
      throw const AgentWorkspaceException('找不到待审查的普通文档。');
    }
    final task = args.string('task');
    _approvedDocuments.remove(owner.id);
    _checkChildBudget();
    final reviewer = newRunRecord(task, AgentRole.reviewer, parentId: owner.id);
    _reviewDocuments[reviewer.id] = document;
    final child = _launch(reviewer, [
      ..._childContext(AgentRole.reviewer),
      LlmTextMessage(
        role: LlmRole.user,
        text:
            '审查要求：$task\n当前待审稿：\n${agentDocumentText(document)}\n必须调用 submit_review 提交结论。',
      ),
    ]);
    final finished = await _waitFor(owner.id, child);
    final verdict = _reviewResults[reviewer.id];
    if (finished.status != AgentRunStatus.completed || verdict == null) {
      throw AgentWorkspaceException('审查未完成：${finished.error}');
    }
    if (verdict.approved) {
      _approvedDocuments[owner.id] = document;
    } else {
      _approvedDocuments.remove(owner.id);
    }
    return {
      'task_id': reviewer.id,
      'approved': verdict.approved,
      'feedback': verdict.feedback,
    };
  }

  Future<Map<String, Object?>> _spawnSubagent(
    LlmToolCall call,
    AgentRunRecord owner,
    Map<String, Object?> args,
  ) async {
    final character = call.name == 'spawn_character';
    final role = character
        ? AgentRole.character
        : switch (args.string('role')) {
            'writer' => AgentRole.writer,
            'reviewer' => AgentRole.reviewer,
            _ => throw const AgentWorkspaceException(
              '不支持该子 Agent 角色；角色推演使用 spawn_character。',
            ),
          };
    final task = args.string('task');
    validateText(task, '子任务');
    _checkChildBudget();
    checkCancelled();
    final record = newRunRecord(task, role, parentId: owner.id);
    String? cardId;
    AgentStoryState? scopedState;
    if (character) {
      cardId = args.string('card_id');
      if (cardId.isNotEmpty &&
          !workspace.references.any(
            (d) => d.id == cardId && d.kind == AgentDocumentKind.characterCard,
          )) {
        throw const AgentWorkspaceException('请选择当前作品的人物卡 ID。');
      }
      final ids = args['state_row_ids'];
      final current = store.readStoryState(workspace.id);
      if (ids is! List ||
          ids.any(
            (id) => id is! String || !current.rows.any((r) => r.id == id),
          )) {
        throw const AgentWorkspaceException('状态行范围不合法。');
      }
      if (cardId.isEmpty &&
          !current.rows.any(
            (r) => r.table == AgentStateTable.characters && ids.contains(r.id),
          )) {
        throw const AgentWorkspaceException('没有人物卡时需绑定新人物的状态行。');
      }
      scopedState = AgentStoryState(
        revision: current.revision,
        rows: current.rows.where((r) => ids.contains(r.id)).toList(),
      );
      _characterCards[record.id] = cardId;
      _characterStates[record.id] = scopedState;
    }
    final child = _launch(record, [
      ..._childContext(role, cardId: cardId, state: scopedState),
      LlmTextMessage(role: LlmRole.user, text: task),
    ]);
    return args.boolean('background')
        ? {'task_id': record.id, 'status': 'running'}
        : _childResult(await _waitFor(owner.id, child));
  }

  Future<Map<String, Object?>> _collectSubagent(
    AgentRunRecord owner,
    Map<String, Object?> args,
  ) async {
    final child = _children[args.string('task_id')];
    final wait = args.boolean('wait');
    if (child == null || child.record.parentId != owner.id) {
      throw const AgentWorkspaceException('子任务不属于本次主任务。');
    }
    if (wait) await _waitFor(owner.id, child);
    if (child.record.status != AgentRunStatus.running) {
      child.collected = true;
    }
    return _childResult(child.record);
  }

  Map<String, Object?> _storyResult(AgentStoryRound round) => {
    'saved': true,
    'round_id': round.id,
    'name': round.document.name,
    'state_revision': round.afterState!.revision,
    'changes': round.operations.map((op) => op.toJson()).toList(),
  };

  Future<Map<String, Object?>> updateStory(
    AgentStoryRound selected,
    AgentRunRecord owner,
  ) async {
    _checkChildBudget();
    checkCancelled();
    final record = newRunRecord(
      '根据「${selected.document.name}」更新剧情状态',
      AgentRole.state,
      parentId: owner.id,
    );
    final binding = store.prepareStoryRound(
      selected.copyWith(stateAgentId: record.id),
    );
    _stateBindings[record.id] = binding;
    final child = _launch(record, [
      ...buildAgentInitialContext(workspace, AgentRole.state),
      LlmTextMessage(
        role: LlmRole.user,
        text: jsonEncode({
          'round_id': binding.id,
          'state': binding.beforeState.toolData,
          'opening_or_instruction': binding.beforeWorkspace.draft,
          'approved_document': {
            'name': binding.document.name,
            'content': binding.document.content,
          },
        }),
      ),
    ])..collected = true;
    final finished = await _waitFor(owner.id, child);
    final saved = store.readStoryRound(workspace.id, selected.id)!;
    // 提交后停止或通知失败不能抹掉已经完成的事务。
    if (saved.status == AgentStoryRoundStatus.committed) {
      return _storyResult(saved);
    }
    throw AgentWorkspaceException('状态更新未保存：${finished.error} 正文已保留，可重试状态更新。');
  }

  AgentModel modelFor(AgentRole role) =>
      roleModels[role] ??
      (throw const AgentWorkspaceException('此职责的模型已不可用，请在模型与规则中应用可用模型。'));

  AgentContextBatch? get contextBatch => store.readContextBatch(workspace.id);
  List<AgentStoryRound> get storyRounds =>
      store.listStoryRounds(workspace.id, includeHistory: false);

  List<LlmInputItem> _childContext(
    AgentRole role, {
    String? cardId,
    AgentStoryState? state,
  }) => buildAgentChildContext(
    workspace,
    role,
    state: state ?? store.readStoryState(workspace.id),
    batch: contextBatch,
    rounds: storyRounds,
    characterCardId: cardId,
  );

  List<AgentDocument> _workspaceDocuments(AgentRunRecord owner) =>
      store
          .listDocuments(workspace.id)
          .where(
            (d) =>
                d.kind != AgentDocumentKind.script &&
                (owner.role != AgentRole.character ||
                    d.kind == AgentDocumentKind.worldBook ||
                    d.id == _characterCards[owner.id]),
          )
          .toList()
        ..sort((a, b) => a.id.compareTo(b.id));

  AgentDocument _script(String id) =>
      store
          .listDocuments(workspace.id)
          .where((d) => d.id == id && d.kind == AgentDocumentKind.script)
          .firstOrNull ??
      (throw const AgentWorkspaceException('当前作品没有该剧本，请使用目录中的 script_id。'));

  void _checkChildBudget() {
    if (_children.length >= limits.children ||
        _children.values
                .where(
                  (c) =>
                      c.record.status == AgentRunStatus.running &&
                      !_waiting.contains(c.record.id),
                )
                .length >=
            limits.concurrentChildren) {
      throw const AgentWorkspaceException('子任务数量或并发已达上限，请先收取任务。');
    }
  }

  _Child _launch(AgentRunRecord record, List<LlmInputItem> history) {
    final child = _Child(record);
    _children[record.id] = child;
    child.future = executeChild(record, history).then((value) {
      child.record = value;
      return value;
    });
    return child;
  }

  Future<AgentRunRecord> _waitFor(String ownerId, _Child child) async {
    _waiting.add(ownerId);
    try {
      return await child.future;
    } finally {
      _waiting.remove(ownerId);
      child.collected = true;
    }
  }

  Map<String, Object?> _childResult(AgentRunRecord record) => {
    'task_id': record.id,
    'status': record.status.name,
    if (record.role == AgentRole.writer &&
        record.status == AgentRunStatus.completed)
      'delivered_round_id': record.roundRunId
    else
      'content': record.content,
    'error': record.error,
  };

  void validateText(String text, String label) {
    if (text.trim().isEmpty || utf8.encode(text).length > 64 * 1024) {
      throw AgentWorkspaceException('$label不能为空且不能超过 64 KiB。');
    }
  }
}

class _Child {
  _Child(this.record);
  AgentRunRecord record;
  late Future<AgentRunRecord> future;
  bool collected = false;
}

extension on Map<String, Object?> {
  String string(String key) {
    final value = this[key];
    if (value is! String) throw AgentWorkspaceException('$key 必须是字符串。');
    return value;
  }

  bool boolean(String key) {
    final value = this[key];
    if (value is! bool) throw AgentWorkspaceException('$key 必须是布尔值。');
    return value;
  }
}
