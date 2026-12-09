import 'dart:convert';

import 'package:oh_my_llm/core/persistence/app_database.dart';
import 'package:oh_my_llm/core/utils/app_utils.dart';
import 'package:oh_my_llm/core/utils/markdown_front_matter.dart';
import 'package:oh_my_llm/features/agent/data/agent_record_codec.dart';
import 'package:oh_my_llm/features/agent/domain/agent_models.dart';

class AgentDocumentDao {
  AgentDocumentDao(this.database, this.loadRun);
  final AppDatabase database;
  final AgentRunRecord? Function(String workspaceId, String runId) loadRun;
  void restoreRunDocuments(String workspaceId, String roundId) {
    // 只恢复本轮仍拥有的写入；用户后来手动修改的文档不被撤回覆盖。
    for (final entry in database.connection.select(
      'SELECT * FROM agent_document_undo WHERE workspace_id = ? AND run_id = ?;',
      [workspaceId, roundId],
    )) {
      final owned = database.connection.select(
        'SELECT 1 FROM agent_documents WHERE workspace_id = ? AND name = ? AND source_run_id = ?;',
        [workspaceId, entry['name'], roundId],
      );
      if (owned.isEmpty) continue;
      database.connection.execute(
        'DELETE FROM agent_documents WHERE workspace_id = ? AND name = ?;',
        [workspaceId, entry['name']],
      );
      if (entry['before_json'] != null) {
        final previous = decodeAgentDocument(
          jsonDecode(entry['before_json'] as String) as Map<String, dynamic>,
        );
        _saveDocument(
          workspaceId,
          previous,
          entry['before_source_run_id'] as String?,
        );
      }
    }
  }

  List<AgentDocument> listDocuments(String workspaceId) => database.connection
      .select(
        "SELECT *, hex(substr(CAST(content AS BLOB), 1, 3)) = 'EFBBBF' AS has_bom FROM agent_documents WHERE workspace_id = ? ORDER BY name;",
        [workspaceId],
      )
      .map(_document)
      .toList();

  AgentDocument? readDocument(String workspaceId, String name) {
    _validateName(name);
    final rows = database.connection.select(
      "SELECT *, hex(substr(CAST(content AS BLOB), 1, 3)) = 'EFBBBF' AS has_bom FROM agent_documents WHERE workspace_id = ? AND name = ?;",
      [workspaceId, name],
    );
    return rows.isEmpty ? null : _document(rows.single);
  }

  AgentDocument writeDocument(
    String workspaceId,
    String name,
    String content, {
    AgentDocumentKind? kind,
    String? sourceRunId,
    String? documentId,
  }) {
    if (utf8.encode(content).length > 256 * 1024) {
      throw const AgentWorkspaceException('文档不能超过 256 KiB。');
    }
    final original = documentId == null
        ? null
        : listDocuments(workspaceId)
              .where((d) => d.id == documentId)
              .firstOrNull;
    if (documentId != null && original == null) {
      throw const AgentWorkspaceException('要编辑的资料不存在，请重新打开。');
    }
    final effectiveKind =
        kind ??
        original?.kind ??
        (name.trim().isEmpty ? null : readDocument(workspaceId, name)?.kind) ??
        AgentDocumentKind.document;
    var description = '';
    if (effectiveKind == AgentDocumentKind.script) {
      try {
        final metadata = parseMarkdownFrontMatter(content);
        name = metadata.name;
        description = metadata.description;
      } on FormatException catch (error) {
        throw AgentWorkspaceException(error.message);
      }
    }
    _validateName(name);
    late AgentDocument document;
    database.runInTransaction((_) {
      final named = readDocument(workspaceId, name);
      if (original != null && named != null && original.id != named.id) {
        throw const AgentWorkspaceException('该名称已被其它资料使用，请修改 name。');
      }
      final current = original ?? named;
      if (current == null && listDocuments(workspaceId).length >= 100) {
        throw const AgentWorkspaceException('每个工作区最多保存 100 份文档。');
      }
      if (sourceRunId != null) {
        if (documentId != null ||
            effectiveKind != AgentDocumentKind.document ||
            (current != null && current.kind != AgentDocumentKind.document)) {
          throw const AgentWorkspaceException('模型只能保存普通文档，不能修改设定或剧本。');
        }
        final owner = loadRun(workspaceId, sourceRunId!);
        if (owner == null ||
            (owner.role != AgentRole.coordinator &&
                owner.role != AgentRole.writer) ||
            owner.status != AgentRunStatus.running) {
          throw const AgentWorkspaceException('文档写入不属于当前主任务。');
        }
        if (owner.parentId != null) {
          final root = loadRun(workspaceId, owner.roundRunId);
          if (root == null ||
              root.parentId != null ||
              root.role != AgentRole.coordinator ||
              root.status != AgentRunStatus.running ||
              owner.parentId != root.id) {
            throw const AgentWorkspaceException('写作任务不属于当前主任务。');
          }
        }
        sourceRunId = owner.roundRunId;
        final rows = database.connection.select(
          'SELECT source_run_id FROM agent_documents WHERE workspace_id = ? AND name = ?;',
          [workspaceId, name],
        );
        // 同一轮无论改稿多少次，只留写入前的一份撤回快照。
        database.connection.execute(
          'INSERT OR IGNORE INTO agent_document_undo (workspace_id, run_id, name, before_json, before_source_run_id) VALUES (?, ?, ?, ?, ?);',
          [
            workspaceId,
            sourceRunId,
            name,
            current == null ? null : jsonEncode(encodeAgentDocument(current)),
            rows.firstOrNull?['source_run_id'],
          ],
        );
      }
      document = AgentDocument(
        id: current?.id ?? generateEntityId(),
        kind: effectiveKind,
        name: name,
        content: content,
        description: description,
      );
      if (original != null && original.name != name) {
        database.connection.execute(
          'DELETE FROM agent_documents WHERE workspace_id = ? AND document_id = ?;',
          [workspaceId, original.id],
        );
      }
      _saveDocument(workspaceId, document, sourceRunId);
    });
    return document;
  }

  void _saveDocument(
    String workspaceId,
    AgentDocument document,
    String? sourceRunId,
  ) {
    database.connection.execute(
      'INSERT INTO agent_documents (workspace_id, name, content, document_id, kind, source_run_id) VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT(workspace_id, name) DO UPDATE SET content = excluded.content, kind = excluded.kind, source_run_id = excluded.source_run_id;',
      [
        workspaceId,
        document.name,
        document.content,
        document.id,
        document.kind.name,
        sourceRunId,
      ],
    );
  }

  void _validateName(String name) {
    if (name.trim().isEmpty ||
        name != name.trim() ||
        name.length > 120 ||
        RegExp(r'[\x00-\x1f/\\]').hasMatch(name) ||
        name == '.' ||
        name == '..') {
      throw const AgentWorkspaceException('文档名需为 1–120 个字符，不能包含路径分隔符或控制字符。');
    }
  }

  AgentDocument _document(Map<String, Object?> row) => AgentDocument(
    id: row['document_id'] as String,
    kind: AgentDocumentKind.values.byName(row['kind'] as String),
    name: row['name'] as String,
    // sqlite3 的 UTF-8 解码会吞掉开头 BOM；全文往返需要显式保留它。
    content:
        '${row['has_bom'] == 1 ? '\uFEFF' : ''}${row['content'] as String}',
    description: row['kind'] == AgentDocumentKind.script.name
        ? parseMarkdownFrontMatter(row['content'] as String).description
        : '',
  );
}
