import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/navigation/app_destination.dart';
import 'package:oh_my_llm/app/router/app_material_route.dart';
import 'package:oh_my_llm/app/router/app_router.dart';
import 'package:oh_my_llm/app/shell/app_shell_scaffold.dart';
import 'package:oh_my_llm/app/theme/app_theme.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/persistence/app_database.dart';
import 'package:oh_my_llm/core/widgets/app_entrance_transition.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_generation_client.dart';
import 'package:oh_my_llm/features/chat/application/ports/history_page_query.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_controller.dart';
import 'package:oh_my_llm/features/chat/data/persistence/sqlite_chat_conversation_repository.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_conversation.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_conversation_summary.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_message.dart';
import 'package:oh_my_llm/features/chat/presentation/chat_screen.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/messages/bubble/chat_message_bubble.dart';
import 'package:oh_my_llm/features/favorites/data/sqlite_favorites_repository.dart';
import 'package:oh_my_llm/features/history/presentation/history_screen.dart';
import 'package:oh_my_llm/features/media/presentation/pages/video_player_platform_bindings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/favorites/favorites_screen_test_helpers.dart';
import '../../features/history/history_screen/history_screen_test_helpers.dart';
import '../../features/media/helpers/fake_video_player_platform_bindings.dart';
import '../../helpers/chat/controllable_history_page_query.dart';
import '../../helpers/chat/fake_chat_generation_client.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_harness.dart';

Future<SharedPreferences> _testPrefs(AppDatabase db) async {
  return createEmptyPreferences(db);
}

/// 测试用的 Mobile bindings factory：显式注入 Fake，禁止依赖宿主 Windows 平台。
VideoPlayerPlatformBindings _mobileTestBindings() =>
    MobileVideoPlayerBindings(systemUi: FakeMobileVideoSystemUiController());

void main() {
  test('浅色与深色均只对未减少动效的 Android 启用涟漪', () {
    for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
      final android = theme(platform: TargetPlatform.android);
      expect(android.splashFactory, InkRipple.splashFactory);
      expect(android.splashColor.a, closeTo(0.06, 0.001));
      expect(android.highlightColor.a, lessThan(android.splashColor.a));
      expect(
        theme(
          platform: TargetPlatform.android,
          reduceMotion: true,
        ).splashFactory,
        NoSplash.splashFactory,
      );
      expect(
        theme(platform: TargetPlatform.windows).splashFactory,
        NoSplash.splashFactory,
      );
    }
  });

  for (final root in [true, false]) {
    testWidgets('Windows ${root ? '根导航' : '分支导航'}返回时揭示下层，保留输入并隔离退出页', (
      tester,
    ) async {
      final rootKey = GlobalKey<NavigatorState>();
      const home = ValueKey('home');
      const detail = ValueKey('detail');
      final router = GoRouter(
        navigatorKey: rootKey,
        routes: [
          StatefulShellRoute.indexedStack(
            builder: (_, _, shell) => shell,
            branches: [
              StatefulShellBranch(
                routes: [
                  appShellDestinationRoute(
                    path: '/',
                    name: 'home',
                    builder: (_, _) =>
                        const Scaffold(key: home, body: TextField()),
                    routes: [
                      appMaterialRoute(
                        parentNavigatorKey: root ? rootKey : null,
                        path: 'detail',
                        name: root
                            ? AppRouteName.mediaVideo
                            : AppRouteName.agentRun,
                        builder: (_, _) => Scaffold(
                          key: detail,
                          body: TextButton(
                            onPressed: () {},
                            child: const Text('详情操作'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      final theme = AppTheme.lightTheme(platform: TargetPlatform.windows);
      await tester.pumpWidget(
        MaterialApp.router(theme: theme, routerConfig: router),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '草稿');
      final before = tester.state(find.byKey(home));
      unawaited(router.push<void>('/detail'));
      await tester.pump();
      await tester.pump(AppAnimations.overlayEnter ~/ 3);
      final page = find.byKey(detail);
      expect(tester.getTopLeft(page).dy, inExclusiveRange(0, 16));
      final reveal = tester.widget<AppSurfaceScrimTransition>(
        find
            .ancestor(
              of: page,
              matching: find.byType(AppSurfaceScrimTransition),
            )
            .first,
      );
      expect(
        reveal.surfaceColor,
        root ? Colors.black : theme.scaffoldBackgroundColor,
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(page).dy, 0);
      router.pop();
      await tester.pump();
      await tester.pump(AppAnimations.quickTransition ~/ 3);
      expect(find.text('详情操作').hitTestable(), findsNothing);
      expect(tester.getTopLeft(find.byKey(home)).dy, inExclusiveRange(0, 6));
      await tester.pumpAndSettle();
      expect(tester.state(find.byKey(home)), same(before));
      expect(tester.getTopLeft(find.byKey(home)).dy, 0);
      expect(find.text('草稿'), findsOneWidget);
      // 进入尚未完成时返回，不应重建页面或遗留不可点击的遮罩。
      unawaited(router.push<void>('/detail'));
      await tester.pump();
      await tester.pump(AppAnimations.overlayEnter ~/ 4);
      router.pop();
      await tester.pumpAndSettle();
      expect(tester.state(find.byKey(home)), same(before));
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
    });
  }

  testWidgets('Windows 减少动效时子页立即就位，返回后底页立即可交互', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: AppTheme.lightTheme(
          platform: TargetPlatform.windows,
          reduceMotion: true,
        ),
        home: Scaffold(
          body: TextButton(onPressed: () => taps++, child: const Text('操作')),
        ),
      ),
    );
    unawaited(
      navigator.currentState!.push<void>(
        MaterialPageRoute(builder: (_) => const Scaffold(body: Text('下一页'))),
      ),
    );
    await tester.pump();
    expect(tester.getTopLeft(find.text('下一页')).dy, 0);
    navigator.currentState!.pop();
    await tester.pump();
    await tester.tap(find.text('操作'));
    expect(taps, 1);
  });

  testWidgets('编辑较早的助手回复只保存正文，保留原分支和后续消息', (tester) async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    final prefs = await _testPrefs(db);
    final repository = SqliteChatConversationRepository(db);
    final now = DateTime(2026, 11, 11);
    final question = ChatMessage(
      id: 'question',
      role: ChatMessageRole.user,
      content: '最初的问题',
      createdAt: now,
      parentId: rootConversationParentId,
    );
    final reply = ChatMessage(
      id: 'reply',
      role: ChatMessageRole.assistant,
      content: '原来的正文',
      reasoningContent: '原来的思考',
      createdAt: now,
      parentId: question.id,
      finishReason: 'stop',
    );
    final sibling = reply.copyWith(id: 'sibling', content: '另一个版本');
    final followUp = question.copyWith(
      id: 'follow-up',
      parentId: reply.id,
      content: '后续的问题',
    );
    final conversation = ChatConversation(
      id: 'edit-reply',
      createdAt: now,
      updatedAt: now,
      messageNodes: [question, sibling, reply, followUp],
      selectedChildByParentId: {
        rootConversationParentId: question.id,
        question.id: reply.id,
        reply.id: followUp.id,
      },
    );
    await repository.saveConversation(conversation);
    final client = FakeChatGenerationClient();
    final router = createAppRouter(
      videoPlayerBindingsFactory: _mobileTestBindings,
    );
    addTearDown(router.dispose);
    await pumpTestApp(
      tester,
      database: db,
      preferences: prefs,
      router: router,
      viewportSize: const Size(430, 900),
      extraOverrides: [
        chatGenerationClientProvider.overrideWithValue(client.call),
      ],
    );

    await tester.tap(find.byTooltip('编辑助手消息'));
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    expect(field, findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, reply.content);
    await tester.enterText(field, '改好的正文\n第二行');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text('编辑助手消息'), findsNothing);
    expect(find.textContaining('改好的正文', findRichText: true), findsWidgets);
    expect(
      find.widgetWithText(ChatMessageBubble, followUp.content),
      findsOneWidget,
    );
    expect(client.requestHistory, isEmpty);
    expect(
      repository.loadConversation(conversation.id),
      conversation.copyWith(
        messageNodes: [
          question,
          sibling,
          reply.copyWith(content: '改好的正文\n第二行'),
          followUp,
        ],
      ),
    );
  });

  testWidgets('路由重建后同一收藏详情 URL 仍可恢复内容', (tester) async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    seedFavorite(
      db,
      id: 'fav-rebuild',
      userMessageContent: '重建后的用户消息',
      assistantContent: '重建后的助手回复',
      assistantModelDisplayName: 'DeepSeek V4 Flash',
    );
    final prefs = await _testPrefs(db);

    await pumpTestApp(
      tester,
      preferences: prefs,
      database: db,
      router: createAppRouter(
        initialLocation: '/favorites/items/fav-rebuild',
        videoPlayerBindingsFactory: _mobileTestBindings,
      ),
    );
    expect(find.text('重建后的用户消息'), findsOneWidget);

    // 卸载旧树（ProviderScope 随树卸载销毁其 container），
    // 证明重建不依赖任何内存对象。
    await tester.pumpWidget(const SizedBox.shrink());

    await pumpTestApp(
      tester,
      preferences: prefs,
      database: db,
      router: createAppRouter(
        initialLocation: '/favorites/items/fav-rebuild',
        videoPlayerBindingsFactory: _mobileTestBindings,
      ),
    );

    expect(find.text('重建后的用户消息'), findsOneWidget);
    expect(find.text('重建后的助手回复'), findsOneWidget);
    expect(find.text('DeepSeek V4 Flash'), findsOneWidget);
  });

  testWidgets('已删除收藏的旧 URL 显示收藏不存在', (tester) async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    seedFavorite(
      db,
      id: 'fav-deleted',
      userMessageContent: '将被删除的问题',
      assistantContent: '将被删除的回复',
    );
    final prefs = await _testPrefs(db);
    // 通过 repository API 删除，模拟记录已被移除。
    SqliteFavoritesRepository(db).deleteMany({'fav-deleted'});

    final router = createAppRouter(
      initialLocation: '/favorites/items/fav-deleted',
      videoPlayerBindingsFactory: _mobileTestBindings,
    );
    await pumpTestApp(tester, preferences: prefs, database: db, router: router);

    expect(find.text('收藏不存在'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('收藏夹深链命中目标路由并规范化非法容量', (tester) async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    seedCollection(db, id: 'col-deep', name: '深链收藏夹');
    seedFavoriteItems(db, collectionId: 'col-deep', count: 21);
    final prefs = await _testPrefs(db);

    final router = createAppRouter(
      initialLocation: '/favorites/collections/col-deep?page=2&pageSize=7',
      videoPlayerBindingsFactory: _mobileTestBindings,
    );
    await pumpTestApp(tester, preferences: prefs, database: db, router: router);
    await tester.pumpAndSettle();

    expect(
      router.routerDelegate.currentConfiguration.last.matchedLocation,
      '/favorites/collections/col-deep',
    );
    final queryParameters = router.routerDelegate.state.uri.queryParameters;
    expect(queryParameters[AppRouteParameter.page], '2');
    expect(queryParameters[AppRouteParameter.pageSize], '20');
    expect(tester.takeException(), isNull);
  });

  testWidgets('图片媒体命名路由保留路径参数且可返回同步页', (tester) async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    final prefs = await _testPrefs(db);

    final router = createAppRouter(
      initialLocation: AppDestination.sync.path,
      videoPlayerBindingsFactory: _mobileTestBindings,
    );
    await pumpTestApp(tester, preferences: prefs, database: db, router: router);

    unawaited(
      router.pushNamed(
        AppRouteName.mediaImage,
        queryParameters: {AppRouteParameter.mediaPath: '/相册/猫.jpg'},
      ),
    );
    await tester.pumpAndSettle();

    expect(
      router.routerDelegate.currentConfiguration.last.matchedLocation,
      '/sync/media/image',
    );
    expect(
      router.routerDelegate.state.uri.queryParameters[AppRouteParameter
          .mediaPath],
      '/相册/猫.jpg',
    );
    // 未 seed 会话 → 恢复页而非抛异常
    expect(find.text('媒体会话已失效'), findsOneWidget);

    router.pop();
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.last.matchedLocation,
      '/sync',
    );
  });

  testWidgets('媒体路由缺少路径参数时显示恢复页且不抛异常', (tester) async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    final prefs = await _testPrefs(db);

    final router = createAppRouter(
      initialLocation: '/sync/media/image',
      videoPlayerBindingsFactory: _mobileTestBindings,
    );
    await pumpTestApp(tester, preferences: prefs, database: db, router: router);

    expect(find.text('媒体链接无效'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('聊天会话深链在首帧后选中目标会话', (tester) async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    final prefs = await TestFixtures.seedPreferences(
      database: db,
      conversations: [
        TestFixtures.conversation('conv-a', '会话 A', DateTime(2026, 1, 2)),
        TestFixtures.conversation('conv-b', '会话 B', DateTime(2026, 1, 3)),
      ],
    );

    final router = createAppRouter(
      initialLocation: '/chat?conversationId=conv-a',
      videoPlayerBindingsFactory: _mobileTestBindings,
    );
    await pumpTestApp(tester, preferences: prefs, database: db, router: router);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatScreen)),
    );
    expect(container.read(chatSessionsProvider).activeConversationId, 'conv-a');
    // AppBar 标题；侧栏历史同样可能列出该条目，故用 findsWidgets。
    expect(find.text('会话 A'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('切换顶层页面时底栏与桌面侧栏宿主保持常驻不重建', (tester) async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    final prefs = await _testPrefs(db);

    final compactRouter = createAppRouter(
      initialLocation: AppDestination.chat.path,
      videoPlayerBindingsFactory: _mobileTestBindings,
    );
    addTearDown(compactRouter.dispose);
    await pumpTestApp(
      tester,
      preferences: prefs,
      database: db,
      router: compactRouter,
      viewportSize: const Size(390, 844),
    );
    final navBarBefore = tester.element(find.byType(NavigationBar));
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(AppDestination.history.label),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      compactRouter.routerDelegate.currentConfiguration.last.matchedLocation,
      AppDestination.history.path,
    );
    expect(tester.element(find.byType(NavigationBar)), same(navBarBefore));

    final desktopRouter = createAppRouter(
      initialLocation: AppDestination.chat.path,
      videoPlayerBindingsFactory: _mobileTestBindings,
    );
    addTearDown(desktopRouter.dispose);
    await pumpTestApp(
      tester,
      preferences: prefs,
      database: db,
      router: desktopRouter,
      viewportSize: const Size(1280, 900),
    );
    final hostBefore = tester.element(find.byType(AppShellHost));
    desktopRouter.go(AppDestination.settings.path);
    await tester.pumpAndSettle();
    expect(
      desktopRouter.routerDelegate.currentConfiguration.last.matchedLocation,
      AppDestination.settings.path,
    );
    expect(tester.element(find.byType(AppShellHost)), same(hostBefore));
    expect(tester.takeException(), isNull);
  });

  testWidgets('桌面预设独占全高，收起后切页保留滚动位置且不影响作品侧栏', (tester) async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    final prefs = await TestFixtures.seedPreferences(
      database: db,
      conversations: [
        {
          ...TestFixtures.conversation('a', '夜间笔记', DateTime(2026, 9, 17)),
          'selectedPresetPromptId': 'writing',
        },
      ],
      prompts: [
        TestFixtures.presetPrompt(
          id: 'writing',
          messages: [
            for (var i = 1; i <= 30; i++)
              TestFixtures.promptMessage(id: 'rule-$i', title: '写作规则 $i'),
          ],
        ),
      ],
    );
    final router = createAppRouter(
      videoPlayerBindingsFactory: _mobileTestBindings,
    );
    addTearDown(router.dispose);
    await pumpTestApp(
      tester,
      preferences: prefs,
      database: db,
      router: router,
      viewportSize: const Size(1266, 764),
    );
    await tester.tap(find.text('预设'));
    await tester.pumpAndSettle();
    expect(find.text('写作规则 8').hitTestable(), findsOneWidget);
    final target = find.text('写作规则 20');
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
    final chat = find.byType(ChatScreen);
    final initialWidth = tester.getSize(chat).width;
    await tester.tap(find.byTooltip('收起侧栏'));
    await tester.pumpAndSettle();
    expect(target, findsNothing);
    expect(tester.getSize(chat).width, greaterThan(initialWidth));

    await tester.tap(find.byTooltip('Agent'));
    await tester.pumpAndSettle();
    expect(find.text('搜索作品'), findsOneWidget);
    await tester.tap(find.byTooltip('对话'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('展开侧栏'));
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
    expect(tester.getSize(chat).width, initialWidth);

    tester.view.physicalSize = const Size(1099, 764);
    await tester.pumpAndSettle();
    expect(find.byTooltip('打开侧边内容'), findsOneWidget);
    expect(find.byTooltip('收起侧栏'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('顶层保活保留对话与历史滚动位置，历史打开会话复用唯一对话页并可返回原位', (tester) async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    final baseTime = DateTime(2026, 5, 1, 12);
    final longMessages = <ChatMessage>[];
    String? parentId = rootConversationParentId;
    for (var i = 0; i < 24; i += 1) {
      final msg = ChatMessage(
        id: 'm-$i',
        role: i.isEven ? ChatMessageRole.user : ChatMessageRole.assistant,
        content: '长会话消息 $i\n${'内容占高行 ' * 12}',
        createdAt: baseTime.add(Duration(minutes: i)),
        parentId: parentId,
      );
      longMessages.add(msg);
      parentId = msg.id;
    }
    final repository = SqliteChatConversationRepository(db);
    await repository.saveConversation(
      ChatConversation(
        id: 'conv-long',
        title: '长对话',
        createdAt: baseTime,
        updatedAt: baseTime.add(const Duration(hours: 2)),
        messageNodes: longMessages,
      ),
    );
    for (var i = 1; i <= 25; i += 1) {
      final ts = baseTime.subtract(Duration(hours: i));
      final msgId = 'hist-msg-$i';
      await repository.saveConversation(
        ChatConversation(
          id: 'conv-hist-$i',
          title: '历史会话 $i',
          createdAt: ts,
          updatedAt: ts,
          messageNodes: [
            ChatMessage(
              id: msgId,
              role: ChatMessageRole.user,
              content: '历史内容 $i',
              createdAt: ts,
              parentId: rootConversationParentId,
            ),
          ],
          selectedChildByParentId: {rootConversationParentId: msgId},
        ),
      );
    }
    final prefs = await _testPrefs(db);
    final router = createAppRouter(
      initialLocation: AppDestination.chat.path,
      videoPlayerBindingsFactory: _mobileTestBindings,
    );
    addTearDown(router.dispose);
    await pumpTestApp(
      tester,
      preferences: prefs,
      database: db,
      router: router,
      viewportSize: const Size(1280, 720),
    );
    await tester.pumpAndSettle();

    // 初始落在底部，向上滚到靠前消息并记录 ChatScreen 实例身份。
    final chatElement = tester.element(find.byType(ChatScreen));
    expect(find.textContaining('长会话消息 23', findRichText: true), findsWidgets);
    final chatCenter = tester.getCenter(find.byType(ChatScreen));
    final chatDragStart = Offset(chatCenter.dx, chatCenter.dy - 120);
    for (var i = 0; i < 6; i += 1) {
      await tester.dragFrom(chatDragStart, const Offset(0, 400));
      await tester.pump();
    }
    expect(find.textContaining('长会话消息 23', findRichText: true), findsNothing);
    final midVisibleText = tester
        .widgetList<ChatMessageBubble>(find.byType(ChatMessageBubble))
        .first
        .message
        .content;

    // 切到历史页并向下滚动列表，再切回对话页：实例与滚动位置均应原样保留。
    await tester.tap(find.text(AppDestination.history.label).first);
    await tester.pumpAndSettle();
    final historyElement = tester.element(find.byType(HistoryScreen));
    final historyScrollable = find.descendant(
      of: find.descendant(
        of: find.byType(HistoryScreen),
        matching: find.byType(ListView),
      ),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('历史会话 15'),
      250,
      scrollable: historyScrollable,
    );
    await tester.pump();
    expect(find.text('历史会话 15'), findsOneWidget);
    expect(find.text('历史会话 1'), findsNothing);

    await tester.tap(find.text(AppDestination.chat.label).first);
    await tester.pumpAndSettle();
    expect(tester.element(find.byType(ChatScreen)), same(chatElement));
    expect(
      tester
          .widgetList<ChatMessageBubble>(find.byType(ChatMessageBubble))
          .first
          .message
          .content,
      midVisibleText,
    );

    // 切回历史页：历史页实例与滚动位置同样保留；点击条目复用唯一 ChatScreen。
    await tester.tap(find.text(AppDestination.history.label).first);
    await tester.pumpAndSettle();
    expect(tester.element(find.byType(HistoryScreen)), same(historyElement));
    expect(find.text('历史会话 15'), findsOneWidget);

    await tester.tap(find.text('历史会话 15'));
    await tester.pumpAndSettle();
    expect(find.byType(ChatScreen, skipOffstage: false), findsOneWidget);
    expect(tester.element(find.byType(ChatScreen)), same(chatElement));
    final container = ProviderScope.containerOf(chatElement);
    expect(
      container.read(chatSessionsProvider).activeConversationId,
      'conv-hist-15',
    );

    // 系统返回应先回到历史页原位，再次系统返回回对话页，第三次不再弹回历史页。
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.routerDelegate.state.uri.path, AppDestination.history.path);
    expect(find.text('历史会话 15'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.routerDelegate.state.uri.path, AppDestination.chat.path);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.routerDelegate.state.uri.path, AppDestination.chat.path);
    expect(tester.takeException(), isNull);
  });

  testWidgets('保活的历史页在切走后迟到的异步查询不会劫持当前路由', (tester) async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    final prefs = await _testPrefs(db);
    final query = ControllableHistoryPageQuery();
    final router = createAppRouter(
      initialLocation: AppDestination.chat.path,
      videoPlayerBindingsFactory: _mobileTestBindings,
    );
    addTearDown(router.dispose);
    await pumpTestApp(
      tester,
      preferences: prefs,
      database: db,
      router: router,
      viewportSize: const Size(1280, 900),
      extraOverrides: [historyPageQueryProvider.overrideWithValue(query)],
    );

    await tester.tap(find.text(AppDestination.history.label).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(query.pendingCount, 1);

    await tester.tap(find.text(AppDestination.chat.label).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(router.routerDelegate.state.uri.path, AppDestination.chat.path);

    query.completeSuccess(
      0,
      items: [
        ChatConversationSummary(
          id: 'late-conv',
          title: '迟到的历史记录',
          updatedAt: DateTime(2026, 5, 1),
        ),
      ],
      totalItems: 1,
    );
    await tester.pump();
    await tester.pump();

    expect(router.routerDelegate.state.uri.path, AppDestination.chat.path);
    expect(find.byType(ChatScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('历史页路由参数', () {
    HistoryBrowseRouteQuery parse(Map<String, String> params) =>
        HistoryBrowseRouteQuery.fromQueryParameters(params);

    test('解析默认值、非法整数并完成有效参数往返', () {
      final defaults = parse(const {});
      expect(defaults.page, isNull);
      expect(defaults.pageSize, isNull);
      expect(defaults.keyword, isEmpty);

      final malformed = parse(const {'page': 'abc', 'pageSize': '1.5'});
      expect(malformed.page, isNull);
      expect(malformed.pageSize, isNull);

      const original = HistoryBrowseRouteQuery(
        page: 3,
        pageSize: 50,
        keyword: '关键词',
      );
      final restored = parse(
        original.toQueryParameters(resolvedPage: 3, resolvedPageSize: 50),
      );

      expect(restored.page, 3);
      expect(restored.pageSize, 50);
      expect(restored.keyword, '关键词');
    });

    testWidgets('中文关键词深链恢复搜索结果且不抛异常', (tester) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);
      final prefs = await createSeededPreferences(db);

      final router = createAppRouter(
        initialLocation: '/history?q=${Uri.encodeQueryComponent('重构')}',
        videoPlayerBindingsFactory: _mobileTestBindings,
      );
      await pumpTestApp(
        tester,
        preferences: prefs,
        database: db,
        router: router,
      );

      expect(find.text('Rust 重构计划'), findsOneWidget);
      expect(find.text('Flutter 路线图'), findsNothing);
      expect(router.routerDelegate.state.uri.queryParameters['q'], '重构');
      expect(tester.takeException(), isNull);
    });
  });
}
