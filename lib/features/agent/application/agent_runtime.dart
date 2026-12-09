import 'dart:async';
import 'dart:convert';

import 'package:oh_my_llm/core/llm/llm_call_control.dart';
import 'package:oh_my_llm/core/llm/llm_client.dart';
import 'package:oh_my_llm/core/llm/llm_content.dart';
import 'package:oh_my_llm/core/llm/llm_event.dart';
import 'package:oh_my_llm/core/llm/llm_history_conversion.dart';
import 'package:oh_my_llm/core/llm/llm_request.dart';
import 'package:oh_my_llm/features/agent/application/agent_context.dart';
import 'package:oh_my_llm/features/agent/application/agent_harness.dart';
import 'package:oh_my_llm/features/agent/application/agent_model.dart';
import 'package:oh_my_llm/features/agent/application/agent_script_context.dart';
import 'package:oh_my_llm/features/agent/application/agent_tool_executor.dart';
import 'package:oh_my_llm/features/agent/data/sqlite_agent_store.dart';
import 'package:oh_my_llm/features/agent/domain/agent_context_batch.dart';
import 'package:oh_my_llm/features/agent/domain/agent_models.dart';
import 'package:oh_my_llm/features/agent/domain/agent_story_state.dart';

export 'package:oh_my_llm/features/agent/application/agent_tool_executor.dart'
    show AgentLimits;

/// 一次用户任务及其子任务的 owner：循环、预算、取消与检查点集中在这里。
class AgentRuntime {
  static const streamRefreshInterval = Duration(milliseconds: 60);
  // UTF-8 字节保护独立于服务商 token 预算，必须给长推理及正文留出空间。
  static const _maxOutputBytes = 2 * 1024 * 1024;
  AgentRuntime({
    required this.client,
    required this.store,
    required AgentWorkspace workspace,
    required this.roleModels,
    this.limits = const AgentLimits(),
    required this.onUpdate,
  }) {
    _tools = AgentToolExecutor(
      store: store,
      workspace: workspace,
      roleModels: roleModels,
      limits: limits,
      executeChild: _execute,
      checkCancelled: _checkCancelled,
    );
  }
  late final AgentToolExecutor _tools;
  final SqliteAgentStore store;
  final Map<AgentRole, AgentModel> roleModels;
  final AgentLimits limits;
  AgentWorkspace get workspace => _tools.workspace;
  set workspace(AgentWorkspace value) => _tools.workspace = value;
  final LlmClient client;
  final void Function(AgentRunRecord) onUpdate;
  final _controls = <LlmCallControl>{};

  final _unsavedRecords = <String, AgentRunRecord>{};
  List<AgentRunRecord> get unsavedRecords =>
      List.unmodifiable(_unsavedRecords.values);
  final _cancelled = Completer<void>();
  int _modelCalls = 0, _toolCalls = 0;
  bool _started = false, _timedOut = false;

  List<LlmInputItem> _canonicalHistory = [];
  int _appendStart = 0;

  String _preservedDraft = '';

  bool get isCancelled => _cancelled.isCompleted;

  void _checkCancelled() {
    if (isCancelled) {
      throw const LlmException('运行已取消', kind: LlmFailureKind.cancelled);
    }
  }

  void cancel() {
    if (isCancelled) return;
    _cancelled.complete();
    for (final control in _controls.toList()) {
      control.cancel();
    }
  }

  Future<AgentRunRecord> run(String prompt, {AgentRunRecord? retryRun}) async {
    if (_started) throw StateError('运行器不能复用');
    _tools.validateText(prompt, '任务');
    if (store.latestStoryRound(workspace.id)?.status ==
        AgentStoryRoundStatus.pending) {
      throw const AgentWorkspaceException('请先重试状态更新或放弃未完成轮次。');
    }
    _started = true;
    _preservedDraft = retryRun == null ? '' : workspace.draft;
    final timer = Timer(limits.duration, () {
      _timedOut = true;
      cancel();
    });
    try {
      workspace = refreshAgentWorkspace(
        workspace,
        store.listDocuments(workspace.id),
      );
      workspace = workspace.copyWith(
        history: convertLlmHistory(
          workspace.history,
          _tools.modelFor(AgentRole.coordinator).target,
        ),
      );
      _tools.beforeRound = workspace.copyWith(draft: prompt);
      _canonicalHistory = workspace.history;
      final batch = _tools.contextBatch;
      final history = buildAgentMainContext(workspace, batch: batch);
      _appendStart = history.length;
      final documents = store.listDocuments(workspace.id);
      history.addAll(
        agentScriptUpdates(workspace, documents, full: batch?.active ?? false),
      );
      final catalog = agentScriptCatalog(documents);
      workspace = workspace.copyWith(
        knownScripts: catalog,
        scriptProgress: {
          for (final entry in workspace.scriptProgress.entries)
            if (catalog[entry.key] == entry.value.fingerprint)
              entry.key: entry.value,
        },
      );
      history.add(agentStateMessage(store.readStoryState(workspace.id)));
      history.add(LlmTextMessage(role: LlmRole.user, text: prompt));
      final record =
          (retryRun ?? _tools.newRunRecord(prompt, AgentRole.coordinator))
              .copyWith(
                status: AgentRunStatus.running,
                error: '',
                recovery: AgentRunRecovery(
                  beforeWorkspace: _tools.beforeRound,
                  historyEnd: retryRun?.recovery.historyEnd,
                ),
                request: AgentRunRequestSnapshot(
                  modelId: _tools.modelFor(AgentRole.coordinator).id,
                  modelLabel: _tools.modelFor(AgentRole.coordinator).label,
                  tools: agentToolsFor(AgentRole.coordinator),
                  inputHistory: retryRun?.request.inputHistory,
                ),
              );
      _tools.rootId = record.id;
      return await _execute(record, history);
    } finally {
      timer.cancel();
      cancel();
      // 子任务必须回到终态，主任务结束后不能遗留后台调用。
      await _tools.waitForChildren();
    }
  }

  Future<AgentRunRecord> _execute(
    AgentRunRecord record,
    List<LlmInputItem> history,
  ) => _RunExecution(this, record, history).run();

  Future<LlmResult> _request(
    LlmRequest request,
    void Function(String, String) onText,
  ) async {
    final control = LlmCallControl();
    _controls.add(control);
    final done = Completer<LlmResult>();
    final text = StringBuffer(), reasoning = StringBuffer();
    LlmResult? result;
    StreamSubscription<LlmEvent>? subscription;
    Timer? refresh;
    var bytes = 0;
    void fail(Object error, [StackTrace? stack]) {
      if (!done.isCompleted) done.completeError(error, stack);
    }

    final remove = control.onCancel(() {
      // 共享流正常关闭也释放句柄；只有整树取消才应打断当前等待。
      if (isCancelled) {
        fail(const LlmException('调用已取消', kind: LlmFailureKind.cancelled));
      }
    });
    try {
      _checkCancelled();
      subscription = client
          .streamCompletion(request, control: control)
          .listen(
            (event) {
              if (done.isCompleted) return;
              if (event is LlmCompleted) {
                result = event.result;
                return;
              }
              if (event is! LlmTextDelta) return;
              bytes +=
                  utf8.encode(event.contentDelta).length +
                  utf8.encode(event.reasoningDelta).length;
              if (bytes > _maxOutputBytes) {
                fail(const _Limit('单次输出超过 2 MiB。'));
                return;
              }
              text.write(event.contentDelta);
              reasoning.write(event.reasoningDelta);
              refresh ??= Timer(streamRefreshInterval, () {
                refresh = null;
                if (!done.isCompleted) {
                  onText(text.toString(), reasoning.toString());
                }
              });
            },
            onError: fail,
            onDone: () {
              if (done.isCompleted) return;
              if (result == null) {
                fail(const AgentWorkspaceException('模型流结束但没有权威终态。'));
              } else if (utf8.encode(result!.content).length +
                      utf8.encode(result!.reasoningContent).length >
                  _maxOutputBytes) {
                fail(const _Limit('单次输出超过 2 MiB。'));
              } else {
                done.complete(result!);
              }
            },
          );
      return await done.future;
    } finally {
      refresh?.cancel();
      if (text.isNotEmpty || reasoning.isNotEmpty) {
        onText(text.toString(), reasoning.toString());
      }
      remove();
      _controls.remove(control);
      control.cancel();
      if (subscription != null) {
        unawaited(subscription.cancel().catchError((Object _) {}));
      }
    }
  }

  Future<AgentRunRecord> retryStory(AgentStoryRound round) async {
    if (_started) throw StateError('运行器不能复用');
    _started = true;
    if (round.status != AgentStoryRoundStatus.pending ||
        round.beforeWorkspace.id != workspace.id) {
      throw const AgentWorkspaceException('没有本作品可重试的状态更新。');
    }
    _tools.beforeRound = round.beforeWorkspace;
    _tools.rootId = round.id;
    var record = store.loadRun(workspace.id, round.id)!;
    final timer = Timer(limits.duration, () {
      _timedOut = true;
      cancel();
    });
    final history = [...workspace.history];
    try {
      record = record.copyWith(status: AgentRunStatus.running, error: '');
      store.checkpoint(record);
      onUpdate(record);
      final writer = round.writerRunId == null
          ? record
          : store.loadRun(workspace.id, round.writerRunId!)!;
      final result = await _tools.updateStory(round, writer);
      history.add(
        LlmTextMessage(
          role: LlmRole.user,
          text: '应用已重试状态更新，采用的正式正文及状态版本如下：${jsonEncode(result)}',
        ),
      );
      history.add(agentProseMessage(round));
      if (writer.id != record.id) {
        store.checkpoint(
          writer.copyWith(
            status: AgentRunStatus.completed,
            content: round.document.content,
            error: '',
          ),
        );
      }
      record = record.copyWith(
        status: AgentRunStatus.completed,
        error: '',
        content: round.document.content,
      );
    } catch (error) {
      record = record.copyWith(
        status: isCancelled ? AgentRunStatus.cancelled : AgentRunStatus.failed,
        error: error is AgentWorkspaceException
            ? error.message
            : '状态更新失败，正文已保留，请重试或放弃本轮。',
      );
    } finally {
      timer.cancel();
      cancel();
      await _tools.waitForChildren();
    }
    workspace = workspace.copyWith(history: history);
    record = record.copyWith(
      // 重试没有调用主模型，保留其原实际输入，不能用当前上下文投影覆盖。
      recovery: record.recovery.copyWith(historyEnd: history.length),
      steps: [
        ...record.steps,
        AgentStep(
          label: '重试状态更新',
          kind: AgentStepKind.tool,
          isError: record.status != AgentRunStatus.completed,
          content: jsonEncode({
            'arguments': {'name': round.document.name},
            'result': record.error.isEmpty ? record.content : record.error,
          }),
        ),
      ],
    );
    try {
      store.checkpoint(record, workspace: workspace);
    } catch (_) {
      _unsavedRecords[record.id] = record;
      record = record.copyWith(error: '${record.error}\n执行记录未能保存，请修复存储后重试保存。');
    }
    onUpdate(record);
    return record;
  }

  Future<AgentRunRecord> summarize(AgentContextBatch batch) async {
    if (_started) throw StateError('运行器不能复用');
    _started = true;
    final committed = _tools.storyRounds.reversed
        .where((r) => r.status == AgentStoryRoundStatus.committed)
        .toList();
    final current = _tools.contextBatch;
    final previous = current != null && current.active && current.id != batch.id
        ? current
        : null;
    final covered = previous?.roundIds.length ?? 0;
    if (batch.roundIds.isEmpty ||
        batch.roundIds.length > committed.length ||
        Iterable<int>.generate(batch.roundIds.length)
            .any((i) => committed[i].id != batch.roundIds[i]) ||
        (previous != null &&
            (covered >= batch.roundIds.length ||
                Iterable<int>.generate(covered)
                    .any((i) => previous.roundIds[i] != batch.roundIds[i]))) ||
        (current?.id == batch.id &&
            current?.status == AgentContextBatchStatus.invalidated)) {
      throw const AgentWorkspaceException('累计压缩来源已失效，请重新选择。');
    }
    if (batch.historyEnd <= 0 ||
        batch.historyEnd > workspace.history.length ||
        store.loadRun(workspace.id, batch.roundIds.last)?.recovery.historyEnd !=
            batch.historyEnd) {
      throw const AgentWorkspaceException('压缩任务边界已失效，请重新选择。');
    }
    final rounds = committed.take(batch.roundIds.length).skip(covered).toList();
    workspace = refreshAgentWorkspace(
      workspace,
      store.listDocuments(workspace.id),
    );
    final timer = Timer(limits.duration, () {
      _timedOut = true;
      cancel();
    });
    try {
      var record = await _execute(
        _tools.newRunRecord(
          '累计压缩 ${batch.roundIds.length} 楼正文（新增 ${rounds.length} 楼）',
          AgentRole.summarizer,
          summaryBatch: batch,
        ),
        [
          ...buildAgentInitialContext(workspace, AgentRole.summarizer),
          const LlmTextMessage(
            role: LlmRole.user,
            text: '请将已有累计摘要与本次新增正文及写作指令合并为一份完整累计摘要。保留仍有效的事实、时间线、人物关系、未解决事项和写作约束，不要只总结新增部分。',
          ),
          ...agentSummaryMessages(previous),
          for (final round in rounds) ...[
            LlmTextMessage(
              role: LlmRole.user,
              text: '该楼写作输入：${round.beforeWorkspace.draft}',
            ),
            agentProseMessage(round),
          ],
        ],
      );
      if (record.status == AgentRunStatus.completed) {
        try {
          _checkCancelled();
          store.saveContextBatch(
            workspace.id,
            batch.copyWith(
              summary: record.content,
              summaryRunId: record.id,
              status: AgentContextBatchStatus.active,
            ),
          );
        } catch (_) {
          record = record.copyWith(
            status: isCancelled
                ? AgentRunStatus.cancelled
                : AgentRunStatus.failed,
            error: '摘要尚未应用，原输入范围与摘要保持不变。请重试总结。',
          );
          try {
            store.checkpoint(record);
          } catch (_) {
            _unsavedRecords[record.id] = record;
          }
          onUpdate(record);
        }
      }
      return record;
    } finally {
      timer.cancel();
      cancel();
    }
  }
}

class _Limit implements Exception {
  const _Limit(this.message);
  final String message;
}

int _historyBytes(List<LlmInputItem> items) => items.fold(
  0,
  (size, item) =>
      size +
      utf8.encode(switch (item) {
        LlmUserMessage() => throw UnsupportedError('Agent 尚未启用多模态输入'),
        LlmTextMessage() => item.text,
        LlmToolResult() => item.output,
        LlmAssistantTurn() => jsonEncode(
          item.replay?.items ??
              {
                'text': item.text,
                'calls': [
                  for (final call in item.toolCalls)
                    {
                      'id': call.callId,
                      'name': call.name,
                      'arguments': call.argumentsJson,
                    },
                ],
              },
        ),
      }).length,
);

class _RunExecution {
  _RunExecution(this.runtime, this.record, this.history);
  final AgentRuntime runtime;
  AgentRunRecord record;
  List<LlmInputItem> history;
  bool get main =>
      record.role == AgentRole.coordinator && record.parentId == null;
  void publish() {
    if (main) {
      runtime.workspace = runtime.workspace.copyWith(
        history: [
          ...runtime._canonicalHistory,
          ...history.skip(runtime._appendStart),
        ],
        draft: runtime._preservedDraft,
      );
      record = record.copyWith(
        request: record.request.copyWith(inputHistory: history),
        recovery: record.recovery.copyWith(
          historyEnd: runtime.workspace.history.length,
        ),
      );
    } else {
      record = record.copyWith(childHistory: history);
    }
    runtime.store.checkpoint(
      record,
      workspace: main ? runtime.workspace : null,
    );
    runtime._unsavedRecords.remove(record.id);
    runtime.onUpdate(record);
  }

  Future<AgentRunRecord> run() async {
    try {
      publish();
      final rounds = main
          ? runtime.limits.mainRounds
          : runtime.limits.childRounds;
      for (var round = 0; round < rounds; round++) {
        final (result, turn) = await _callModelRound();
        if (result.stopKind == LlmStopKind.toolCalls) {
          await _executeToolBatch(turn);
          final adopted = main || record.role == AgentRole.writer
              ? runtime.store.readStoryRound(
                  runtime.workspace.id,
                  record.roundRunId,
                )
              : null;
          if (adopted?.status == AgentStoryRoundStatus.committed) {
            // 先闭合本层工具往返，再追加可独立选择的正式正文。
            if (main) history.add(agentProseMessage(adopted!));
            record = record.copyWith(
              status: AgentRunStatus.completed,
              content: adopted!.document.content,
            );
            publish();
            return record;
          }
          if (record.role == AgentRole.state &&
              runtime.store
                      .readStoryRound(runtime.workspace.id, record.roundRunId)
                      ?.status ==
                  AgentStoryRoundStatus.committed) {
            record = record.copyWith(
              status: AgentRunStatus.completed,
              content: '剧情状态已保存。',
            );
            publish();
            return record;
          }
          if (runtime._tools.reviewFeedback(record.id) case final feedback?) {
            record = record.copyWith(
              status: AgentRunStatus.completed,
              content: feedback,
            );
            publish();
            return record;
          }
          continue;
        }
        if (turn.toolCalls.isNotEmpty) {
          throw const AgentWorkspaceException('完成终态仍包含待处理工具调用。');
        }
        if (main) {
          final results = await runtime._tools.collectChildren(record.id);
          if (results.isNotEmpty) {
            // spawn 已返回 task_id；完成通知是新的上下文，不能伪造第二份同 ID 工具结果。
            history.add(
              LlmTextMessage(
                role: LlmRole.user,
                text: '应用收到了尚未收取的子任务结果，请评估后完成本次任务：\n${jsonEncode(results)}',
              ),
            );
            final adopted = runtime.store.readStoryRound(
              runtime.workspace.id,
              record.id,
            );
            if (adopted?.status == AgentStoryRoundStatus.committed) {
              history.add(agentProseMessage(adopted!));
              record = record.copyWith(
                status: AgentRunStatus.completed,
                content: adopted.document.content,
              );
              publish();
              return record;
            }
            publish();
            continue;
          }
        }
        if (result.content.trim().isEmpty) {
          throw const AgentWorkspaceException('模型返回空的完成结果，请检查模型与任务。');
        }
        if (runtime._tools.needsReview(record.id)) {
          throw const AgentWorkspaceException('审查 Agent 未提交明确结论。');
        }
        if (record.role == AgentRole.writer &&
            runtime.store
                    .readStoryRound(runtime.workspace.id, record.roundRunId)
                    ?.status !=
                AgentStoryRoundStatus.committed) {
          throw const AgentWorkspaceException('写作任务尚未完成审查与交付，候选稿已保留。');
        }
        if (record.role == AgentRole.state) {
          throw const AgentWorkspaceException('状态 Agent 没有提交状态，本轮尚未完成。');
        }
        if (main &&
            runtime.store
                    .readStoryRound(runtime.workspace.id, record.id)
                    ?.status ==
                AgentStoryRoundStatus.pending) {
          throw const AgentWorkspaceException('正文已保留，状态尚未保存。请重试状态更新或放弃本轮。');
        }
        record = record.copyWith(status: AgentRunStatus.completed);
        publish();
        return record;
      }
      throw const _Limit('模型循环轮数已达上限，已停止继续调用。');
    } catch (error) {
      final cancelled = runtime.isCancelled;
      record = record.copyWith(
        steps: [
          for (final step in record.steps)
            step.isRunning
                ? step.copyWith(isRunning: false, isError: true)
                : step,
        ],
        status: runtime._timedOut || error is _Limit
            ? AgentRunStatus.limitReached
            : cancelled
            ? AgentRunStatus.cancelled
            : AgentRunStatus.failed,
        error: runtime._timedOut
            ? '运行时间已达上限。'
            : cancelled
            ? '已停止，已保存的文档仍保留。'
            : error is AgentWorkspaceException
            ? error.message
            : error is _Limit
            ? error.message
            : error is LlmException
            ? '模型调用失败：${error.message}'
            : '运行或保存失败，请检查存储空间与服务配置。',
      );
      history = closePendingAgentTools(history);
      final committed = (main || record.role == AgentRole.writer)
          ? runtime.store.readStoryRound(
              runtime.workspace.id,
              record.roundRunId,
            )
          : null;
      if (committed?.status == AgentStoryRoundStatus.committed) {
        record = record.copyWith(
          status: AgentRunStatus.completed,
          error: '',
          content: committed!.document.content,
        );
        if (main &&
            !history.whereType<LlmTextMessage>().any(
              (m) => m.text == agentProseMessage(committed).text,
            )) {
          history.add(agentProseMessage(committed));
        }
        try {
          publish();
        } catch (_) {
          runtime._unsavedRecords[record.id] = record;
          runtime.onUpdate(record);
        }
        return record;
      }
      if (main) {
        history.add(
          LlmTextMessage(
            role: LlmRole.user,
            text:
                '应用记录：上次任务${record.status.name}。${record.error}后续任务请先核实文档当前内容。',
          ),
        );
        runtime.cancel();
      }
      try {
        publish();
      } catch (_) {
        record = record.copyWith(
          status: AgentRunStatus.failed,
          error: '${record.error}\n执行记录未能保存，当前显示的结果可能尚未持久化。',
        );
        runtime._unsavedRecords[record.id] = record;
        runtime.onUpdate(record);
      }
      return record;
    }
  }

  Future<(LlmResult, LlmAssistantTurn)> _callModelRound() async {
    runtime._checkCancelled();
    if (runtime._modelCalls >= runtime.limits.totalModelCalls) {
      throw const _Limit('主任务与子任务合计模型调用次数已达上限。');
    }
    if (_historyBytes(history) > 4 * 1024 * 1024) {
      throw const _Limit('上下文超过 4 MiB，请先压缩较早的正文轮次。');
    }
    runtime._modelCalls++;
    record = record.copyWith(
      usage: record.usage.startCall(),
      content: '',
      steps: [
        ...record.steps,
        AgentStep(
          label: '模型回复 ${record.usage.modelCalls + 1}',
          isRunning: true,
          inputItemCount: history.length,
        ),
      ],
    );
    publish();
    final result = await runtime._request(
      LlmRequest(
        target: runtime._tools.modelFor(record.role).target,
        input: history,
        tools: agentToolsFor(record.role),
        options: runtime._tools.modelFor(record.role).options,
      ),
      (text, reasoning) {
        record = record.copyWith(
          content: text,
          steps: [
            ...record.steps.take(record.steps.length - 1),
            record.steps.last.copyWith(content: text, reasoning: reasoning),
          ],
        );
        runtime.onUpdate(record);
      },
    );
    runtime._checkCancelled();
    record = record.copyWith(
      content: result.content,
      usage: record.usage.addResponse(result.usage),
      steps: [
        ...record.steps.take(record.steps.length - 1),
        AgentStep(
          label: '模型回复 ${record.usage.modelCalls}',
          content: result.content,
          reasoning: result.reasoningContent,
          inputItemCount: history.length,
          usage: result.usage,
        ),
      ],
    );
    if (result.stopKind != LlmStopKind.completed &&
        result.stopKind != LlmStopKind.toolCalls) {
      throw AgentWorkspaceException(
        '模型未正常完成（${result.finishReason ?? result.stopKind.name}），未执行未完成的工具。',
      );
    }
    final turn = result.assistantTurn;
    final replay = turn?.replay;
    if (turn == null || replay == null) {
      throw const AgentWorkspaceException('服务商未返回可可靠续接的原生内容，已停止。');
    }
    if (utf8.encode(jsonEncode(replay.items)).length > 4 * 1024 * 1024) {
      throw const _Limit('原生模型回复超过 4 MiB，未执行工具。');
    }
    history.add(turn);
    publish();
    return (result, turn);
  }

  Future<void> _executeToolBatch(LlmAssistantTurn turn) async {
    if (turn.toolCalls.isEmpty) {
      throw const AgentWorkspaceException('工具终态没有完整工具调用。');
    }
    for (final call in turn.toolCalls) {
      runtime._checkCancelled();
      if (runtime._toolCalls >= runtime.limits.totalToolCalls) {
        throw const _Limit('工具调用次数已达上限。');
      }
      runtime._toolCalls++;
      record = record.copyWith(
        steps: [
          ...record.steps,
          AgentStep(
            label: call.name,
            kind: AgentStepKind.tool,
            isRunning: true,
            content: jsonEncode({'arguments': call.arguments}),
          ),
        ],
      );
      publish();
      final toolResult = await runtime._tools.executeTool(call, record);
      history.add(toolResult);
      record = record.copyWith(
        steps: [
          ...record.steps.take(record.steps.length - 1),
          AgentStep(
            label: call.name,
            kind: AgentStepKind.tool,
            content: jsonEncode({
              'arguments': call.arguments,
              'result': toolResult.output,
            }),
            isError: toolResult.isError,
          ),
        ],
      );
      publish();
    }
  }
}
