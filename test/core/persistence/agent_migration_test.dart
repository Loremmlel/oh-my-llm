import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_llm/core/persistence/app_database.dart';
import 'package:oh_my_llm/features/agent/data/sqlite_agent_store.dart';
import 'package:oh_my_llm/features/agent/domain/agent_models.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'fixture_database.dart';

void main() {
  test('完整 v16 工作区顺序迁移至单时间线并清空获授权的测试数据', () {
    final (path, old) = openFixtureDatabaseAtVersion(16);
    // 固定旧版 wire 数据，不能使用当前 codec 伪造历史兼容样本。
    final history = [
      {'type': 'text', 'role': 'system', 'text': '原系统提示词'},
      {'type': 'text', 'role': 'user', 'text': '原任务'},
      {
        'type': 'assistant',
        'text': '原回复',
        'reasoning': '原摘要',
        'protocol': 'responses',
        'endpoint': 'https://example.com/v1/responses',
        'model': 'old-model',
        'items': [
          {
            'type': 'reasoning',
            'encrypted_content': 'opaque-native-value',
            'summary': <Object?>[],
          },
        ],
        'calls': <Object?>[],
      },
    ];
    old.execute('INSERT INTO agent_workspaces VALUES (?, ?, ?)', [
      'novel',
      '2026-09-12',
      jsonEncode({
        'version': 1,
        'id': 'novel',
        'title': '旧作品',
        'modelId': 'old-model',
        'instructions': '旧预设',
        'draft': '未发送草稿',
        'history': history,
      }),
    ]);
    for (var revision = 1; revision <= 2; revision++) {
      old.execute('INSERT INTO agent_document_revisions VALUES (?, ?, ?, ?)', [
        'novel',
        '正文',
        revision,
        '原文 $revision',
      ]);
    }
    old.execute('INSERT INTO agent_runs VALUES (?, ?, ?, ?, ?)', [
      'run',
      'novel',
      '2026-09-12',
      'completed',
      jsonEncode({
        'version': 1,
        'id': 'run',
        'workspaceId': 'novel',
        'parentId': null,
        'role': 'coordinator',
        'status': 'completed',
        'prompt': '原任务',
        'startedAt': '2026-09-12T00:00:00',
        'content': '原回复',
        'error': '',
        'modelCalls': 1,
        'usage': null,
        'steps': <Object?>[],
      }),
    ]);
    old.close();
    final database = AppDatabase.forPath(path);
    addTearDown(database.close);
    expect(
      database.connection.select('PRAGMA user_version').single['user_version'],
      AppDatabase.currentSchemaVersion,
    );
    expect(SqliteAgentStore(database).loadWorkspace('novel'), isNull);
    expect(
      database.connection.select('SELECT * FROM agent_documents'),
      isEmpty,
    );
    expect(database.connection.select('SELECT * FROM agent_runs'), isEmpty);
  });
  test('旧工作区包络损坏时整体回滚迁移，不遗留新表或提高版本', () {
    final (path, old) = openFixtureDatabaseAtVersion(16);
    // 明确验证损坏的旧版记录，缺少 title/history 等必要字段。
    old.execute('INSERT INTO agent_workspaces VALUES (?, ?, ?)', [
      'n',
      '2026-09-12',
      '{"version":1,"id":"n"}',
    ]);
    old.close();
    expect(() => AppDatabase.forPath(path), throwsFormatException);
    final check = sqlite.sqlite3.open(path);
    addTearDown(check.close);
    expect(check.select('PRAGMA user_version').single['user_version'], 16);
    expect(
      check.select(
        "SELECT name FROM sqlite_master WHERE name = 'agent_sessions'",
      ),
      isEmpty,
    );
    expect(
      check
          .select('SELECT record_json FROM agent_workspaces')
          .single['record_json'],
      '{"version":1,"id":"n"}',
    );
  });

  test('完整 v17 数据库顺序迁移并清空旧 Agent 配置正文和记录', () {
    final (path, old) = openFixtureDatabaseAtVersion(17);
    // 固定已发布版本的 wire 数据，避免用新版构造器提前升级被测数据。
    final config = {
      'name': '旧方案',
      'revision': 1,
      'modelId': 'model',
      'preset': '旧预设',
      'presetRoles': ['coordinator', 'writer'],
      'roles': {
        'writer': {'modelId': 'writer-model', 'instructions': '旧写作规则'},
      },
    };
    final session = {
      'version': 2,
      'id': 'novel',
      'title': '旧小说',
      'sessionId': 'initial',
      'sessionTitle': '旧会话',
      'configuration': config,
      'references': <Object?>[],
      'referencesFrozen': true,
      'modelId': 'model',
      'instructions': '旧预设',
      'draft': '未发送的原输入',
      'history': [
        {'type': 'text', 'role': 'user', 'text': '原开场'},
      ],
    };
    old.execute('INSERT INTO agent_workspaces VALUES (?, ?, ?)', [
      'novel',
      '2026-09-15',
      jsonEncode({'version': 2, 'title': '旧小说', 'activeSessionId': 'initial'}),
    ]);
    old.execute('INSERT INTO agent_sessions VALUES (?, ?, ?, ?, ?)', [
      'novel',
      'initial',
      '旧会话',
      '2026-09-15',
      jsonEncode(session),
    ]);
    old.execute('INSERT INTO agent_configurations VALUES (?, ?, ?)', [
      'novel',
      1,
      jsonEncode(config),
    ]);
    old.execute(
      'INSERT INTO agent_document_revisions VALUES (?, ?, ?, ?, ?, ?)',
      ['novel', '正文', 1, '旧正文', 'document-id', 'document'],
    );
    final record = jsonEncode({
      'version': 1,
      'id': 'run',
      'workspaceId': 'novel',
      'sessionId': 'initial',
      'parentId': null,
      'role': 'coordinator',
      'status': 'completed',
      'prompt': '原开场',
      'startedAt': '2026-09-15T00:00:00',
      'content': '旧正文',
      'error': '',
      'modelCalls': 1,
      'usage': null,
      'steps': <Object?>[],
    });
    old.execute('INSERT INTO agent_runs VALUES (?, ?, ?, ?, ?, ?)', [
      'run',
      'novel',
      '2026-09-15',
      'completed',
      record,
      'initial',
    ]);
    old.close();
    final database = AppDatabase.forPath(path);
    addTearDown(database.close);
    final store = SqliteAgentStore(database);
    expect(
      database.connection.select('PRAGMA user_version').single['user_version'],
      AppDatabase.currentSchemaVersion,
    );
    expect(store.loadWorkspace('novel'), isNull);
    expect(store.loadRun('novel', 'run'), isNull);
    expect(store.listConfigurations('novel'), isEmpty);
    expect(store.listDocuments('novel'), isEmpty);
    expect(database.connection.select('PRAGMA foreign_key_check'), isEmpty);
  });

  test('完整 v18 正文与撤回记录经过顺序迁移后按授权清空', () {
    final (path, old) = openFixtureDatabaseAtVersion(18);
    // 已发布 v18 的实际 wire 格式，包括随后被移除的版本字段。
    final config = {
      'name': '默认',
      'revision': 1,
      'modelId': 'm',
      'preset': '旧文风',
      'presetRoles': ['coordinator'],
      'roles': <String, Object?>{},
    };
    final session = {
      'version': 2,
      'id': 'w',
      'title': '小说',
      'sessionId': 'initial',
      'sessionTitle': '会话',
      'configuration': config,
      'references': <Object?>[],
      'referencesFrozen': true,
      'modelId': 'm',
      'instructions': '',
      'draft': '原指令',
      'history': <Object?>[],
    };
    old.execute('INSERT INTO agent_workspaces VALUES (?, ?, ?)', [
      'w',
      '2026',
      jsonEncode({'version': 2, 'title': '小说', 'activeSessionId': 'initial'}),
    ]);
    old.execute('INSERT INTO agent_sessions VALUES (?, ?, ?, ?, ?)', [
      'w',
      'initial',
      '会话',
      '2026',
      jsonEncode(session),
    ]);
    for (var version = 1; version <= 2; version++) {
      old.execute('INSERT INTO agent_configurations VALUES (?, ?, ?)', [
        'w',
        version,
        jsonEncode({...config, 'revision': version, 'preset': '文风 $version'}),
      ]);
    }
    for (var version = 1; version <= 4; version++) {
      final run = version <= 2 ? 'first' : 'second';
      old.execute(
        'INSERT INTO agent_document_revisions VALUES (?, ?, ?, ?, ?, ?, ?)',
        ['w', '正文', version, '稿 $version', 'doc', 'document', run],
      );
    }
    for (final entry in [('first', 2, 0), ('second', 4, 1)]) {
      final (id, revision, stateRevision) = entry;
      final state = {
        'version': 1,
        'revision': stateRevision,
        'rows': <Object?>[],
      };
      final after = {...state, 'revision': stateRevision + 1};
      final round = {
        'version': 1,
        'id': id,
        'stateAgentId': '$id-state',
        'beforeWorkspace': session,
        'document': {
          'id': 'doc',
          'name': '正文',
          'content': '稿 $revision',
          'revision': revision,
          'kind': 'document',
        },
        'beforeState': state,
        'afterState': after,
        'status': 'committed',
        'operations': <Object?>[],
      };
      old.execute(
        'INSERT INTO agent_story_rounds (id, workspace_id, session_id, status, record_json) VALUES (?, ?, ?, ?, ?)',
        [id, 'w', 'initial', 'committed', jsonEncode(round)],
      );
    }
    old.execute('INSERT INTO agent_story_states VALUES (?, ?)', [
      'w',
      jsonEncode({'version': 1, 'revision': 2, 'rows': <Object?>[]}),
    ]);
    old.close();
    final database = AppDatabase.forPath(path);
    addTearDown(database.close);
    final store = SqliteAgentStore(database);
    expect(
      database.connection.select('PRAGMA user_version').single['user_version'],
      AppDatabase.currentSchemaVersion,
    );
    expect(
      database.connection.select(
        "SELECT name FROM sqlite_master WHERE name = 'agent_document_revisions'",
      ),
      isEmpty,
    );
    expect(store.listDocuments('w'), isEmpty);
    expect(store.listConfigurations('w'), isEmpty);
    expect(store.listStoryRounds('w'), isEmpty);
    expect(store.loadWorkspace('w'), isNull);
    expect(database.connection.select('PRAGMA foreign_key_check'), isEmpty);
  });

  test('完整已发布 v19 顺序升级后清空旧 Agent 测试设定', () {
    final (path, old) = openFixtureDatabaseAtVersion(19);
    // 迁移边界使用已发布 wire 格式，不由新模型生成旧记录。
    final workspace = jsonEncode({
      'version': 2,
      'id': 'novel',
      'title': '旧小说',
      'sessionId': 'initial',
      'sessionTitle': '会话 1',
      'configuration': {
        'name': '默认',
        'modelId': 'model',
        'preset': '既有文风',
        'presetRoles': ['writer'],
        'roles': {
          'writer': {'modelId': null, 'instructions': '用户自己的写作规则'},
        },
      },
      'modelId': 'model',
      'instructions': '',
      'references': <Object?>[],
      'draft': '原草稿',
      'history': <Object?>[],
    });
    old.execute('INSERT INTO agent_workspaces VALUES (?, ?, ?)', [
      'novel',
      '2026-09-15',
      jsonEncode({'version': 2, 'title': '旧小说', 'activeSessionId': 'initial'}),
    ]);
    old.execute('INSERT INTO agent_sessions VALUES (?, ?, ?, ?, ?)', [
      'novel',
      'initial',
      '会话 1',
      '2026-09-15',
      workspace,
    ]);
    old.execute('INSERT INTO agent_documents VALUES (?, ?, ?, ?, ?, ?)', [
      'novel',
      '世界',
      '旧设定',
      'world',
      'worldBook',
      null,
    ]);
    old.close();
    final database = AppDatabase.forPath(path);
    addTearDown(database.close);
    final store = SqliteAgentStore(database);
    expect(
      database.connection.select('PRAGMA user_version').single['user_version'],
      AppDatabase.currentSchemaVersion,
    );
    expect(store.loadWorkspace('novel'), isNull);
    expect(store.listDocuments('novel'), isEmpty);
    expect(store.readContextBatch('novel'), isNull);
    database.close();
    final reopened = AppDatabase.forPath(path);
    addTearDown(reopened.close);
    expect(SqliteAgentStore(reopened).loadWorkspace('novel'), isNull);
  });

  for (final malformed in [false, true]) {
    test(malformed ? '损坏历史使迁移整体回滚，原草稿和正文仍在旧库' : '已发布 v20 历史经过顺序迁移并清空旧 Agent 测试数据，重开不重复迁移', () {
      final (path, old) = openFixtureDatabaseAtVersion(20);
      // 固定已发布格式，迁移不依赖当前 codec 生成历史样本。
      final history = [
        {'type': 'text', 'role': 'user', 'text': '原开场'},
        {
          'type': 'assistant',
          'text': '正文',
          'reasoning': '推理摘要',
          'protocol': 'responses',
          'endpoint': 'https://example.com/v1/responses',
          'model': 'old-model',
          'items': [
            {
              'type': 'reasoning',
              'encrypted_content': 'original-native-value',
              'summary': <Object?>[],
            },
          ],
          'calls': <Object?>[],
        },
      ];
      final workspace = <String, dynamic>{
        'version': 2,
        'id': 'novel',
        'title': '旧小说',
        'sessionId': 'initial',
        'sessionTitle': '原会话',
        'modelId': 'old-model',
        'instructions': '旧规则',
        'configuration': {
          'name': '旧方案',
          'modelId': 'old-model',
          'preset': '旧规则',
          'presetRoles': ['writer'],
          'roles': <String, Object?>{},
        },
        'references': <Object?>[],
        'draft': '未发送',
        'history': history,
      };
      final run = <String, dynamic>{
        'version': 1,
        'id': 'root',
        'workspaceId': 'novel',
        'sessionId': 'initial',
        'parentId': null,
        'role': 'coordinator',
        'status': 'completed',
        'prompt': '原开场',
        'startedAt': '2026-09-15T00:00:00',
        'content': '正文',
        'error': '',
        'modelCalls': 1,
        'usage': null,
        'steps': <Object?>[],
        'childHistory': <Object?>[],
        'inputHistory': history,
      };
      final round = <String, dynamic>{
        'version': 1,
        'id': 'root',
        'stateAgentId': 'state',
        'beforeWorkspace': workspace,
        'document': {
          'id': 'prose',
          'name': '正文',
          'kind': 'document',
          'content': '原文永久保留',
        },
        'beforeState': {'version': 1, 'revision': 0, 'rows': <Object?>[]},
        'afterState': {'version': 1, 'revision': 1, 'rows': <Object?>[]},
        'status': 'committed',
        'operations': <Object?>[],
      };
      old.execute('INSERT INTO agent_workspaces VALUES (?, ?, ?)', [
        'novel',
        '2026-09-15',
        jsonEncode({
          'version': 2,
          'title': '旧小说',
          'activeSessionId': 'initial',
        }),
      ]);
      old.execute('INSERT INTO agent_sessions VALUES (?, ?, ?, ?, ?)', [
        'novel',
        'initial',
        '原会话',
        '2026-09-15',
        jsonEncode(workspace),
      ]);
      old.execute('INSERT INTO agent_runs VALUES (?, ?, ?, ?, ?, ?)', [
        'root',
        'novel',
        '2026-09-15',
        'completed',
        jsonEncode(run),
        'initial',
      ]);
      old.execute(
        'INSERT INTO agent_story_rounds (id, workspace_id, session_id, status, record_json) VALUES (?, ?, ?, ?, ?)',
        [
          'root',
          'novel',
          'initial',
          'committed',
          jsonEncode(
            malformed
                ? {
                    ...round,
                    'beforeWorkspace': {...workspace, 'history': '损坏的旧数组'},
                  }
                : round,
          ),
        ],
      );
      old.execute(
        'INSERT INTO agent_context_batches (workspace_id, session_id, id, record_json) VALUES (?, ?, ?, ?)',
        [
          'novel',
          'initial',
          'summary',
          jsonEncode({
            'version': 1,
            'id': 'summary',
            'roundIds': ['root'],
            'summary': '旧总结',
            'summaryRunId': null,
            'status': 'active',
          }),
        ],
      );
      old.close();
      if (malformed) {
        expect(() => AppDatabase.forPath(path), throwsA(anything));
        final raw = sqlite.sqlite3.open(path);
        addTearDown(raw.close);
        expect(raw.select('PRAGMA user_version').single['user_version'], 20);
        expect(
          raw
              .select('SELECT record_json FROM agent_sessions')
              .single['record_json'],
          jsonEncode(workspace),
        );
        expect(
          raw.select(
            "SELECT name FROM sqlite_master WHERE name LIKE 'agent_history_%'",
          ),
          isEmpty,
        );
      } else {
        var database = AppDatabase.forPath(path);
        try {
          for (var open = 0; open < 2; open++) {
            final store = SqliteAgentStore(database);
            expect(
              database.connection
                  .select('PRAGMA user_version')
                  .single['user_version'],
              AppDatabase.currentSchemaVersion,
            );
            expect(store.loadWorkspace('novel'), isNull);
            expect(store.loadRun('novel', 'root'), isNull);
            expect(store.readStoryRound('novel', 'root'), isNull);
            expect(store.readContextBatch('novel'), isNull);
            expect(
              database.connection.select('SELECT * FROM agent_history_items'),
              isEmpty,
            );
            expect(
              database.connection.select('PRAGMA foreign_key_check'),
              isEmpty,
            );
            if (open == 0) {
              database.close();
              database = AppDatabase.forPath(path);
            }
          }
        } finally {
          database.close();
        }
      }
    });
  }

  for (final fail in [false, true]) {
    test(
      fail
          ? '单时间线迁移中断时完整回滚 Agent 清空和 schema'
          : 'v21 升级只清空 Agent 测试数据，普通聊天和提示词保留且新作品重开不丢失',
      () {
        final (path, old) = openFixtureDatabaseAtVersion(21);
        // 固定旧版 wire 记录；新 codec 不再生成带会话的格式。
        old.execute('''
        INSERT INTO agent_workspaces VALUES ('work', '2026-09-18', '{"version":2,"title":"测试作品","activeSessionId":"initial"}');
        INSERT INTO agent_sessions VALUES ('work', 'initial', '会话 1', '2026-09-18', '{"version":2,"id":"work","title":"测试作品","sessionId":"initial","sessionTitle":"会话 1","modelId":null,"instructions":"","references":[],"history":""}', '草稿');
        INSERT INTO agent_documents VALUES ('work', '正文', '测试正文', 'doc', 'document', NULL);
        INSERT INTO agent_configurations VALUES ('work', '方案', '{"name":"方案","modelId":null,"preset":"","presetRoles":[],"roles":{}}');
        INSERT INTO agent_story_states VALUES ('work', '{"version":1,"revision":0,"rows":[]}');
        INSERT INTO agent_document_undo VALUES ('work', 'run', '正文', NULL, NULL);
        INSERT INTO agent_history_items VALUES ('work', 'item', '{"type":"text","role":"user","text":"旧任务"}');
        INSERT INTO agent_history_entries VALUES ('work', 'head', '', 'item');
        INSERT INTO conversations (id,title,created_at,updated_at,reasoning_effort) VALUES ('chat','普通聊天','2026','2026','medium');
        INSERT INTO messages (id,conversation_id,node_index,role,content,created_at) VALUES ('msg','chat',0,'user','必须保留的聊天正文','2026');
        INSERT INTO template_prompts (id,title,content,updated_at) VALUES ('template','提示词','必须保留的模板','2026');
      ''');
        if (fail) {
          old.execute(
            "CREATE TRIGGER stop_reset BEFORE DELETE ON agent_documents BEGIN SELECT RAISE(ABORT, '模拟迁移失败'); END;",
          );
        }
        old.close();
        if (fail) {
          expect(() => AppDatabase.forPath(path), throwsA(anything));
          final raw = sqlite.sqlite3.open(path);
          addTearDown(raw.close);
          expect(raw.select('PRAGMA user_version').single['user_version'], 21);
          expect(raw.select('SELECT * FROM agent_sessions'), hasLength(1));
          expect(
            raw.select('SELECT content FROM agent_documents').single['content'],
            '测试正文',
          );
          expect(raw.select('SELECT * FROM agent_history_items'), hasLength(1));
          return;
        }
        var db = AppDatabase.forPath(path);
        try {
          expect(
            db.connection.select('PRAGMA user_version').single['user_version'],
            AppDatabase.currentSchemaVersion,
          );
          expect(
            db.connection.select(
              "SELECT name FROM sqlite_master WHERE name='agent_sessions'",
            ),
            isEmpty,
          );
          expect(
            db.connection
                .select('PRAGMA table_info(agent_runs)')
                .map((r) => r['name']),
            isNot(contains('session_id')),
          );
          for (final table in db.connection.select(
            "SELECT name FROM sqlite_master WHERE type='table' AND name LIKE 'agent_%'",
          )) {
            expect(
              db.connection.select('SELECT * FROM ${table['name']}'),
              isEmpty,
              reason: table['name'] as String,
            );
          }
          expect(
            db.connection
                .select('SELECT content FROM messages')
                .single['content'],
            '必须保留的聊天正文',
          );
          expect(
            db.connection
                .select('SELECT content FROM template_prompts')
                .single['content'],
            '必须保留的模板',
          );
          expect(db.connection.select('PRAGMA foreign_key_check'), isEmpty);
          final workspace = AgentWorkspace(
            id: 'new',
            title: '正式作品',
            draft: '新草稿',
          );
          SqliteAgentStore(db).saveWorkspace(workspace);
          db.close();
          db = AppDatabase.forPath(path);
          expect(SqliteAgentStore(db).loadWorkspace('new'), workspace);
        } finally {
          db.close();
        }
      },
    );
  }
}
