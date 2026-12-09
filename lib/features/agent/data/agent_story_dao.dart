import 'dart:convert';

import 'package:oh_my_llm/core/persistence/app_database.dart';
import 'package:oh_my_llm/core/utils/app_utils.dart';
import 'package:oh_my_llm/features/agent/data/agent_document_dao.dart';
import 'package:oh_my_llm/features/agent/data/agent_record_codec.dart';
import 'package:oh_my_llm/features/agent/data/sqlite_json_history.dart';
import 'package:oh_my_llm/features/agent/domain/agent_models.dart';
import 'package:oh_my_llm/features/agent/domain/agent_story_state.dart';

class AgentStoryDao {
  AgentStoryDao(this.database, this.history, this.documents, this.loadRun);
  final AppDatabase database;
  final SqliteJsonHistory history;
  final AgentDocumentDao documents;
  final AgentRunRecord? Function(String workspaceId, String runId) loadRun;
  AgentStoryState readStoryState(String workspaceId) {
    final rows = database.connection.select(
      'SELECT record_json FROM agent_story_states WHERE workspace_id = ?;',
      [workspaceId],
    );
    return rows.isEmpty
        ? AgentStoryState()
        : AgentStoryState.fromJson(
            jsonDecode(rows.single['record_json'] as String)
                as Map<String, dynamic>,
          );
  }

  AgentStoryRound? readStoryRound(String workspaceId, String roundId) {
    final rows = database.connection.select(
      'SELECT record_json FROM agent_story_rounds WHERE workspace_id = ? AND id = ?;',
      [workspaceId, roundId],
    );
    return rows.isEmpty
        ? null
        : decodeAgentStoryRound(
            history.readRecord(workspaceId, rows.single['record_json']),
          );
  }

  AgentStoryRound? latestStoryRound(String workspaceId) {
    final rows = database.connection.select(
      "SELECT record_json FROM agent_story_rounds WHERE workspace_id = ? AND status IN ('pending', 'committed') ORDER BY sequence DESC LIMIT 1;",
      [workspaceId],
    );
    return rows.isEmpty
        ? null
        : decodeAgentStoryRound(
            history.readRecord(workspaceId, rows.single['record_json']),
          );
  }

  List<AgentStoryRound> listStoryRounds(
    String workspaceId, {
    bool includeHistory = true,
  }) => [
    for (final row in database.connection.select(
      'SELECT record_json FROM agent_story_rounds WHERE workspace_id = ? ORDER BY sequence DESC;',
      [workspaceId],
    ))
      decodeAgentStoryRound(
        history.readRecord(
          workspaceId,
          row['record_json'],
          includeHistory: includeHistory,
        ),
      ),
  ];

  AgentStoryRound prepareStoryRound(AgentStoryRound round) {
    late AgentStoryRound result;
    database.runInTransaction((_) {
      final workspaceId = round.beforeWorkspace.id;
      final owner = loadRun(workspaceId, round.id);
      if (owner == null ||
          owner.parentId != null ||
          owner.role != AgentRole.coordinator ||
          owner.status != AgentRunStatus.running) {
        throw const AgentWorkspaceException('正文轮次不属于当前主任务。');
      }
      final current = readStoryRound(workspaceId, round.id);
      if (round.writerRunId case final writerId?) {
        final writer = loadRun(workspaceId, writerId);
        if (writer == null ||
            writer.role != AgentRole.writer ||
            writer.parentId != round.id ||
            writer.roundRunId != round.id ||
            (current == null && writer.status != AgentRunStatus.running)) {
          throw const AgentWorkspaceException('写作任务不属于当前正文轮次。');
        }
      }
      if (current != null &&
          (current.status != AgentStoryRoundStatus.pending ||
              current.document != round.document ||
              current.beforeState != round.beforeState)) {
        throw const AgentWorkspaceException('本轮已保存或绑定了另一版正文，请先撤回或放弃本轮。');
      }
      final latest = latestStoryRound(workspaceId);
      if (latest?.status == AgentStoryRoundStatus.pending &&
          latest?.id != round.id) {
        throw const AgentWorkspaceException('作品有未完成的状态更新，请先重试或放弃该轮。');
      }
      _checkStoryInputs(round);
      result = current?.copyWith(stateAgentId: round.stateAgentId) ?? round;
      _saveStoryRound(result);
    });
    return result;
  }

  AgentStoryRound commitStoryRound(
    String workspaceId,
    String roundId,
    String stateAgentId,
    List<AgentStateOperation> operations,
  ) {
    late AgentStoryRound result;
    database.runInTransaction((_) {
      final round = readStoryRound(workspaceId, roundId);
      if (round == null || round.stateAgentId != stateAgentId) {
        throw const AgentWorkspaceException('状态更新任务不匹配。');
      }
      if (round.status == AgentStoryRoundStatus.committed) {
        if (operations.length != round.operations.length ||
            Iterable<int>.generate(operations.length)
                .any((i) => operations[i] != round.operations[i])) {
          throw const AgentWorkspaceException('本轮已经保存，不能提交另一批修改。');
        }
        result = round;
        return;
      }
      if (round.status != AgentStoryRoundStatus.pending ||
          latestStoryRound(workspaceId)?.id != roundId) {
        throw const AgentWorkspaceException('本轮已撤回或不再是最新轮次。');
      }
      final child = loadRun(workspaceId, stateAgentId);
      final root = loadRun(workspaceId, round.id);
      if (root?.status != AgentRunStatus.running ||
          child == null ||
          child.parentId != (round.writerRunId ?? roundId) ||
          child.roundRunId != roundId ||
          child.status != AgentRunStatus.running ||
          child.role != AgentRole.state) {
        throw const AgentWorkspaceException('只有本轮绑定的状态 Agent 可以更新剧情。');
      }
      _checkStoryInputs(round);
      final next = round.beforeState.apply(operations, generateEntityId);
      result = round.copyWith(
        status: AgentStoryRoundStatus.committed,
        afterState: next,
        operations: operations,
      );
      _saveStoryState(workspaceId, next);
      _saveStoryRound(result);
    });
    return result;
  }

  void _checkStoryInputs(AgentStoryRound round) {
    if (readStoryState(round.beforeWorkspace.id).revision !=
            round.beforeState.revision ||
        documents.readDocument(round.beforeWorkspace.id, round.document.name) !=
            round.document ||
        round.document.kind != AgentDocumentKind.document) {
      throw const AgentWorkspaceException('正文或状态已变化，拒绝保存过期结果。请放弃本轮后重新开始。');
    }
  }

  void _saveStoryState(String workspaceId, AgentStoryState value) {
    database.connection.execute(
      'INSERT INTO agent_story_states (workspace_id, record_json) VALUES (?, ?) ON CONFLICT(workspace_id) DO UPDATE SET record_json = excluded.record_json;',
      [workspaceId, jsonEncode(value.toJson())],
    );
  }

  void _saveStoryRound(AgentStoryRound round) {
    database.connection.execute(
      'INSERT INTO agent_story_rounds (id, workspace_id, status, record_json) VALUES (?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET status = excluded.status, record_json = excluded.record_json;',
      [
        round.id,
        round.beforeWorkspace.id,
        round.status.name,
        history.writeRecord(
          round.beforeWorkspace.id,
          encodeAgentStoryRound(round),
        ),
      ],
    );
  }

  AgentStoryRound withdrawLatest(String workspaceId, String roundId) {
    final round = latestStoryRound(workspaceId);
    if (round == null || round.id != roundId) {
      throw const AgentWorkspaceException('只能撤回作品最新一轮。');
    }
    if (database.connection.select(
      "SELECT 1 FROM agent_runs WHERE workspace_id = ? AND status = 'running' LIMIT 1;",
      [workspaceId],
    ).isNotEmpty) {
      throw const AgentWorkspaceException('请先停止作品的运行，再撤回。');
    }
    final state = readStoryState(workspaceId);
    if (state !=
        AgentStoryState(
          revision: state.revision,
          rows: (round.afterState ?? round.beforeState).rows,
        )) {
      throw const AgentWorkspaceException('状态已经变化，不能覆盖后续剧情。');
    }
    // 版本继续递增，防止撤回后旧异步结果误中相同版本。
    _saveStoryState(
      workspaceId,
      AgentStoryState(
        revision: state.revision + 1,
        rows: round.beforeState.rows,
      ),
    );
    _saveStoryRound(
      round.copyWith(
        status: round.status == AgentStoryRoundStatus.pending
            ? AgentStoryRoundStatus.discarded
            : AgentStoryRoundStatus.withdrawn,
      ),
    );
    return round;
  }
}
