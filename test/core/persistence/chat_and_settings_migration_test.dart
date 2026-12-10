import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_llm/core/persistence/app_database.dart';
import 'package:oh_my_llm/features/chat/data/persistence/sqlite_chat_conversation_repository.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_conversation.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_message.dart';
import 'package:oh_my_llm/features/settings/data/prompts/sqlite_preset_prompt_repository.dart';
import 'package:oh_my_llm/features/settings/data/worldbooks/sqlite_world_book_repository.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/preset_prompt.dart';

import '../../helpers/chat/test_chat_images.dart';
import '../../helpers/fixtures.dart';
import 'fixture_database.dart';

void main() {
  test('合法 v22 数据库迁移保留旧消息并仅持久化图片引用', () async {
    final (path, legacy) = openFixtureDatabaseAtVersion(22);
    legacy.execute(
      "INSERT INTO conversations (id, created_at, updated_at, reasoning_effort) VALUES ('legacy', '2026-01-01', '2026-01-01', 'medium');",
    );
    legacy.execute(
      "INSERT INTO messages (id, conversation_id, node_index, role, content, reasoning_content, created_at) VALUES ('old', 'legacy', 0, 'user', '旧正文', '独立推理', '2026-01-01');",
    );
    legacy.close();
    final migrated = AppDatabase.forPath(path);
    final repository = SqliteChatConversationRepository(migrated);
    final old = repository.loadConversation('legacy')!.messageNodes.single;
    expect(old.content, '旧正文');
    expect(old.reasoningContent, '独立推理');
    expect(old.images, isEmpty);
    expect(
      migrated.connection.select('PRAGMA user_version').single['user_version'],
      AppDatabase.currentSchemaVersion,
    );
    final now = DateTime(2026, 9, 20);
    final conversation = ChatConversation(
      id: 'image-chat',
      createdAt: now,
      updatedAt: now,
      messageNodes: [
        ChatMessage(
          id: 'image-message',
          role: ChatMessageRole.user,
          content: '',
          createdAt: now,
          images: [testChatImage],
        ),
      ],
    );
    await repository.saveConversation(conversation);
    final json =
        migrated.connection
                .select(
                  "SELECT images_json FROM messages WHERE id = 'image-message'",
                )
                .single['images_json']
            as String;
    expect(json, contains(testChatImage.id));
    expect(json, isNot(contains('base64')));
    migrated.close();
    final reopened = AppDatabase.forPath(path);
    addTearDown(reopened.close);
    final loaded = SqliteChatConversationRepository(reopened);
    expect(loaded.loadConversation('image-chat')!.messageNodes.single.images, [
      testChatImage,
    ]);
    expect(
      loaded
          .loadAll()
          .singleWhere((c) => c.id == 'image-chat')
          .messageNodes
          .single
          .images,
      [testChatImage],
    );
  });

  test('合法 v23 预设迁移后保留消息且默认关闭单 System 模式', () async {
    final (path, legacy) = openFixtureDatabaseAtVersion(23);
    legacy.execute(
      "INSERT INTO preset_prompts (id, name, messages_json, updated_at) "
      "VALUES ('old', '旧预设', '[{\"id\":\"m1\",\"role\":\"system\",\"content\":\"旧规则\"}]', '2026-01-01');",
    );
    legacy.close();

    final migrated = AppDatabase.forPath(path);
    final preset = presetPromptRepository.loadAll(migrated).single;
    expect(preset.name, '旧预设');
    expect(preset.messages.single.content, '旧规则');
    expect(preset.singleSystemPrompt, isFalse);
    expect(
      migrated.connection.select('PRAGMA user_version').single['user_version'],
      AppDatabase.currentSchemaVersion,
    );
    presetPromptRepository.saveAll(migrated, [
      preset.copyWith(singleSystemPrompt: true),
    ]);
    migrated.close();

    final reopened = AppDatabase.forPath(path);
    addTearDown(reopened.close);
    expect(
      presetPromptRepository.loadAll(reopened).single.singleSystemPrompt,
      isTrue,
    );
  });

  for (final sourceVersion in [23, 24]) {
    test('合法 v$sourceVersion 预设升级保留单 System 模式，新语法与条目元数据可重开', () async {
      final (path, legacy) = openFixtureDatabaseAtVersion(sourceVersion);
      legacy.execute(
        "INSERT INTO preset_prompts (id, name, messages_json, updated_at) VALUES ('old', '旧预设', '[]', '2026-01-01');",
      );
      if (sourceVersion == 24) {
        legacy.execute(
          "UPDATE preset_prompts SET single_system_prompt = 1 WHERE id = 'old';",
        );
      }
      legacy.close();
      final migrated = AppDatabase.forPath(path);
      var migratedOpen = true;
      addTearDown(() {
        if (migratedOpen) migrated.close();
      });
      final old = presetPromptRepository.loadAll(migrated).single;
      expect(old.syntax, PresetPromptSyntax.plain);
      expect(old.singleSystemPrompt, sourceVersion == 24);
      final incoming = old.copyWith(
        syntax: PresetPromptSyntax.sillyTavernSubsetV1,
        singleSystemPrompt: true,
        messages: [
          const PromptMessage(
            id: 'entry',
            role: PromptMessageRole.system,
            title: '',
            content: '\n{{user}}\n',
            enabled: false,
            sourceIdentifier: 'original',
            importInsertionOrder: 3,
          ),
        ],
      );
      presetPromptRepository.saveAll(migrated, [
        old,
        incoming.copyWith(id: 'new'),
      ]);
      migrated.close();
      migratedOpen = false;
      final reopened = AppDatabase.forPath(path);
      addTearDown(reopened.close);
      final loaded = presetPromptRepository.loadAll(reopened);
      expect(
        loaded.singleWhere((p) => p.id == 'new'),
        incoming.copyWith(id: 'new'),
      );
      expect(loaded.singleWhere((p) => p.id == 'old'), old);
      expect(
        reopened.connection
            .select('PRAGMA user_version')
            .single['user_version'],
        AppDatabase.currentSchemaVersion,
      );
      expect(
        () =>
            PresetPrompt.fromJson({...incoming.toJson(), 'syntax': 'unknown'}),
        throwsFormatException,
      );
      expect(
        PresetPrompt.fromJson(incoming.toJson()).messages.single.title,
        '',
      );
    });
  }

  test('合法 v25 升级保留预设和会话，世界书、选择与 CoT 标签可重开', () async {
    final (path, legacy) = openFixtureDatabaseAtVersion(25);
    legacy.execute(
      "INSERT INTO preset_prompts (id, name, messages_json, updated_at, syntax, single_system_prompt) VALUES ('old', '旧预设', '[]', '2026-01-01', 'sillyTavernSubsetV1', 1);",
    );
    legacy.execute(
      "INSERT INTO conversations (id, title, created_at, updated_at, reasoning_effort) VALUES ('old-chat', '旧对话', '2026-01-01', '2026-01-01', 'medium');",
    );
    legacy.close();

    final migrated = AppDatabase.forPath(path);
    final repository = SqliteChatConversationRepository(migrated);
    final old = repository.loadConversation('old-chat')!;
    expect(old.title, '旧对话');
    expect(old.selectedWorldBookIds, isEmpty);
    final preset = presetPromptRepository.loadAll(migrated).single;
    expect(preset.singleSystemPrompt, isTrue);
    expect(preset.syntax.name, 'sillyTavernSubsetV1');
    expect(preset.customReasoningTag, '');
    final book = TestFixtures.worldBook();
    worldBookRepository.saveAll(migrated, [book]);
    presetPromptRepository.saveAll(migrated, [
      preset.copyWith(customReasoningTag: 'thinking_diy'),
    ]);
    await repository.saveConversation(
      old.copyWith(selectedWorldBookIds: [book.id, 'second-book']),
    );
    // 全量保存世界书不能清空会话的选择。
    worldBookRepository.saveAll(migrated, [book.copyWith(name: '改名')]);
    migrated.close();
    final reopened = AppDatabase.forPath(path);
    addTearDown(reopened.close);
    expect(
      worldBookRepository.loadAll(reopened).single,
      book.copyWith(name: '改名'),
    );
    expect(
      SqliteChatConversationRepository(reopened)
          .loadAll()
          .single
          .selectedWorldBookIds,
      [book.id, 'second-book'],
    );
    expect(
      presetPromptRepository.loadAll(reopened).single.customReasoningTag,
      'thinking_diy',
    );
    expect(
      reopened.connection.select('PRAGMA user_version').single['user_version'],
      AppDatabase.currentSchemaVersion,
    );
  });

  test('合法 v26 升级保留预设内容与选项，随机头部默认关闭并可保存重开', () async {
    final (path, legacy) = openFixtureDatabaseAtVersion(26);
    legacy.execute('''
      INSERT INTO preset_prompts (id, name, messages_json, single_system_prompt, syntax, custom_reasoning_tag, updated_at)
      VALUES ('old', '旧预设', '[{"id":"rule","role":"system","content":"保留正文"}]', 1, 'sillyTavernSubsetV1', 'thinking_diy', '2026-01-01');
    ''');
    legacy.close();
    final migrated = AppDatabase.forPath(path);
    try {
      final preset = presetPromptRepository.loadAll(migrated).single;
      expect(preset.messages.single.content, '保留正文');
      expect(preset.singleSystemPrompt, isTrue);
      expect(preset.syntax.name, 'sillyTavernSubsetV1');
      expect(preset.customReasoningTag, 'thinking_diy');
      expect(preset.randomHeader, isFalse);
      presetPromptRepository.saveAll(migrated, [
        preset.copyWith(randomHeader: true),
      ]);
    } finally {
      migrated.close();
    }
    final reopened = AppDatabase.forPath(path);
    addTearDown(reopened.close);
    expect(
      presetPromptRepository.loadAll(reopened).single.randomHeader,
      isTrue,
    );
    expect(
      reopened.connection.select('PRAGMA user_version').single['user_version'],
      AppDatabase.currentSchemaVersion,
    );
  });

  test('v27 单本选择迁移为有序列表，未选择的会话保持空列表', () {
    final (path, legacy) = openFixtureDatabaseAtVersion(27);
    legacy.execute('''
      INSERT INTO conversations (id, created_at, updated_at, reasoning_effort, selected_world_book_id)
      VALUES ('selected', '2026-01-01', '2026-01-01', 'medium', 'world-1'),
             ('empty', '2026-01-01', '2026-01-01', 'medium', NULL);
    ''');
    legacy.close();
    final database = AppDatabase.forPath(path);
    addTearDown(database.close);
    expect(
      database.connection.select('PRAGMA user_version').single['user_version'],
      AppDatabase.currentSchemaVersion,
    );
    final repository = SqliteChatConversationRepository(database);
    expect(repository.loadConversation('selected')!.selectedWorldBookIds, [
      'world-1',
    ]);
    expect(repository.loadConversation('empty')!.selectedWorldBookIds, isEmpty);
  });

  test('v28 升级到 v29 保留旧会话，trailing_directive_enabled 默认关闭且可更新重开', () {
    final (path, legacy) = openFixtureDatabaseAtVersion(28);
    legacy.execute('''
        INSERT INTO conversations (id, title, created_at, updated_at, reasoning_effort)
        VALUES ('c-v28', '旧对话', '2026-01-01', '2026-01-01', 'medium');
      ''');
    legacy.close();

    final migrated = AppDatabase.forPath(path);
    expect(
      migrated.connection.select('PRAGMA user_version;').single['user_version'],
      AppDatabase.currentSchemaVersion,
    );
    final beforeUpdate = migrated.connection
        .select(
          "SELECT title, trailing_directive_enabled FROM conversations WHERE id = 'c-v28';",
        )
        .single;
    expect(beforeUpdate['title'], '旧对话');
    expect(beforeUpdate['trailing_directive_enabled'], 0);
    migrated.connection.execute(
      "UPDATE conversations SET trailing_directive_enabled = 1 WHERE id = 'c-v28';",
    );
    migrated.close();

    final reopened = AppDatabase.forPath(path);
    addTearDown(reopened.close);
    expect(
      reopened.connection
          .select(
            "SELECT trailing_directive_enabled FROM conversations WHERE id = 'c-v28';",
          )
          .single['trailing_directive_enabled'],
      1,
    );
  });
}
