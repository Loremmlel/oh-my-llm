import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/widgets/app_dropdown_field.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:oh_my_llm/core/persistence/app_database.dart';
import 'package:oh_my_llm/features/chat/application/generation/chat_generation_lifecycle.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_controller.dart';
import 'package:oh_my_llm/features/chat/presentation/chat_screen.dart';
import 'package:oh_my_llm/features/chat/application/composer/composer_draft_controller.dart';
import 'package:oh_my_llm/features/settings/application/prompts/preset_prompts_controller.dart';
import 'package:oh_my_llm/features/settings/application/worldbooks/world_books_controller.dart';

import '../../../helpers/fixtures.dart';
import 'chat_screen/chat_screen_test_helpers.dart';

Future<void> _openDrawer(WidgetTester tester) async {
  await tester.tap(find.byTooltip('打开侧边内容'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('宽屏常驻历史选择会话后仍可见且保留草稿', (tester) async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    final preferences = await TestFixtures.seedPreferences(
      database: db,
      conversations: [
        TestFixtures.conversation('a', '晨间计划', DateTime(2026, 9, 18)),
        TestFixtures.conversation('b', '夜间笔记', DateTime(2026, 9, 17)),
      ],
    );
    await pumpChatScreen(
      tester,
      fakeClient: FakeChatGenerationClient(),
      database: db,
      preferences: preferences,
    );
    expect(find.byTooltip('打开侧边内容'), findsNothing);
    expect(find.byTooltip('关闭侧栏'), findsNothing);
    await tester.enterText(chatMessageComposerFinder, '保留宽屏草稿');
    await tester.tap(find.widgetWithText(ListTile, '夜间笔记'));
    await tester.pump();
    expect(find.text('夜间笔记 的首条用户消息'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, '晨间计划'));
    await tester.pump();
    expect(find.text('保留宽屏草稿'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('恢复CRLF草稿使用LF光标位置且选择文本不改写原草稿', (tester) async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    final preferences = await TestFixtures.seedPreferences(
      database: db,
      conversations: [
        TestFixtures.conversation('a', '第一会话', DateTime(2026, 9, 18)),
        TestFixtures.conversation('b', '第二会话', DateTime(2026, 9, 17)),
      ],
    );
    await pumpChatScreen(
      tester,
      fakeClient: FakeChatGenerationClient(),
      database: db,
      preferences: preferences,
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatScreen)),
    );
    final drafts = container.read(composerDraftProvider.notifier);
    drafts.setBody('b', '甲\r\n乙');
    container.read(chatSessionsProvider.notifier).selectConversation('b');
    await tester.pump();
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(chatMessageComposerFinder);
    expect(field.controller!.text, '甲\n乙');
    expect(field.controller!.selection.extentOffset, 3);
    field.controller!.selection = const TextSelection(
      baseOffset: 0,
      extentOffset: 3,
    );
    await tester.pump();
    expect(drafts.draftFor('b').body, '甲\r\n乙');
    await tester.enterText(chatMessageComposerFinder, '甲\n乙\r\n丙');
    await tester.pump();
    expect(drafts.draftFor('b').body, '甲\n乙\n丙');
    container.read(chatSessionsProvider.notifier).selectConversation('a');
    await tester.pump();
    container.read(chatSessionsProvider.notifier).selectConversation('b');
    await tester.pump();
    expect(field.controller!.text, '甲\n乙\n丙');
    expect(tester.takeException(), isNull);
  });

  testWidgets('选择与新建会话后关闭抽屉并恢复各会话草稿', (tester) async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    final preferences = await TestFixtures.seedPreferences(
      database: db,
      conversations: [
        TestFixtures.conversation('a', '晨间计划', DateTime(2026, 9, 18)),
        TestFixtures.conversation('b', '夜间笔记', DateTime(2026, 9, 17)),
      ],
    );
    await pumpChatScreen(
      tester,
      fakeClient: FakeChatGenerationClient(),
      database: db,
      preferences: preferences,
    );
    tester.view.physicalSize = const Size(390, 844);
    await tester.pump();
    await tester.enterText(chatMessageComposerFinder, '未发送草稿');
    await _openDrawer(tester);
    await tester.tap(find.widgetWithText(ListTile, '夜间笔记'));
    await tester.pumpAndSettle();
    expect(find.text('夜间笔记 的首条用户消息'), findsOneWidget);
    expect(find.byTooltip('关闭侧栏'), findsNothing);
    await _openDrawer(tester);
    await tester.tap(find.widgetWithText(ListTile, '晨间计划'));
    await tester.pumpAndSettle();
    expect(find.text('未发送草稿'), findsOneWidget);
    await _openDrawer(tester);
    await tester.tap(find.widgetWithText(TextButton, '新建对话'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('关闭侧栏'), findsNothing);
    expect(find.text('未命名对话'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('预设调整保持抽屉打开且重开后恢复分段和滚动内容', (tester) async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    final preferences = await TestFixtures.seedPreferences(
      database: db,
      prompts: [
        TestFixtures.presetPrompt(
          id: 'writing',
          name: '写作规则',
          messages: [
            for (var i = 0; i < 30; i++)
              TestFixtures.promptMessage(id: 'rule-$i', title: '写作规则条目 $i'),
          ],
        ),
      ],
    );
    await pumpChatScreen(
      tester,
      fakeClient: FakeChatGenerationClient(),
      database: db,
      preferences: preferences,
      size: const Size(390, 844),
    );
    await _openDrawer(tester);
    await tester.tap(find.text('预设'));
    await tester.pump();
    await tester.tap(find.byType(AppDropdownField<String>).hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('写作规则').last);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatScreen)),
    );
    expect(
      container.read(activeChatConversationProvider).selectedPresetPromptId,
      'writing',
    );
    final book = TestFixtures.worldBook(name: '群岛世界书');
    final secondBook = TestFixtures.worldBook(id: 'characters', name: '人物设定');
    await container.read(worldBooksProvider.notifier).upsert(book);
    await container.read(worldBooksProvider.notifier).upsert(secondBook);
    await tester.pump();
    await tester.tap(find.byTooltip('世界书与预设说明'));
    await tester.pumpAndSettle();
    expect(find.textContaining('当前选择仅用于本对话'), findsOneWidget);
    expect(find.textContaining('连续的前置 System 合为一条'), findsOneWidget);
    expect(find.textContaining('10–50 个可打印 ASCII 字符'), findsOneWidget);
    expect(
      container.read(activeChatConversationProvider).selectedWorldBookIds,
      isEmpty,
    );
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('不使用世界书'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('群岛世界书').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('人物设定'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('上移世界书').last);
    await tester.pump();
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(
      container.read(activeChatConversationProvider).selectedWorldBookIds,
      [secondBook.id, book.id],
    );
    await tester.tap(find.byType(Checkbox).at(2));
    await tester.pump();
    expect(
      container.read(presetPromptsProvider).single.messages.first.enabled,
      isFalse,
    );
    await tester.tap(find.text('单条 System'));
    await tester.pump();
    expect(
      container.read(presetPromptsProvider).single.singleSystemPrompt,
      isTrue,
    );
    await tester.tap(find.text('头部随机字符'));
    await tester.pump();
    expect(container.read(presetPromptsProvider).single.randomHeader, isTrue);
    expect(find.byTooltip('关闭侧栏'), findsOneWidget);
    final target = find.text('写作规则条目 20');
    await tester.scrollUntilVisible(
      target,
      300,
      scrollable: find
          .descendant(
            of: find.byType(Drawer),
            matching: find.byType(Scrollable),
          )
          .last,
    );
    await tester.tap(find.text('历史会话'));
    await tester.pump();
    await tester.tap(find.text('预设'));
    await tester.pump();
    expect(target.hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('关闭侧栏'));
    await tester.pumpAndSettle();
    await _openDrawer(tester);
    expect(target.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('生成中浏览历史不会切换会话或关闭抽屉', (tester) async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    final preferences = await TestFixtures.seedPreferences(
      database: db,
      models: [TestFixtures.gpt41()],
      conversations: [
        TestFixtures.conversation('saved', '已存会话', DateTime(2026, 9, 17)),
      ],
    );
    final fake = FakeChatGenerationClient();
    final stream = fake.enqueueControlledStream();
    await pumpChatScreen(
      tester,
      fakeClient: fake,
      database: db,
      preferences: preferences,
      size: const Size(900, 900),
    );
    await tester.tap(find.byTooltip('新建对话'));
    await tester.pump();
    await sendMessage(tester, '继续写作');
    await stream.listened;
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatScreen)),
    );
    final activeId = container.read(activeConversationIdProvider);
    await tester.tap(find.byTooltip('打开侧边内容'));
    final savedConversation = find.widgetWithText(ListTile, '已存会话');
    // 流式进度持续动画，以历史条目实际可点击作为等待完成条件。
    const animationStep = Duration(milliseconds: 100);
    for (
      var frame = 0;
      frame < 20 && savedConversation.hitTestable().evaluate().isEmpty;
      frame++
    ) {
      await tester.pump(animationStep);
    }
    expect(savedConversation.hitTestable(), findsOneWidget);
    await tester.tap(savedConversation);
    await tester.pump();
    expect(container.read(activeConversationIdProvider), activeId);
    expect(find.byTooltip('关闭侧栏'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '新建对话'));
    await tester.pump();
    expect(container.read(activeConversationIdProvider), activeId);
    stream.add(TestFixtures.contentChunk('已完成'));
    await stream.close();
    await waitForChatGeneration(
      tester,
      container,
      (s) => s.generation?.phase == ChatGenerationPhase.succeeded,
      description: '等待受控回复结束',
    );
    expect(tester.takeException(), isNull);
  });
}
