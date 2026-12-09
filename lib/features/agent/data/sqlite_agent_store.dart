import 'dart:convert';

import 'package:oh_my_llm/core/llm/llm_content.dart';
import 'package:oh_my_llm/core/llm/llm_usage.dart';
import 'package:oh_my_llm/core/persistence/app_database.dart';
import 'package:oh_my_llm/features/agent/data/agent_document_dao.dart';
import 'package:oh_my_llm/features/agent/data/agent_record_codec.dart';
import 'package:oh_my_llm/features/agent/data/agent_story_dao.dart';
import 'package:oh_my_llm/features/agent/data/sqlite_json_history.dart';
import 'package:oh_my_llm/features/agent/domain/agent_context_batch.dart';
import 'package:oh_my_llm/features/agent/domain/agent_models.dart';
import 'package:oh_my_llm/features/agent/domain/agent_story_state.dart';

class SqliteAgentStore {
  SqliteAgentStore(this.database);
  final AppDatabase database;
  late final _histories = SqliteJsonHistory(database.connection);
  late final _documents = AgentDocumentDao(database, loadRun);
  late final _stories = AgentStoryDao(
    database,
    _histories,
    _documents,
    loadRun,
  );

  Map<String, AgentRunUsage> readRunUsages(String workspaceId) {
    final usages = <String, AgentRunUsage>{};
    for (final row in database.connection.select(
      "SELECT id, status, CASE WHEN json_type(record_json, '\$.usage') = 'object' THEN json_extract(record_json, '\$.usage') END AS usage, json_extract(record_json, '\$.modelCalls') AS calls, json_extract(record_json, '\$.usageIncomplete') AS incomplete FROM agent_runs WHERE workspace_id = ?;",
      [workspaceId],
    )) {
      final calls = switch (row['calls']) {
        final int count when count >= 0 => count,
        _ => null,
      };
      usages[row['id'] as String] = AgentRunUsage(
        modelCalls: calls ?? 0,
        tokens: LlmUsage.fromJson(
          row['usage'] == null ? null : jsonDecode(row['usage'] as String),
        ),
        incomplete:
            calls == null ||
            row['incomplete'] == 1 ||
            calls > 0 && row['status'] != 'completed',
      );
    }
    return usages;
  }

  AgentContextBatch? readContextBatch(String workspaceId) {
    final rows = database.connection.select(
      'SELECT record_json FROM agent_context_batches WHERE workspace_id = ?;',
      [workspaceId],
    );
    return rows.isEmpty
        ? null
        : AgentContextBatch.fromJson(
            jsonDecode(rows.single['record_json'] as String)
                as Map<String, dynamic>,
          );
  }

  void saveContextBatch(String workspaceId, AgentContextBatch batch) {
    database.runInTransaction((_) {
      if (loadWorkspace(workspaceId) == null ||
          database.connection.select(
            "SELECT 1 FROM agent_runs WHERE workspace_id = ? AND status = 'running' LIMIT 1;",
            [workspaceId],
          ).isNotEmpty) {
        throw const AgentWorkspaceException('请等待当前任务结束后压缩上下文。');
      }
      final previous = readContextBatch(workspaceId);
      final rounds = listStoryRounds(workspaceId, includeHistory: false)
          .reversed
          .where((r) => r.status == AgentStoryRoundStatus.committed)
          .toList();
      if (batch.id.isEmpty ||
          batch.roundIds.isEmpty ||
          batch.roundIds.length > rounds.length ||
          Iterable<int>.generate(batch.roundIds.length)
              .any((i) => batch.roundIds[i] != rounds[i].id) ||
          batch.historyEnd !=
              loadRun(workspaceId, batch.roundIds.last)?.recovery.historyEnd ||
          batch.historyEnd <= 0 ||
          batch.status == AgentContextBatchStatus.invalidated ||
          (previous?.id == batch.id &&
              previous?.status == AgentContextBatchStatus.invalidated)) {
        throw const AgentWorkspaceException('压缩范围已变化，请重新选择从开头连续的正文。');
      }
      if (batch.summary.trim().isEmpty ||
          utf8.encode(batch.summary).length > 256 * 1024) {
        throw const AgentWorkspaceException('累计摘要不能为空且不能超过 256 KiB。');
      }
      _saveContextBatch(workspaceId, batch);
    });
  }

  void _saveContextBatch(String workspaceId, AgentContextBatch batch) {
    database.connection.execute(
      'INSERT INTO agent_context_batches (workspace_id, id, record_json) VALUES (?, ?, ?) ON CONFLICT(workspace_id) DO UPDATE SET id = excluded.id, record_json = excluded.record_json;',
      [workspaceId, batch.id, jsonEncode(batch.toJson())],
    );
  }

  AgentStoryState readStoryState(String workspaceId) =>
      _stories.readStoryState(workspaceId);
  AgentStoryRound? readStoryRound(String workspaceId, String roundId) =>
      _stories.readStoryRound(workspaceId, roundId);
  AgentStoryRound? latestStoryRound(String workspaceId) =>
      _stories.latestStoryRound(workspaceId);
  List<AgentStoryRound> listStoryRounds(
    String workspaceId, {
    bool includeHistory = true,
  }) => _stories.listStoryRounds(workspaceId, includeHistory: includeHistory);
  AgentStoryRound prepareStoryRound(AgentStoryRound round) =>
      _stories.prepareStoryRound(round);
  AgentStoryRound commitStoryRound(
    String workspaceId,
    String roundId,
    String stateAgentId,
    List<AgentStateOperation> operations,
  ) =>
      _stories.commitStoryRound(workspaceId, roundId, stateAgentId, operations);
  void withdrawStoryRound(String workspaceId, String roundId) {
    database.runInTransaction((_) => _withdrawStoryRound(workspaceId, roundId));
  }

  void _withdrawStoryRound(String workspaceId, String roundId) {
    final round = _stories.withdrawLatest(workspaceId, roundId);
    final current = loadWorkspace(workspaceId)!;
    _documents.restoreRunDocuments(workspaceId, roundId);
    _saveWorkspace(
      current.copyWith(
        history: round.beforeWorkspace.history,
        draft: round.beforeWorkspace.draft,
        knownScripts: round.beforeWorkspace.knownScripts,
        scriptProgress: round.beforeWorkspace.scriptProgress,
      ),
    );
    final batch = readContextBatch(workspaceId);
    if (batch != null && batch.roundIds.contains(roundId)) {
      _saveContextBatch(
        workspaceId,
        batch.copyWith(status: AgentContextBatchStatus.invalidated),
      );
    }
  }

  AgentRunRecord resetLatestReply(String workspaceId, String runId) {
    late AgentRunRecord replacement;
    database.runInTransaction((_) {
      final run = loadRun(workspaceId, runId);
      final current = loadWorkspace(workspaceId);
      final latest = database.connection.select(
        "SELECT r.id FROM agent_runs r LEFT JOIN agent_story_rounds s ON s.workspace_id = r.workspace_id AND s.id = r.id WHERE r.workspace_id = ? AND json_extract(r.record_json, '\$.parentId') IS NULL AND json_extract(r.record_json, '\$.role') = 'coordinator' AND (s.status IS NULL OR s.status IN ('pending', 'committed')) ORDER BY r.started_at DESC, r.id DESC LIMIT 1;",
        [workspaceId],
      );
      if (run == null ||
          current == null ||
          run.role != AgentRole.coordinator ||
          run.parentId != null ||
          latest.firstOrNull?['id'] != runId) {
        throw const AgentWorkspaceException('只能重试作品最新的主 Agent 回复。');
      }
      if (database.connection.select(
        "SELECT 1 FROM agent_runs WHERE workspace_id = ? AND status = 'running' LIMIT 1;",
        [workspaceId],
      ).isNotEmpty) {
        throw const AgentWorkspaceException('请先停止作品的运行，再重试。');
      }
      final round = readStoryRound(workspaceId, runId);
      if (round != null &&
          round.status != AgentStoryRoundStatus.pending &&
          round.status != AgentStoryRoundStatus.committed) {
        throw const AgentWorkspaceException('此回复已经撤回，请重新发送原指令。');
      }
      final before = run.recovery.beforeWorkspace ?? round?.beforeWorkspace;
      if (before == null || before.id != workspaceId) {
        throw const AgentWorkspaceException('此旧回复没有运行前快照，无法安全重试。');
      }
      if (round != null) {
        _withdrawStoryRound(workspaceId, runId);
      } else {
        _documents.restoreRunDocuments(workspaceId, runId);
      }
      // 原任务身份保持不变，旧子任务与轮次不能成为可切换的回复版本。
      database.connection.execute(
        '''WITH RECURSIVE children(id) AS (
          SELECT id FROM agent_runs WHERE workspace_id = ? AND json_extract(record_json, '\$.parentId') = ?
          UNION ALL SELECT r.id FROM agent_runs r JOIN children c ON json_extract(r.record_json, '\$.parentId') = c.id WHERE r.workspace_id = ?
        ) DELETE FROM agent_runs WHERE workspace_id = ? AND id IN (SELECT id FROM children);''',
        [workspaceId, runId, workspaceId, workspaceId],
      );
      database.connection.execute(
        'DELETE FROM agent_story_rounds WHERE workspace_id = ? AND id = ?;',
        [workspaceId, runId],
      );
      database.connection.execute(
        'DELETE FROM agent_document_undo WHERE workspace_id = ? AND run_id = ?;',
        [workspaceId, runId],
      );
      replacement = AgentRunRecord(
        id: run.id,
        workspaceId: workspaceId,
        prompt: run.prompt,
        startedAt: run.startedAt,
        request: AgentRunRequestSnapshot(
          modelId: run.request.modelId,
          modelLabel: run.request.modelLabel,
          tools: run.request.tools,
        ),
        recovery: AgentRunRecovery(beforeWorkspace: before),
        status: AgentRunStatus.interrupted,
        error: '旧回复已撤回，重试尚未完成。',
      );
      _checkpoint(
        replacement,
        workspace: current.copyWith(
          history: before.history,
          references: before.references,
          knownScripts: before.knownScripts,
          scriptProgress: before.scriptProgress,
        ),
      );
    });
    return replacement;
  }

  List<({String id, String title})> listWorkspaces() => [
    for (final row in database.connection.select(
      "SELECT id, json_extract(record_json, '\$.title') AS title FROM agent_workspaces ORDER BY updated_at DESC, id DESC;",
    ))
      (id: row['id'] as String, title: row['title'] as String),
  ];
  AgentWorkspace? loadWorkspace(String id) {
    final rows = database.connection.select(
      'SELECT record_json, draft FROM agent_workspaces WHERE id = ?;',
      [id],
    );
    return rows.isEmpty
        ? null
        : decodeAgentWorkspace({
            ..._histories.readRecord(id, rows.single['record_json']),
            'draft': rows.single['draft'],
          });
  }

  void saveWorkspace(AgentWorkspace workspace) =>
      database.runInTransaction((_) => _saveWorkspace(workspace));

  void saveDraft(String workspaceId, String draft) {
    database.connection.execute(
      'UPDATE agent_workspaces SET draft = ? WHERE id = ?;',
      [draft, workspaceId],
    );
    if (database.connection.updatedRows == 0) {
      throw const AgentWorkspaceException('找不到此作品。');
    }
  }

  void _saveWorkspace(AgentWorkspace workspace) {
    // 历史链外键指向作品，首次保存非空历史前必须先在同一事务内建立父记录。
    database.connection.execute(
      "INSERT OR IGNORE INTO agent_workspaces (id, updated_at, record_json) VALUES (?, ?, '{}');",
      [workspace.id, DateTime.now().toIso8601String()],
    );
    database.connection.execute(
      'INSERT INTO agent_workspaces (id, updated_at, record_json, draft) VALUES (?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET updated_at = excluded.updated_at, record_json = excluded.record_json, draft = excluded.draft;',
      [
        workspace.id,
        DateTime.now().toIso8601String(),
        _histories.writeRecord(
          workspace.id,
          encodeAgentWorkspace(workspace)..remove('draft'),
        ),
        workspace.draft,
      ],
    );
  }

  List<AgentConfiguration> listConfigurations(String workspaceId) => [
    for (final row in database.connection.select(
      'SELECT record_json FROM agent_configurations WHERE workspace_id = ? ORDER BY name;',
      [workspaceId],
    ))
      decodeAgentConfiguration(
        jsonDecode(row['record_json'] as String) as Map<String, dynamic>,
      ),
  ];

  AgentConfiguration saveConfiguration(
    String workspaceId,
    AgentConfiguration configuration,
  ) {
    if (configuration.name.trim().isEmpty ||
        configuration.name.length > 120 ||
        RegExp(r'[\x00-\x1f]').hasMatch(configuration.name)) {
      throw const AgentWorkspaceException('方案名称需为 1–120 个字符，不能包含控制字符。');
    }
    if (utf8.encode(configuration.preset).length > 64 * 1024 ||
        configuration.roles.values.any(
          (role) => utf8.encode(role.instructions).length > 64 * 1024,
        )) {
      throw const AgentWorkspaceException('每份提示词或预设不能超过 64 KiB。');
    }
    late AgentConfiguration saved;
    database.runInTransaction((_) {
      final current = listConfigurations(workspaceId);
      if (current.length >= 200 &&
          !current.any((c) => c.name == configuration.name)) {
        throw const AgentWorkspaceException('每部作品最多保存 200 个配置方案。');
      }
      saved = configuration;
      database.connection.execute(
        'INSERT INTO agent_configurations (workspace_id, name, record_json) VALUES (?, ?, ?) ON CONFLICT(workspace_id, name) DO UPDATE SET record_json = excluded.record_json;',
        [workspaceId, saved.name, jsonEncode(encodeAgentConfiguration(saved))],
      );
    });
    return saved;
  }

  List<AgentRunRecord> listRuns(
    String workspaceId, {
    int limit = 50,
    bool includeHistory = true,
  }) => database.connection
      .select(
        '''WITH RECURSIVE selected AS (SELECT id, record_json, started_at FROM agent_runs WHERE workspace_id = ?  AND json_extract(record_json, '\$.parentId') IS NULL ORDER BY started_at DESC, id DESC LIMIT ?), tree AS (SELECT * FROM selected UNION ALL SELECT child.id, child.record_json, child.started_at FROM agent_runs child JOIN tree parent ON json_extract(child.record_json, '\$.parentId') = parent.id WHERE child.workspace_id = ?) SELECT record_json FROM tree ORDER BY started_at DESC, id DESC;''',
        [workspaceId, limit, workspaceId],
      )
      .map(
        (row) => decodeAgentRun(
          _histories.readRecord(
            workspaceId,
            row['record_json'],
            includeHistory: includeHistory,
          ),
        ),
      )
      .toList();
  AgentRunRecord? loadRun(String workspaceId, String runId) {
    final rows = database.connection.select(
      'SELECT record_json FROM agent_runs WHERE workspace_id = ? AND id = ?;',
      [workspaceId, runId],
    );
    return rows.isEmpty
        ? null
        : decodeAgentRun(
            _histories.readRecord(workspaceId, rows.single['record_json']),
          );
  }

  List<AgentRunRecord> listDescendantRuns(
    String workspaceId,
    String parentId,
  ) => [
    for (final row in database.connection.select(
      r'''WITH RECURSIVE tree(id) AS (
        VALUES (?)
        UNION
        SELECT child.id FROM agent_runs child
        JOIN tree ON json_extract(child.record_json, '$.parentId') = tree.id
        WHERE child.workspace_id = ?
      )
      SELECT record_json FROM agent_runs JOIN tree USING (id)
      WHERE workspace_id = ? AND id != ? ORDER BY started_at, id;''',
      [parentId, workspaceId, workspaceId, parentId],
    ))
      decodeAgentRun(
        _histories.readRecord(
          workspaceId,
          row['record_json'],
          includeHistory: false,
        ),
      ),
  ];

  void checkpoint(AgentRunRecord run, {AgentWorkspace? workspace}) {
    database.runInTransaction((_) => _checkpoint(run, workspace: workspace));
  }

  void _checkpoint(AgentRunRecord run, {AgentWorkspace? workspace}) {
    database.connection.execute(
      '''
        INSERT INTO agent_runs (id, workspace_id, started_at, status, record_json) VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET status = excluded.status, record_json = excluded.record_json;
      ''',
      [
        run.id,
        run.workspaceId,
        run.startedAt.toIso8601String(),
        run.status.name,
        _histories.writeRecord(run.workspaceId, encodeAgentRun(run)),
      ],
    );
    if (workspace != null) _saveWorkspace(workspace);
  }

  void recoverInterruptedRuns() {
    final runs = database.connection
        .select(
          "SELECT workspace_id, record_json FROM agent_runs WHERE status = 'running';",
        )
        .map(
          (row) => decodeAgentRun(
            _histories.readRecord(
              row['workspace_id'] as String,
              row['record_json'],
            ),
          ),
        )
        .toList();
    for (final run in runs) {
      final workspace = run.parentId == null
          ? loadWorkspace(run.workspaceId)
          : null;
      checkpoint(
        run.copyWith(
          steps: [
            for (final step in run.steps)
              step.isRunning
                  ? step.copyWith(isRunning: false, isError: true)
                  : step,
          ],
          status: AgentRunStatus.interrupted,
          error: '应用关闭时任务尚未完成，未自动重试。',
        ),
        workspace: workspace?.copyWith(
          history: [
            ...closePendingAgentTools(workspace.history),
            const LlmTextMessage(
              role: LlmRole.user,
              text: '上次运行因应用关闭而中断。已保存的文档仍保留；请读取核实，不要假定所有工具成功。',
            ),
          ],
        ),
      );
    }
  }

  List<AgentDocument> listDocuments(String workspaceId) =>
      _documents.listDocuments(workspaceId);
  AgentDocument? readDocument(String workspaceId, String name) =>
      _documents.readDocument(workspaceId, name);
  AgentDocument writeDocument(
    String workspaceId,
    String name,
    String content, {
    AgentDocumentKind? kind,
    String? sourceRunId,
    String? documentId,
  }) => _documents.writeDocument(
    workspaceId,
    name,
    content,
    kind: kind,
    sourceRunId: sourceRunId,
    documentId: documentId,
  );
}
