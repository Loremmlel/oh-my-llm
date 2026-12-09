import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:oh_my_llm/core/constants/app_reserved_entities.dart';
import 'package:sqlite3/sqlite3.dart';

Map<int, void Function(Database)> schemaMigrations(int sourceVersion) => {
  14: _migrateFavoritesFromV13ToV14,
  15: _migrateMessagesFromV14ToV15,
  16: _migrateAgentFromV15ToV16,
  17: _migrateNovelFromV16ToV17,
  18: _migrateStoryFromV17ToV18,
  19: _migrateAgentDocumentsFromV18ToV19,
  20: _migrateAgentContextFromV19ToV20,
  21: _migrateAgentHistoryFromV20ToV21,
  22: _migrateAgentTimelineFromV21ToV22,
  23: _migrateChatImagesFromV22ToV23,
  24: (db) => _migratePresetSingleSystemFromV23ToV24(db, sourceVersion),
  25: _migratePresetSyntaxFromV24ToV25,
  26: _migrateWorldBooksFromV25ToV26,
  27: _migratePresetRandomHeaderFromV26ToV27,
  28: _migrateWorldBookSelectionsFromV27ToV28,
  29: _migrateTrailingDirectiveFromV28ToV29,
};

void _migrateFavoritesFromV13ToV14(Database db) {
  // 兼容缺口：历史上有未经 master 的构建把 user_version 写成 13，
  // favorites 却停留在无 title 列的旧结构（title 由 V10 迁移引入）。
  final columns = db.select('PRAGMA table_info(favorites)');
  if (!columns.any((row) => row['name'] == 'title')) {
    db.execute('ALTER TABLE favorites ADD COLUMN title TEXT;');
  }
  // 按固定 ID 播种系统夹，不按名称复用可能存在的同名普通行。
  db.execute(
    'INSERT OR IGNORE INTO collections (id, name, created_at) VALUES (?, ?, ?);',
    [
      AppReservedEntities.uncategorizedFavoriteCollectionId,
      AppReservedEntities.uncategorizedFavoriteCollectionName,
      DateTime.now().toIso8601String(),
    ],
  );

  db.execute('''
    CREATE TABLE IF NOT EXISTS favorites_v14 (
      id TEXT PRIMARY KEY,
      collection_id TEXT NOT NULL,
      user_message_content TEXT NOT NULL,
      assistant_content TEXT NOT NULL,
      assistant_reasoning_content TEXT NOT NULL DEFAULT '',
      source_conversation_id TEXT,
      source_conversation_title TEXT,
      source_assistant_message_id TEXT,
      created_at TEXT NOT NULL,
      assistant_model_display_name TEXT NOT NULL DEFAULT '匿名模型',
      title TEXT,
      collection_assigned_at TEXT NOT NULL,
      FOREIGN KEY (collection_id) REFERENCES collections(id) ON DELETE RESTRICT
    );
  ''');
  // null/空串/孤儿归属统一写入系统收藏夹；归属时间以收藏时间落定。
  db.execute(
    '''
    INSERT INTO favorites_v14 (
      id, collection_id, user_message_content, assistant_content,
      assistant_reasoning_content, source_conversation_id,
      source_conversation_title, source_assistant_message_id,
      created_at, assistant_model_display_name, title, collection_assigned_at
    )
    SELECT
      id,
      CASE
        WHEN collection_id IS NULL OR collection_id = '' THEN ?
        WHEN NOT EXISTS (
          SELECT 1 FROM collections WHERE collections.id = favorites.collection_id
        ) THEN ?
        ELSE collection_id
      END,
      user_message_content,
      assistant_content,
      assistant_reasoning_content,
      source_conversation_id,
      source_conversation_title,
      source_assistant_message_id,
      created_at,
      assistant_model_display_name,
      title,
      created_at
    FROM favorites;
    ''',
    [
      AppReservedEntities.uncategorizedFavoriteCollectionId,
      AppReservedEntities.uncategorizedFavoriteCollectionId,
    ],
  );
  // 先删旧表再建索引：索引名在库内唯一，旧表的 idx_favorites_created_at
  // 必须先随表删除才能在新表上重建同名索引。
  db.execute('DROP TABLE favorites;');
  db.execute('ALTER TABLE favorites_v14 RENAME TO favorites;');
  db.execute(
    'CREATE INDEX IF NOT EXISTS idx_favorites_created_at '
    'ON favorites(created_at DESC);',
  );
  db.execute(
    'CREATE INDEX IF NOT EXISTS idx_favorites_collection_created '
    'ON favorites(collection_id, created_at DESC, id DESC);',
  );
  db.execute(
    'CREATE INDEX IF NOT EXISTS idx_favorites_collection_assigned '
    'ON favorites(collection_id, collection_assigned_at DESC);',
  );

  final violations = db.select('PRAGMA foreign_key_check;');
  if (violations.isNotEmpty) {
    throw StateError('v13→v14 迁移后外键校验失败，已回滚');
  }
}

void _migrateMessagesFromV14ToV15(Database db) {
  db.execute('ALTER TABLE messages ADD COLUMN token_usage_json TEXT;');
}

void _migrateAgentFromV15ToV16(Database db) {
  db.execute('''
    CREATE TABLE agent_workspaces (
      id TEXT PRIMARY KEY, updated_at TEXT NOT NULL, record_json TEXT NOT NULL
    );
    CREATE TABLE agent_runs (
      id TEXT PRIMARY KEY, workspace_id TEXT NOT NULL, started_at TEXT NOT NULL,
      status TEXT NOT NULL, record_json TEXT NOT NULL,
      FOREIGN KEY (workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
    );
    CREATE INDEX idx_agent_runs_workspace ON agent_runs(workspace_id, started_at DESC, id DESC);
    CREATE TABLE agent_document_revisions (
      workspace_id TEXT NOT NULL, name TEXT NOT NULL, revision INTEGER NOT NULL CHECK(revision > 0),
      content TEXT NOT NULL, PRIMARY KEY(workspace_id, name, revision),
      FOREIGN KEY (workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
    );
  ''');
}

void _migrateNovelFromV16ToV17(Database db) {
  db.execute('''
    CREATE TABLE agent_sessions (
      workspace_id TEXT NOT NULL, id TEXT NOT NULL, title TEXT NOT NULL,
      created_at TEXT NOT NULL, record_json TEXT NOT NULL,
      PRIMARY KEY(workspace_id, id),
      FOREIGN KEY(workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
    );
    CREATE TABLE agent_configurations (
      workspace_id TEXT NOT NULL, revision INTEGER NOT NULL CHECK(revision > 0),
      record_json TEXT NOT NULL, PRIMARY KEY(workspace_id, revision),
      FOREIGN KEY(workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
    );
    ALTER TABLE agent_runs ADD COLUMN session_id TEXT NOT NULL DEFAULT 'initial';
    CREATE INDEX idx_agent_runs_session ON agent_runs(workspace_id, session_id, started_at DESC, id DESC);
    ALTER TABLE agent_document_revisions ADD COLUMN document_id TEXT NOT NULL DEFAULT '';
    ALTER TABLE agent_document_revisions ADD COLUMN kind TEXT NOT NULL DEFAULT 'document';
  ''');
  final rows = db.select(
    'SELECT id, updated_at, record_json FROM agent_workspaces;',
  );
  for (final row in rows) {
    final old =
        jsonDecode(row['record_json'] as String) as Map<String, dynamic>;
    if (old['version'] != 1 ||
        old['id'] != row['id'] ||
        old['title'] is! String ||
        old['instructions'] is! String ||
        old['draft'] is! String ||
        old['history'] is! List ||
        (old['modelId'] != null && old['modelId'] is! String)) {
      throw const FormatException('旧 Agent 工作区记录损坏，未迁移');
    }
    final session = {
      ...old,
      'version': 2,
      'sessionId': 'initial',
      'sessionTitle': '会话 1',
      'configuration': {
        'name': '原工作区方案',
        'revision': 0,
        'modelId': old['modelId'],
        'preset': old['instructions'],
        'presetRoles': ['coordinator', 'writer', 'reviewer', 'character'],
        'roles': <String, Object?>{},
      },
      'references': <Object?>[],
      'referencesFrozen': false,
    };
    db.execute('INSERT INTO agent_sessions VALUES (?, ?, ?, ?, ?);', [
      row['id'],
      'initial',
      '会话 1',
      row['updated_at'],
      jsonEncode(session),
    ]);
    db.execute('UPDATE agent_workspaces SET record_json = ? WHERE id = ?;', [
      jsonEncode({
        'version': 2,
        'title': old['title'],
        'activeSessionId': 'initial',
      }),
      row['id'],
    ]);
  }
  db.execute(
    "UPDATE agent_document_revisions SET document_id = workspace_id || ':' || name;",
  );
}

void _migrateStoryFromV17ToV18(Database db) {
  db.execute('''
    ALTER TABLE agent_document_revisions ADD COLUMN source_run_id TEXT;
    CREATE TABLE agent_story_states (
      workspace_id TEXT PRIMARY KEY, record_json TEXT NOT NULL,
      FOREIGN KEY(workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
    );
    CREATE TABLE agent_story_rounds (
      sequence INTEGER PRIMARY KEY AUTOINCREMENT,
      id TEXT NOT NULL UNIQUE, workspace_id TEXT NOT NULL, session_id TEXT NOT NULL,
      status TEXT NOT NULL, record_json TEXT NOT NULL,
      FOREIGN KEY(workspace_id, session_id) REFERENCES agent_sessions(workspace_id, id) ON DELETE CASCADE
    );
    CREATE INDEX idx_agent_story_rounds_workspace ON agent_story_rounds(workspace_id, sequence DESC);
  ''');
}

void _migrateAgentDocumentsFromV18ToV19(Database db) {
  db.execute('''CREATE TABLE agent_documents (
    workspace_id TEXT NOT NULL, name TEXT NOT NULL, content TEXT NOT NULL,
    document_id TEXT NOT NULL, kind TEXT NOT NULL, source_run_id TEXT,
    PRIMARY KEY(workspace_id, name),
    FOREIGN KEY(workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
  );
  CREATE TABLE agent_document_undo (
    workspace_id TEXT NOT NULL, run_id TEXT NOT NULL, name TEXT NOT NULL,
    before_json TEXT, before_source_run_id TEXT,
    PRIMARY KEY(workspace_id, run_id, name),
    FOREIGN KEY(workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
  );
  INSERT INTO agent_documents SELECT workspace_id, name, content, document_id, kind, source_run_id
  FROM agent_document_revisions d WHERE revision = (
    SELECT MAX(revision) FROM agent_document_revisions r WHERE r.workspace_id = d.workspace_id AND r.name = d.name
    AND NOT EXISTS (SELECT 1 FROM agent_story_rounds s WHERE s.id = r.source_run_id AND s.status IN ('withdrawn', 'discarded')));
  ''');
  final writes = db.select(
    '''SELECT workspace_id, name, source_run_id, MIN(revision) AS first_revision
    FROM agent_document_revisions WHERE source_run_id IN (SELECT id FROM agent_story_rounds WHERE status IN ('pending', 'committed'))
    GROUP BY workspace_id, name, source_run_id;''',
  );
  for (final write in writes) {
    final previous = db
        .select(
          '''SELECT * FROM agent_document_revisions d
      WHERE workspace_id = ? AND name = ? AND revision < ?
      AND NOT EXISTS (SELECT 1 FROM agent_story_rounds s WHERE s.id = d.source_run_id AND s.status IN ('withdrawn', 'discarded'))
      ORDER BY revision DESC LIMIT 1;''',
          [write['workspace_id'], write['name'], write['first_revision']],
        )
        .firstOrNull;
    db.execute('INSERT INTO agent_document_undo VALUES (?, ?, ?, ?, ?);', [
      write['workspace_id'],
      write['source_run_id'],
      write['name'],
      previous == null
          ? null
          : jsonEncode({
              'id': previous['document_id'],
              'name': previous['name'],
              'content': previous['content'],
              'kind': previous['kind'],
            }),
      previous?['source_run_id'],
    ]);
  }
  db.execute('''DROP TABLE agent_document_revisions;
    ALTER TABLE agent_configurations RENAME TO agent_configurations_old;
    CREATE TABLE agent_configurations (
      workspace_id TEXT NOT NULL, name TEXT NOT NULL, record_json TEXT NOT NULL,
      PRIMARY KEY(workspace_id, name),
      FOREIGN KEY(workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
    );''');
  for (final row in db.select(
    'SELECT * FROM agent_configurations_old ORDER BY revision;',
  )) {
    final record =
        jsonDecode(row['record_json'] as String) as Map<String, dynamic>;
    record.remove('revision');
    db.execute(
      'INSERT OR REPLACE INTO agent_configurations VALUES (?, ?, ?);',
      [row['workspace_id'], record['name'], jsonEncode(record)],
    );
  }
  db.execute('DROP TABLE agent_configurations_old;');
}

void _migrateAgentContextFromV19ToV20(Database db) {
  db.execute('''
    CREATE TABLE agent_context_batches (
      sequence INTEGER PRIMARY KEY AUTOINCREMENT,
      workspace_id TEXT NOT NULL, session_id TEXT NOT NULL,
      id TEXT NOT NULL, record_json TEXT NOT NULL,
      UNIQUE(workspace_id, session_id, id),
      FOREIGN KEY(workspace_id, session_id)
        REFERENCES agent_sessions(workspace_id, id) ON DELETE CASCADE
    );
  ''');
}

void _migrateAgentHistoryFromV20ToV21(Database db) {
  db.execute('''
    CREATE TABLE agent_history_items (
      workspace_id TEXT NOT NULL, id TEXT NOT NULL, item_json TEXT NOT NULL,
      PRIMARY KEY(workspace_id, id),
      FOREIGN KEY(workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
    );
    CREATE TABLE agent_history_entries (
      workspace_id TEXT NOT NULL, id TEXT NOT NULL,
      parent_id TEXT NOT NULL, item_id TEXT NOT NULL,
      PRIMARY KEY(workspace_id, id),
      FOREIGN KEY(workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE,
      FOREIGN KEY(workspace_id, item_id) REFERENCES agent_history_items(workspace_id, id)
    );
    ALTER TABLE agent_sessions ADD COLUMN draft TEXT NOT NULL DEFAULT '';
    CREATE INDEX idx_agent_runs_parent ON agent_runs(
      workspace_id, json_extract(record_json, '\$.parentId'), started_at, id
    );
  ''');
  // 逐条转换，避免迁移时同时持有全部会话和轮次的大 JSON。
  for (final table in ['agent_sessions', 'agent_runs', 'agent_story_rounds']) {
    final ids = db.select('SELECT rowid AS migration_rowid FROM $table;');
    for (final id in ids) {
      final row = db.select(
        'SELECT workspace_id, record_json FROM $table WHERE rowid = ?;',
        [id['migration_rowid']],
      ).single;
      final record =
          jsonDecode(row['record_json'] as String) as Map<String, dynamic>;
      final compact = _compactHistory(
        db,
        row['workspace_id'] as String,
        record,
      );
      if (table == 'agent_sessions') {
        final draft = compact.remove('draft') as String;
        db.execute(
          'UPDATE agent_sessions SET record_json = ?, draft = ? WHERE rowid = ?;',
          [jsonEncode(compact), draft, id['migration_rowid']],
        );
      } else {
        db.execute('UPDATE $table SET record_json = ? WHERE rowid = ?;', [
          jsonEncode(compact),
          id['migration_rowid'],
        ]);
      }
    }
  }
}

void _migrateAgentTimelineFromV21ToV22(Database db) {
  // 用户明确授权丢弃尚未正式使用的 Agent 测试数据；其它业务表不受影响。
  db.execute('''
    DELETE FROM agent_workspaces;
    DROP TABLE agent_context_batches;
    DROP TABLE agent_story_rounds;
    DROP TABLE agent_sessions;
    DROP INDEX idx_agent_runs_session;
    ALTER TABLE agent_runs DROP COLUMN session_id;
    ALTER TABLE agent_workspaces ADD COLUMN draft TEXT NOT NULL DEFAULT '';
    CREATE TABLE agent_story_rounds (
      sequence INTEGER PRIMARY KEY AUTOINCREMENT,
      id TEXT NOT NULL UNIQUE, workspace_id TEXT NOT NULL,
      status TEXT NOT NULL, record_json TEXT NOT NULL,
      FOREIGN KEY(workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
    );
    CREATE INDEX idx_agent_story_rounds_workspace ON agent_story_rounds(workspace_id, sequence DESC);
    CREATE TABLE agent_context_batches (
      workspace_id TEXT PRIMARY KEY, id TEXT NOT NULL, record_json TEXT NOT NULL,
      FOREIGN KEY(workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
    );
  ''');
}

void _migrateChatImagesFromV22ToV23(Database db) {
  db.execute(
    "ALTER TABLE messages ADD COLUMN images_json TEXT NOT NULL DEFAULT '[]';",
  );
}

void _migratePresetSingleSystemFromV23ToV24(Database db, int sourceVersion) {
  final hasPresetTable = db
      .select(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'preset_prompts';",
      )
      .isNotEmpty;
  if (!hasPresetTable && sourceVersion < 23) {
    // 早期合法数据库尚未创建预设表，从当前完整结构开始使用。
    db.execute('''
      CREATE TABLE preset_prompts (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        messages_json TEXT NOT NULL DEFAULT '[]',
        single_system_prompt INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL
      );
    ''');
  } else {
    db.execute(
      'ALTER TABLE preset_prompts ADD COLUMN single_system_prompt INTEGER NOT NULL DEFAULT 0;',
    );
  }
}

void _migratePresetSyntaxFromV24ToV25(Database db) {
  db.execute(
    "ALTER TABLE preset_prompts ADD COLUMN syntax TEXT NOT NULL DEFAULT 'plain';",
  );
}

void _migrateWorldBooksFromV25ToV26(Database db) {
  db.execute('''
    CREATE TABLE world_books (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      entries_json TEXT NOT NULL DEFAULT '[]',
      updated_at TEXT NOT NULL
    );
  ''');
  db.execute(
    'ALTER TABLE conversations ADD COLUMN selected_world_book_id TEXT;',
  );
  db.execute(
    "ALTER TABLE preset_prompts ADD COLUMN custom_reasoning_tag TEXT NOT NULL DEFAULT '';",
  );
}

void _migratePresetRandomHeaderFromV26ToV27(Database db) {
  db.execute(
    'ALTER TABLE preset_prompts ADD COLUMN random_header INTEGER NOT NULL DEFAULT 0;',
  );
}

void _migrateWorldBookSelectionsFromV27ToV28(Database db) {
  db.execute('''
    ALTER TABLE conversations
    ADD COLUMN selected_world_book_ids_json TEXT NOT NULL DEFAULT '[]';
    UPDATE conversations
    SET selected_world_book_ids_json = json_array(selected_world_book_id)
    WHERE selected_world_book_id IS NOT NULL;
    ALTER TABLE conversations DROP COLUMN selected_world_book_id;
  ''');
}

void _migrateTrailingDirectiveFromV28ToV29(Database db) {
  db.execute(
    'ALTER TABLE conversations ADD COLUMN trailing_directive_enabled INTEGER NOT NULL DEFAULT 0;',
  );
}

// v21 的链尾取决于原始 JSON 的 UTF-8 字节及前驱哈希。
Map<String, dynamic> _compactHistory(
  Database db,
  String workspaceId,
  Map<String, dynamic> record,
) => {
  for (final entry in record.entries)
    entry.key: switch (entry.key) {
      'history' || 'childHistory' || 'inputHistory' =>
        entry.value == null
            ? null
            : _writeHistory(db, workspaceId, entry.value as List),
      'beforeWorkspace' => _compactHistory(
        db,
        workspaceId,
        entry.value as Map<String, dynamic>,
      ),
      _ => entry.value,
    },
};

String _writeHistory(
  Database database,
  String workspaceId,
  Iterable<Object?> items,
) {
  var head = '';
  final insertItem = database.prepare('''
    INSERT OR IGNORE INTO agent_history_items
      (workspace_id, id, item_json) VALUES (?, ?, ?);
  ''');
  final insert = database.prepare('''
    INSERT OR IGNORE INTO agent_history_entries
      (workspace_id, id, parent_id, item_id) VALUES (?, ?, ?, ?);
  ''');
  try {
    for (final item in items) {
      final json = jsonEncode(item);
      final itemId = sha256.convert(utf8.encode(json)).toString();
      final id = sha256.convert(utf8.encode('$head:$itemId')).toString();
      insertItem.execute([workspaceId, itemId, json]);
      insert.execute([workspaceId, id, head, itemId]);
      head = id;
    }
  } finally {
    insert.close();
    insertItem.close();
  }
  return head;
}
