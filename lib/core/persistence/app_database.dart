import 'dart:convert';
import 'dart:io';

import 'package:oh_my_llm/core/constants/app_reserved_entities.dart';
import 'package:oh_my_llm/core/persistence/sqlite_json_history.dart';
import 'package:oh_my_llm/core/persistence/sqlite_replace_all.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

const chatDatabaseFileName = 'chat_history.sqlite';

/// 应用级 SQLite 数据库，负责打开文件并维护基础 schema。
class AppDatabase {
  AppDatabase._({required this._connection, required this.path}) {
    try {
      _configure();
      _initializeSchema();
    } catch (_) {
      // schema 初始化失败（如版本不匹配被拒绝）时释放连接，避免文件句柄泄漏。
      _connection.close();
      rethrow;
    }
  }

  /// 当前滚动迁移基线：全新数据库直接创建到该版本。
  ///
  /// 历史 V9→V13 逐级迁移已退役；v13 起的已发布迁移按顺序保留。
  static const int currentSchemaVersion = 29;

  final sqlite.Database _connection;
  final String path;

  /// 是否为 `:memory:` 内存库：连接不能跨 isolate 发送，也无法用文件
  /// 路径在别的 isolate 重建，调用方只能走进程内同连接路径。
  bool get isInMemory => path == ':memory:';

  /// 打开正式数据库文件，并在首次使用时创建 schema。
  static Future<AppDatabase> open() async {
    final supportDirectory = await getApplicationSupportDirectory();
    await supportDirectory.create(recursive: true);
    final databasePath =
        '${supportDirectory.path}${Platform.pathSeparator}$chatDatabaseFileName';
    return AppDatabase._(
      connection: sqlite.sqlite3.open(databasePath),
      path: databasePath,
    );
  }

  /// 打开测试用内存数据库。
  factory AppDatabase.inMemory() {
    return AppDatabase._(
      connection: sqlite.sqlite3.openInMemory(),
      path: ':memory:',
    );
  }

  /// 以独立连接打开指定路径的文件数据库。
  ///
  /// 供后台读写 isolate 对同一文件库各持连接使用；sqlite3 connection 不能
  /// 跨 isolate 发送，跨 isolate 只能共享文件路径。
  factory AppDatabase.forPath(String path) {
    return AppDatabase._(connection: sqlite.sqlite3.open(path), path: path);
  }

  sqlite.Database get connection => _connection;

  /// 关闭数据库连接。
  void close() {
    _connection.close();
  }

  void _configure() {
    configureSqlitePragmas(_connection, isInMemory: isInMemory);
  }

  /// 校验 schema 版本与当前滚动基线是否一致，并在全新库上直接建当前 schema。
  ///
  /// - `user_version == 0`：全新数据库，创建完整当前 schema 后标记为
  ///   [currentSchemaVersion]；
  /// - `user_version == [currentSchemaVersion]`：当前版本数据库，不做任何改动；
  /// - 支持的历史 `user_version`：按顺序执行到当前版本的迁移；
  /// - 其余版本（更旧的遗留库或更新版本应用创建的库）显式拒绝，
  ///   避免仓库层在不兼容的 schema 上误读误写。
  void _initializeSchema() {
    final currentVersion =
        _connection.select('PRAGMA user_version;').single['user_version']
            as int;
    if (currentVersion == 0) {
      _createSchema();
      _connection.execute('PRAGMA user_version = $currentSchemaVersion;');
    } else if (currentVersion == currentSchemaVersion) {
      // 当前版本数据库，直接可用。
    } else if (currentVersion >= 13 && currentVersion < currentSchemaVersion) {
      if (currentVersion <= 13) _migrateFavoritesFromV13ToV14();
      if (currentVersion <= 14) _migrateMessagesFromV14ToV15();
      if (currentVersion <= 15) _migrateAgentFromV15ToV16();
      if (currentVersion <= 16) _migrateNovelFromV16ToV17();
      if (currentVersion <= 17) _migrateStoryFromV17ToV18();
      if (currentVersion <= 18) _migrateAgentDocumentsFromV18ToV19();
      if (currentVersion <= 19) _migrateAgentContextFromV19ToV20();
      if (currentVersion <= 20) _migrateAgentHistoryFromV20ToV21();
      if (currentVersion <= 21) _migrateAgentTimelineFromV21ToV22();
      if (currentVersion <= 22) _migrateChatImagesFromV22ToV23();
      if (currentVersion <= 23) {
        _migratePresetSingleSystemFromV23ToV24(sourceVersion: currentVersion);
      }
      if (currentVersion <= 24) _migratePresetSyntaxFromV24ToV25();
      if (currentVersion <= 25) _migrateWorldBooksFromV25ToV26();
      if (currentVersion <= 26) _migratePresetRandomHeaderFromV26ToV27();
      if (currentVersion <= 27) _migrateWorldBookSelectionsFromV27ToV28();
      _migrateTrailingDirectiveFromV28ToV29();
    } else {
      throw AppDatabaseSchemaVersionException(currentVersion);
    }
  }

  void _migrateChatImagesFromV22ToV23() {
    _connection.execute('BEGIN IMMEDIATE;');
    try {
      _connection.execute(
        "ALTER TABLE messages ADD COLUMN images_json TEXT NOT NULL DEFAULT '[]';",
      );
      _connection.execute('PRAGMA user_version = 23; COMMIT;');
    } catch (_) {
      _connection.execute('ROLLBACK;');
      rethrow;
    }
  }

  void _migrateWorldBookSelectionsFromV27ToV28() {
    _connection.execute('BEGIN IMMEDIATE;');
    try {
      _connection.execute('''
        ALTER TABLE conversations
        ADD COLUMN selected_world_book_ids_json TEXT NOT NULL DEFAULT '[]';
        UPDATE conversations
        SET selected_world_book_ids_json = json_array(selected_world_book_id)
        WHERE selected_world_book_id IS NOT NULL;
        ALTER TABLE conversations DROP COLUMN selected_world_book_id;
        PRAGMA user_version = 28;
        COMMIT;
      ''');
    } catch (_) {
      _connection.execute('ROLLBACK;');
      rethrow;
    }
  }

  void _migrateTrailingDirectiveFromV28ToV29() {
    _connection.execute('BEGIN IMMEDIATE;');
    try {
      _connection.execute(
        'ALTER TABLE conversations ADD COLUMN trailing_directive_enabled INTEGER NOT NULL DEFAULT 0;',
      );
      _connection.execute('PRAGMA user_version = 29; COMMIT;');
    } catch (_) {
      _connection.execute('ROLLBACK;');
      rethrow;
    }
  }

  void _createWorldBooksTable() {
    _connection.execute('''
      CREATE TABLE world_books (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        entries_json TEXT NOT NULL DEFAULT '[]',
        updated_at TEXT NOT NULL
      );
    ''');
  }

  void _migrateWorldBooksFromV25ToV26() {
    _connection.execute('BEGIN IMMEDIATE;');
    try {
      _createWorldBooksTable();
      _connection.execute(
        'ALTER TABLE conversations ADD COLUMN selected_world_book_id TEXT;',
      );
      _connection.execute(
        "ALTER TABLE preset_prompts ADD COLUMN custom_reasoning_tag TEXT NOT NULL DEFAULT '';",
      );
      _connection.execute('PRAGMA user_version = 26; COMMIT;');
    } catch (_) {
      _connection.execute('ROLLBACK;');
      rethrow;
    }
  }

  void _migratePresetRandomHeaderFromV26ToV27() {
    _connection.execute('BEGIN IMMEDIATE;');
    try {
      _connection.execute(
        'ALTER TABLE preset_prompts ADD COLUMN random_header INTEGER NOT NULL DEFAULT 0;',
      );
      _connection.execute('PRAGMA user_version = 27; COMMIT;');
    } catch (_) {
      _connection.execute('ROLLBACK;');
      rethrow;
    }
  }

  void _migratePresetSingleSystemFromV23ToV24({required int sourceVersion}) {
    _connection.execute('BEGIN IMMEDIATE;');
    try {
      final hasPresetTable = _connection
          .select(
            "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'preset_prompts';",
          )
          .isNotEmpty;
      if (!hasPresetTable && sourceVersion < 23) {
        // 早期合法数据库尚未创建预设表，从当前完整结构开始使用。
        _connection.execute('''
          CREATE TABLE preset_prompts (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            messages_json TEXT NOT NULL DEFAULT '[]',
            single_system_prompt INTEGER NOT NULL DEFAULT 0,
            updated_at TEXT NOT NULL
          );
        ''');
      } else {
        _connection.execute(
          'ALTER TABLE preset_prompts ADD COLUMN single_system_prompt INTEGER NOT NULL DEFAULT 0;',
        );
      }
      _connection.execute('PRAGMA user_version = 24; COMMIT;');
    } catch (_) {
      _connection.execute('ROLLBACK;');
      rethrow;
    }
  }

  void _migratePresetSyntaxFromV24ToV25() {
    _connection.execute('BEGIN IMMEDIATE;');
    try {
      _connection.execute(
        "ALTER TABLE preset_prompts ADD COLUMN syntax TEXT NOT NULL DEFAULT 'plain';",
      );
      _connection.execute('PRAGMA user_version = 25; COMMIT;');
    } catch (_) {
      _connection.execute('ROLLBACK;');
      rethrow;
    }
  }

  /// 播种系统"未分类"收藏夹；已存在时跳过（幂等）。
  void _seedSystemFavoriteCollection() {
    _connection.execute(
      'INSERT OR IGNORE INTO collections (id, name, created_at) VALUES (?, ?, ?);',
      [
        AppReservedEntities.uncategorizedFavoriteCollectionId,
        AppReservedEntities.uncategorizedFavoriteCollectionName,
        DateTime.now().toIso8601String(),
      ],
    );
  }

  /// 判断 [tableName] 是否已存在名为 [columnName] 的列。
  bool _hasColumn(String tableName, String columnName) {
    return _connection
        .select('PRAGMA table_info($tableName);')
        .any((row) => row['name'] == columnName);
  }

  /// favorites 表 v14 结构；[tableName] 供迁移重建时使用中间表名。
  String _favoritesTableV14Ddl(String tableName) =>
      '''
      CREATE TABLE IF NOT EXISTS $tableName (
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
    ''';

  /// v13 → v14：把"未分类"从 null 归属语义升级为固定系统收藏夹。
  ///
  /// SQLite 无法原地修改列约束与外键动作，必须重建 favorites 表：
  /// 单事务内播种系统收藏夹、按新结构回填数据、校验外键后提交；
  /// 任一步失败整体回滚，原 v13 数据保持可读。
  void _migrateFavoritesFromV13ToV14() {
    _connection.execute('BEGIN;');
    try {
      // 兼容缺口：历史上有未经 master 的构建把 user_version 写成 13，
      // favorites 却停留在无 title 列的旧结构（title 由 V10 迁移引入）。
      // 该自愈随本临时迁移一起退役：v13→v14 迁移删除时一并删除。
      if (!_hasColumn('favorites', 'title')) {
        _connection.execute('ALTER TABLE favorites ADD COLUMN title TEXT;');
      }
      // 按固定 ID 播种系统夹，不按名称复用可能存在的同名普通行。
      _seedSystemFavoriteCollection();

      _connection.execute(_favoritesTableV14Ddl('favorites_v14'));
      // null/空串/孤儿归属统一写入系统收藏夹；归属时间以收藏时间落定。
      _connection.execute(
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
      _connection.execute('DROP TABLE favorites;');
      _connection.execute('ALTER TABLE favorites_v14 RENAME TO favorites;');
      _connection.execute(
        'CREATE INDEX IF NOT EXISTS idx_favorites_created_at '
        'ON favorites(created_at DESC);',
      );
      _connection.execute(
        'CREATE INDEX IF NOT EXISTS idx_favorites_collection_created '
        'ON favorites(collection_id, created_at DESC, id DESC);',
      );
      _connection.execute(
        'CREATE INDEX IF NOT EXISTS idx_favorites_collection_assigned '
        'ON favorites(collection_id, collection_assigned_at DESC);',
      );

      final violations = _connection.select('PRAGMA foreign_key_check;');
      if (violations.isNotEmpty) {
        throw StateError('v13→v14 迁移后外键校验失败，已回滚');
      }
      _connection.execute('PRAGMA user_version = 14;');
      _connection.execute('COMMIT;');
    } catch (_) {
      _connection.execute('ROLLBACK;');
      rethrow;
    }
  }

  /// v14 → v15：消息行增加可选 Token 用量 JSON。
  void _migrateMessagesFromV14ToV15() {
    _connection.execute('BEGIN;');
    try {
      _connection.execute(
        'ALTER TABLE messages ADD COLUMN token_usage_json TEXT;',
      );
      _connection.execute('PRAGMA user_version = 15;');
      _connection.execute('COMMIT;');
    } catch (_) {
      _connection.execute('ROLLBACK;');
      rethrow;
    }
  }

  void _migrateAgentFromV15ToV16() {
    _connection.execute('BEGIN;');
    try {
      _createAgentSchema();
      _connection.execute('PRAGMA user_version = 16;');
      _connection.execute('COMMIT;');
    } catch (_) {
      _connection.execute('ROLLBACK;');
      rethrow;
    }
  }

  /// Agent 数据具有独立所有权，不引用 Chat 消息或对话表。
  void _createAgentSchema() {
    _connection.execute('''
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

  void _createNovelSchema() {
    _connection.execute('''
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
  }

  /// 一次迁移完成旧工作区到初始会话的归属转换，不在读取时保留兼容分支。
  void _migrateNovelFromV16ToV17() {
    _connection.execute('BEGIN;');
    try {
      _createNovelSchema();
      final rows = _connection.select(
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
        _connection.execute(
          'INSERT INTO agent_sessions VALUES (?, ?, ?, ?, ?);',
          [
            row['id'],
            'initial',
            '会话 1',
            row['updated_at'],
            jsonEncode(session),
          ],
        );
        _connection.execute(
          'UPDATE agent_workspaces SET record_json = ? WHERE id = ?;',
          [
            jsonEncode({
              'version': 2,
              'title': old['title'],
              'activeSessionId': 'initial',
            }),
            row['id'],
          ],
        );
      }
      _connection.execute(
        "UPDATE agent_document_revisions SET document_id = workspace_id || ':' || name;",
      );
      _connection.execute('PRAGMA user_version = 17;');
      _connection.execute('COMMIT;');
    } catch (_) {
      _connection.execute('ROLLBACK;');
      rethrow;
    }
  }

  void _createStorySchema() {
    _connection.execute('''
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

  void _migrateStoryFromV17ToV18() {
    _connection.execute('BEGIN;');
    try {
      _createStorySchema();
      _connection.execute('PRAGMA user_version = 18;');
      _connection.execute('COMMIT;');
    } catch (_) {
      _connection.execute('ROLLBACK;');
      rethrow;
    }
  }

  /// 文档采用覆盖保存；仅保留正式轮次所需的撤回快照。
  void _migrateAgentDocumentsFromV18ToV19() {
    _connection.execute('BEGIN;');
    try {
      _connection.execute('''CREATE TABLE agent_documents (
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
      final writes = _connection.select('''SELECT workspace_id, name, source_run_id, MIN(revision) AS first_revision
        FROM agent_document_revisions WHERE source_run_id IN (SELECT id FROM agent_story_rounds WHERE status IN ('pending', 'committed'))
        GROUP BY workspace_id, name, source_run_id;''');
      for (final write in writes) {
        final previous = _connection
            .select(
              '''SELECT * FROM agent_document_revisions d
          WHERE workspace_id = ? AND name = ? AND revision < ?
          AND NOT EXISTS (SELECT 1 FROM agent_story_rounds s WHERE s.id = d.source_run_id AND s.status IN ('withdrawn', 'discarded'))
          ORDER BY revision DESC LIMIT 1;''',
              [write['workspace_id'], write['name'], write['first_revision']],
            )
            .firstOrNull;
        _connection.execute(
          'INSERT INTO agent_document_undo VALUES (?, ?, ?, ?, ?);',
          [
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
          ],
        );
      }
      _connection.execute('''DROP TABLE agent_document_revisions;
        ALTER TABLE agent_configurations RENAME TO agent_configurations_old;
        CREATE TABLE agent_configurations (
          workspace_id TEXT NOT NULL, name TEXT NOT NULL, record_json TEXT NOT NULL,
          PRIMARY KEY(workspace_id, name),
          FOREIGN KEY(workspace_id) REFERENCES agent_workspaces(id) ON DELETE CASCADE
        );''');
      for (final row in _connection.select(
        'SELECT * FROM agent_configurations_old ORDER BY revision;',
      )) {
        final record =
            jsonDecode(row['record_json'] as String) as Map<String, dynamic>;
        record.remove('revision');
        _connection.execute(
          'INSERT OR REPLACE INTO agent_configurations VALUES (?, ?, ?);',
          [row['workspace_id'], record['name'], jsonEncode(record)],
        );
      }
      _connection.execute(
        'DROP TABLE agent_configurations_old; PRAGMA user_version = 19; COMMIT;',
      );
    } catch (_) {
      _connection.execute('ROLLBACK;');
      rethrow;
    }
  }

  void _migrateAgentContextFromV19ToV20() {
    _connection.execute('BEGIN;');
    try {
      _connection.execute('''
        CREATE TABLE agent_context_batches (
          sequence INTEGER PRIMARY KEY AUTOINCREMENT,
          workspace_id TEXT NOT NULL, session_id TEXT NOT NULL,
          id TEXT NOT NULL, record_json TEXT NOT NULL,
          UNIQUE(workspace_id, session_id, id),
          FOREIGN KEY(workspace_id, session_id)
            REFERENCES agent_sessions(workspace_id, id) ON DELETE CASCADE
        );
        PRAGMA user_version = 20;
        COMMIT;
      ''');
    } catch (_) {
      _connection.execute('ROLLBACK;');
      rethrow;
    }
  }

  void _migrateAgentHistoryFromV20ToV21() {
    _connection.execute('BEGIN;');
    try {
      _connection.execute('''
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
      final histories = SqliteJsonHistory(_connection);
      // 逐条转换，避免迁移时同时持有全部会话和轮次的大 JSON。
      for (final table in [
        'agent_sessions',
        'agent_runs',
        'agent_story_rounds',
      ]) {
        final ids = _connection.select(
          'SELECT rowid AS migration_rowid FROM $table;',
        );
        for (final id in ids) {
          final row = _connection.select(
            'SELECT workspace_id, record_json FROM $table WHERE rowid = ?;',
            [id['migration_rowid']],
          ).single;
          final record =
              jsonDecode(row['record_json'] as String) as Map<String, dynamic>;
          final compact = histories.compact(
            row['workspace_id'] as String,
            record,
          );
          if (table == 'agent_sessions') {
            final draft = compact.remove('draft') as String;
            _connection.execute(
              'UPDATE agent_sessions SET record_json = ?, draft = ? WHERE rowid = ?;',
              [jsonEncode(compact), draft, id['migration_rowid']],
            );
          } else {
            _connection.execute(
              'UPDATE $table SET record_json = ? WHERE rowid = ?;',
              [jsonEncode(compact), id['migration_rowid']],
            );
          }
        }
      }
      _connection.execute('PRAGMA user_version = 21; COMMIT;');
    } catch (_) {
      _connection.execute('ROLLBACK;');
      rethrow;
    }
  }

  /// 清空获授权的 Agent 测试数据，作品直接拥有唯一时间线。
  void _migrateAgentTimelineFromV21ToV22() {
    _connection.execute('BEGIN IMMEDIATE;');
    try {
      // 用户明确授权丢弃尚未正式使用的 Agent 测试数据；其它业务表不受影响。
      _connection.execute('''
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
        PRAGMA user_version = 22;
        COMMIT;
      ''');
    } catch (_) {
      _connection.execute('ROLLBACK;');
      rethrow;
    }
  }

  /// 创建全部业务表和索引（全新安装时使用）。
  void _createSchema() {
    _createWorldBooksTable();
    _createAgentSchema();
    _createNovelSchema();
    _createStorySchema();
    _migrateAgentDocumentsFromV18ToV19();
    _migrateAgentContextFromV19ToV20();
    _migrateAgentHistoryFromV20ToV21();
    _migrateAgentTimelineFromV21ToV22();
    _connection.execute('''
      CREATE TABLE IF NOT EXISTS conversations (
        id TEXT PRIMARY KEY,
        title TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        selected_model_id TEXT,
        selected_preset_prompt_id TEXT,
        selected_world_book_ids_json TEXT NOT NULL DEFAULT '[]',
        reasoning_enabled INTEGER NOT NULL DEFAULT 0,
        reasoning_effort TEXT NOT NULL,
        selected_checkpoint_id TEXT,
        excluded_message_ids_json TEXT NOT NULL DEFAULT '[]',
        auto_retry_enabled INTEGER NOT NULL DEFAULT 0,
        trailing_directive_enabled INTEGER NOT NULL DEFAULT 0
      );
    ''');
    _connection.execute('''
      CREATE TABLE IF NOT EXISTS messages (
        id TEXT PRIMARY KEY,
        conversation_id TEXT NOT NULL,
        node_index INTEGER NOT NULL,
        parent_id TEXT,
        role TEXT NOT NULL,
        content TEXT NOT NULL,
        reasoning_content TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        assistant_model_display_name TEXT NOT NULL DEFAULT '匿名模型',
        user_message_segments_json TEXT NOT NULL DEFAULT '[]',
        applied_checkpoint_title TEXT NOT NULL DEFAULT '',
        template_prompt_id TEXT DEFAULT NULL,
        template_variable_values_json TEXT NOT NULL DEFAULT '{}',
        finish_reason TEXT DEFAULT NULL,
        token_usage_json TEXT,
        images_json TEXT NOT NULL DEFAULT '[]',
        FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
      );
    ''');
    _connection.execute('''
      CREATE TABLE IF NOT EXISTS conversation_branch_selections (
        conversation_id TEXT NOT NULL,
        parent_id TEXT NOT NULL,
        child_id TEXT NOT NULL,
        PRIMARY KEY (conversation_id, parent_id),
        FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
      );
    ''');
    _connection.execute('''
      CREATE INDEX IF NOT EXISTS idx_conversations_updated_at
      ON conversations(updated_at DESC);
    ''');
    _connection.execute('''
      CREATE INDEX IF NOT EXISTS idx_messages_conversation_node_index
      ON messages(conversation_id, node_index);
    ''');
    _connection.execute('''
      CREATE INDEX IF NOT EXISTS idx_messages_conversation_parent
      ON messages(conversation_id, parent_id);
    ''');
    _connection.execute('''
      CREATE TABLE IF NOT EXISTS preset_prompts (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        messages_json TEXT NOT NULL DEFAULT '[]',
        single_system_prompt INTEGER NOT NULL DEFAULT 0,
        syntax TEXT NOT NULL DEFAULT 'plain',
        custom_reasoning_tag TEXT NOT NULL DEFAULT '',
        random_header INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL
      );
    ''');
    _connection.execute('''
      CREATE TABLE IF NOT EXISTS fixed_prompt_sequences (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        steps_json TEXT NOT NULL DEFAULT '[]',
        updated_at TEXT NOT NULL
      );
    ''');
    _connection.execute('''
      CREATE TABLE IF NOT EXISTS collections (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        created_at TEXT NOT NULL
      );
    ''');
    _connection.execute(_favoritesTableV14Ddl('favorites'));
    _connection.execute('''
      CREATE INDEX IF NOT EXISTS idx_favorites_created_at
      ON favorites(created_at DESC);
    ''');
    _connection.execute('''
      CREATE INDEX IF NOT EXISTS idx_favorites_collection_created
      ON favorites(collection_id, created_at DESC, id DESC);
    ''');
    _connection.execute('''
      CREATE INDEX IF NOT EXISTS idx_favorites_collection_assigned
      ON favorites(collection_id, collection_assigned_at DESC);
    ''');
    // 全新 schema 建完 collections/favorites 后立即播种系统收藏夹。
    _seedSystemFavoriteCollection();
    _connection.execute('''
      CREATE TABLE IF NOT EXISTS template_prompts (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        content TEXT NOT NULL,
        variables_json TEXT NOT NULL DEFAULT '[]',
        updated_at TEXT NOT NULL
      );
    ''');
    _connection.execute('''
      CREATE TABLE IF NOT EXISTS memory_prompts (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        content TEXT NOT NULL,
        updated_at TEXT NOT NULL
      );
    ''');
    _connection.execute('''
      CREATE TABLE IF NOT EXISTS conversation_checkpoints (
        id TEXT PRIMARY KEY,
        conversation_id TEXT NOT NULL,
        title TEXT NOT NULL,
        content TEXT NOT NULL,
        parent_checkpoint_id TEXT,
        covered_until_message_id TEXT,
        source_memory_prompt_name TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
      );
    ''');
    _connection.execute('''
      CREATE INDEX IF NOT EXISTS idx_conversation_checkpoints_conversation_created_at
      ON conversation_checkpoints(conversation_id, created_at DESC);
    ''');
  }
}

/// 数据库 schema 版本与当前滚动基线不匹配时抛出。
///
/// 低于 [AppDatabase.currentSchemaVersion] 说明是旧版应用遗留的数据库，
/// 高于则说明由更新版本的应用创建；两者都无法在当前代码下安全读写。
class AppDatabaseSchemaVersionException implements Exception {
  AppDatabaseSchemaVersionException(this.version);

  /// 数据库实际报告的 user_version。
  final int version;

  @override
  String toString() {
    if (version < AppDatabase.currentSchemaVersion) {
      return '不支持的旧版数据库 schema（user_version=$version < '
          '${AppDatabase.currentSchemaVersion}）：已超出自动升级范围，'
          '请使用当前版本重建或迁移数据';
    }
    return '数据库 schema 由更新版本的应用创建（user_version=$version > '
        '${AppDatabase.currentSchemaVersion}）：当前版本拒绝打开以避免损坏数据';
  }
}
