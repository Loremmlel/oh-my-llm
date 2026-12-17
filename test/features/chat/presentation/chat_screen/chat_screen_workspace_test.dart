import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_llm/core/persistence/app_database.dart';
import 'package:oh_my_llm/core/widgets/app_text_field.dart';
import 'package:oh_my_llm/features/chat/application/composer/composer_draft_controller.dart';
import 'package:oh_my_llm/features/chat/application/generation/chat_generation_lifecycle.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_generation_client.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_controller.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_message.dart';
import 'package:oh_my_llm/features/chat/presentation/chat_screen.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/messages/bubble/chat_message_bubble.dart';
import 'package:oh_my_llm/features/settings/application/prompts/template_prompts_controller.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/template_prompt.dart';

import '../../../../helpers/fixtures.dart';
import '../../../../helpers/test_harness.dart';
import 'chat_screen_test_helpers.dart';

/// 与 helpers 的 sendMessage 共用正文组件定位。
final _composerFinder = chatMessageComposerFinder;

void _expectFieldText(Finder field, String text) {
  expect(find.descendant(of: field, matching: find.text(text)), findsWidgets);
}

/// 模板变量区域的变量输入框：按变量名 label 定位并限定在变量区域内，
/// 避免与页面其他同名文本（如会话标题）混淆。
Finder _variableField(String name) => find.widgetWithText(AppTextField, name);

/// 点击指定消息气泡（按完整可见用户消息正文定位）的「编辑消息」按钮。
///
/// 消息列表经 ScrollablePositionedList 渲染，其元素树遍历顺序与显示顺序相反，
/// 不能依赖 `find.byTooltip('编辑消息').last` 命中最新消息；用完整可见正文
/// 定位气泡（会话内唯一）后取其后代编辑按钮，与列表顺序解耦。
Future<void> _tapEditMessage(WidgetTester tester, String messageContent) async {
  await tester.tap(
    find.descendant(
      of: find.widgetWithText(ChatMessageBubble, messageContent),
      matching: find.byTooltip('编辑消息'),
    ),
  );
  // 进入编辑模式伴随 composer 布局过渡，按组件动画等待。
  await tester.pumpAndSettle();
}

/// 通过模板下拉选择指定名称的模板（沿用既有 cases 的 dropdown finder 手法）。
Future<void> _selectTemplate(WidgetTester tester, String title) async {
  await tester.tap(chatTemplateSelectorFinder);
  // 下拉菜单开合属 overlay 过渡。
  await tester.pumpAndSettle();
  await tester.tap(find.text(title).last);
  await tester.pumpAndSettle();
}

/// 注册「变量模板」（tp-var，变量 title 默认值「默认标题」）并等待渲染。
Future<void> _seedVariableTemplate(
  WidgetTester tester,
  ProviderContainer container,
) async {
  await container
      .read(templatePromptsProvider.notifier)
      .upsert(
        TemplatePrompt(
          id: 'tp-var',
          title: '变量模板',
          content: '请按{{title}}输出。',
          variables: const [
            TemplatePromptVariable(name: 'title', defaultValue: '默认标题'),
          ],
          updatedAt: DateTime(2026, 5, 5, 0, 1),
        ),
      );
  // upsert 是同步持久化，单帧渲染即可。
  await tester.pump();
}

void main() {
  testWidgets('A→B 首次切换 B 不显示 A 的正文，切回 A 恢复 A 的正文', (tester) async {
    final fakeClient = FakeChatGenerationClient()..enqueueChunks(['已收到']);
    await pumpChatScreen(tester, fakeClient: fakeClient);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatScreen)),
    );
    final convAId = container.read(chatSessionsProvider).activeConversation.id;

    // 先让 A 有一条消息，否则「新建对话」因当前会话无消息而空操作。
    await sendMessage(tester, '第一条问题');
    await waitForChatGeneration(
      tester,
      container,
      (s) => s.generation?.phase == ChatGenerationPhase.succeeded,
      description: 'A 首条消息生成完成',
    );

    const draftA = 'A 的正文';
    await tester.enterText(_composerFinder, draftA);
    await tester.pump();

    // 新建会话 B：B 的输入框不应继承 A 的正文草稿。会话切换是同步状态变更。
    await tester.tap(find.byTooltip('新建对话').first);
    await tester.pump();
    expect(
      find.descendant(of: _composerFinder, matching: find.text(draftA)),
      findsNothing,
    );

    // 切回 A：A 的正文草稿应恢复。
    container.read(chatSessionsProvider.notifier).selectConversation(convAId);
    await tester.pump();
    _expectFieldText(_composerFinder, draftA);
    expect(enteringMessageOffsets(tester), isEmpty);
  });

  testWidgets('编辑取消恢复编辑前草稿，不污染会话级 draft', (tester) async {
    final fakeClient = FakeChatGenerationClient()..enqueueChunks(['已收到']);
    await pumpChatScreen(tester, fakeClient: fakeClient);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatScreen)),
    );
    final convId = container.read(chatSessionsProvider).activeConversation.id;

    // 先发一条消息，让用户消息气泡提供「编辑消息」入口。
    await sendMessage(tester, '第一条问题');
    await waitForChatGeneration(
      tester,
      container,
      (s) => s.generation?.phase == ChatGenerationPhase.succeeded,
      description: '取消编辑用例生成完成',
    );

    // 发送 accepted 会清空 body，随后输入普通草稿进入会话级 draft。
    await tester.enterText(_composerFinder, '普通草稿');
    await tester.pump();

    // 进入编辑模式：composer 显示消息正文。
    await tester.tap(find.byTooltip('编辑消息').last);
    await tester.pumpAndSettle();

    // 编辑中修改正文（只写页面草稿，不写会话级 draft）。
    await tester.enterText(_composerFinder, '编辑中的修改');
    await tester.pump();

    // 取消编辑：恢复编辑前草稿，会话级 draft 保持原值。
    await tester.tap(find.byTooltip('取消编辑'));
    await tester.pumpAndSettle();

    _expectFieldText(_composerFinder, '普通草稿');
    expect(
      container.read(composerDraftProvider.notifier).draftFor(convId).body,
      '普通草稿',
    );
  });

  testWidgets('编辑后卸载重挂丢弃编辑模式，草稿恢复为会话级值', (tester) async {
    final fakeClient = FakeChatGenerationClient()..enqueueChunks(['已收到']);
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    final showChat = ValueNotifier(true);
    addTearDown(showChat.dispose);
    // 只替换页面，保留路由上方的 ProviderScope 和会话草稿。
    await pumpTestApp(
      tester,
      database: db,
      preferences: await seedDefaultTestData(db),
      viewportSize: const Size(1440, 1600),
      extraOverrides: [
        chatGenerationClientProvider.overrideWithValue(fakeClient.call),
      ],
      child: ValueListenableBuilder(
        valueListenable: showChat,
        builder: (_, show, _) => show ? const ChatScreen() : const SizedBox(),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatScreen)),
    );

    await sendMessage(tester, 'A 的问题');
    await waitForChatGeneration(
      tester,
      container,
      (s) => s.generation?.phase == ChatGenerationPhase.succeeded,
      description: '重挂用例 A 问题生成完成',
    );

    await tester.enterText(_composerFinder, 'A 草稿');
    await tester.pump();

    await tester.tap(find.byTooltip('编辑消息').last);
    await tester.pumpAndSettle();
    await tester.enterText(_composerFinder, '编辑修改');
    await tester.pump();

    // 卸载并重挂 ChatScreen：编辑事务随页面销毁丢弃，草稿恢复为会话级值。
    showChat.value = false;
    await tester.pump();
    showChat.value = true;
    await tester.pump();

    expect(find.byTooltip('取消编辑'), findsNothing);
    _expectFieldText(_composerFinder, 'A 草稿');
  });

  testWidgets('编辑带模板消息：变量输入框携带已保存值，修改后提交新分支', (tester) async {
    final fakeClient = FakeChatGenerationClient()
      ..enqueueChunks(['模板回复'])
      ..enqueueChunks(['编辑后模板回复']);
    await pumpChatScreen(tester, fakeClient: fakeClient);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatScreen)),
    );
    final convId = container.read(chatSessionsProvider).activeConversation.id;
    await _seedVariableTemplate(tester, container);

    // 发送带模板消息（变量 '甲'）。
    await _selectTemplate(tester, '变量模板');
    await tester.pump();
    await tester.enterText(_composerFinder, '模板问题');
    await tester.pump();
    await tester.enterText(_variableField('title'), '甲');
    await tester.pump();
    await tester.tap(find.byTooltip('发送'));
    await waitForChatGeneration(
      tester,
      container,
      (s) => s.generation?.phase == ChatGenerationPhase.succeeded,
      description: '带模板消息首轮生成完成',
    );

    // 编辑该消息：变量框携带 '甲'，改为 '乙' 后提交。气泡按完整可见正文
    // 定位（模板拼接结果为「模板问题\n请按甲输出。」）。
    await _tapEditMessage(tester, '模板问题\n请按甲输出。');
    final titleField = _variableField('title');
    _expectFieldText(titleField, '甲');
    await tester.enterText(titleField, '乙');
    await tester.pump();
    await tester.tap(find.byTooltip('发送'));
    await waitForChatGeneration(
      tester,
      container,
      (s) => s.generation?.phase == ChatGenerationPhase.succeeded,
      description: '带模板消息编辑提交生成完成',
    );

    // 新分支携带 '乙' 与模板 id；会话级 draft 变量仍为 '甲'（编辑未污染）。
    final afterTemplatedEdit = container.read(activeChatConversationProvider);
    final templatedBranch = afterTemplatedEdit.messageNodes.firstWhere((m) {
      return m.role == ChatMessageRole.user &&
          m.templateVariableValues['title'] == '乙';
    });
    expect(templatedBranch.templatePromptId, 'tp-var');
    expect(templatedBranch.templateVariableValues['title'], '乙');
    expect(
      container
          .read(composerDraftProvider.notifier)
          .draftFor(convId)
          .templateVariableValuesByTemplateId['tp-var']?['title'],
      '甲',
    );
  });

  testWidgets('路由首次和变更时选择会话，相同规范化 ID 重建及无效 ID 不覆盖手动选择', (tester) async {
    final database = AppDatabase.inMemory();
    addTearDown(database.close);
    final preferences = await TestFixtures.seedPreferences(
      database: database,
      conversations: [
        TestFixtures.conversation('conv-a', '会话 A', DateTime(2026, 1, 2)),
        TestFixtures.conversation('conv-b', '会话 B', DateTime(2026, 1, 3)),
      ],
    );
    // 序号确保相同 ID 也真正重建 widget，单独重复赋值不会通知 ValueNotifier。
    final route = ValueNotifier<(String?, int)>(('conv-a', 0));
    addTearDown(route.dispose);
    await pumpTestApp(
      tester,
      child: ValueListenableBuilder<(String?, int)>(
        valueListenable: route,
        builder: (context, value, _) =>
            ChatScreen(initialConversationId: value.$1),
      ),
      preferences: preferences,
      database: database,
      extraOverrides: [
        chatGenerationClientProvider.overrideWithValue(
          FakeChatGenerationClient().call,
        ),
      ],
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatScreen)),
    );
    void expectActive(String id) {
      expect(container.read(chatSessionsProvider).activeConversationId, id);
      expect(container.read(chatSessionsProvider).errorMessage, isNull);
      expect(tester.takeException(), isNull);
    }

    expectActive('conv-a');

    route.value = ('conv-b', 1);
    await tester.pump();
    expectActive('conv-b');

    container.read(chatSessionsProvider.notifier).selectConversation('conv-a');
    await tester.pump();
    route.value = ('conv-b', 2);
    await tester.pump();
    expectActive('conv-a');
    route.value = (' conv-b ', 3);
    await tester.pump();
    expectActive('conv-a');

    route.value = ('conv-a', 4);
    await tester.pump();
    route.value = (' conv-b ', 5);
    await tester.pump();
    expectActive('conv-b');
    for (final id in <String?>[null, '', '   ', 'deleted-id']) {
      route.value = (id, route.value.$2 + 1);
      await tester.pump();
      expectActive('conv-b');
    }
  });
}
