import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/composition/sync_workspace_screen.dart';
import 'package:oh_my_llm/app/composition/video_player_platform_bindings_factory.dart';
import 'package:oh_my_llm/app/navigation/app_destination.dart';
import 'package:oh_my_llm/app/router/app_material_route.dart';
import 'package:oh_my_llm/app/shell/app_shell_scaffold.dart';
import 'package:oh_my_llm/features/agent/presentation/agent_navigation_drawer.dart';
import 'package:oh_my_llm/features/agent/presentation/agent_run_screen.dart';
import 'package:oh_my_llm/features/agent/presentation/agent_screen.dart';
import 'package:oh_my_llm/features/chat/presentation/chat_assistant_message_editor_screen.dart';
import 'package:oh_my_llm/features/chat/presentation/chat_image_preview_page.dart';
import 'package:oh_my_llm/features/chat/presentation/chat_screen.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/sidebar/chat_navigation_drawer.dart';
import 'package:oh_my_llm/features/favorites/presentation/favorite_collection_items_screen.dart';
import 'package:oh_my_llm/features/favorites/presentation/favorite_collections_screen.dart';
import 'package:oh_my_llm/features/favorites/presentation/favorite_detail_screen.dart';
import 'package:oh_my_llm/features/history/presentation/history_screen.dart';
import 'package:oh_my_llm/features/media/presentation/pages/media_route_pages.dart';
import 'package:oh_my_llm/features/media/presentation/pages/video_player_platform_bindings.dart';
import 'package:oh_my_llm/features/settings/presentation/prompt_editor_screens.dart';
import 'package:oh_my_llm/features/settings/presentation/settings_screen.dart';
import 'package:oh_my_llm/features/settings/presentation/world_book_editor_screen.dart';

/// 应用顶层路由配置。
///
/// 顶层导航目的地通过 [StatefulShellRoute] 共用常驻壳层并保活各分支页面状态与滚动位置；
/// 全屏编辑页、详情页与媒体预览经根导航压栈，保留平台原生转场与预测性返回手势。
/// 收藏浏览为三级结构：总览网格 -> 收藏夹内容 -> 收藏详情，详情经 pushNamed 进入、
/// pop 回到上一级。初始落地页为聊天页。
final appRouterProvider = Provider<GoRouter>((ref) {
  final router = createAppRouter(
    videoPlayerBindingsFactory: createAppVideoPlayerBindingsFactory(),
  );
  ref.onDispose(router.dispose);
  return router;
});

/// 创建应用 GoRouter，可传入 [initialLocation] 供测试直接打开深链。
///
/// [videoPlayerBindingsFactory] 由 app composition 提供页面级平台 bindings：
/// 每次打开视频时由页面调用一次。测试显式注入 fake 工厂，禁止依赖宿主平台。
///
/// 默认参数必须是编译期常量，而枚举实例属性不能出现在常量表达式中，
/// 故用可空参数 + 运行时兜底指向聊天页。
GoRouter createAppRouter({
  String? initialLocation,
  required VideoPlayerPlatformBindingsFactory videoPlayerBindingsFactory,
}) {
  final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'app-root');
  final branchNavigatorKeys = {
    for (final destination in AppDestination.values)
      destination: GlobalKey<NavigatorState>(
        debugLabel: 'app-shell-${destination.name}',
      ),
  };

  AppDestination? resolveActiveAuxiliary(GoRouterState state) {
    final path = state.uri.path;
    if (path == AppDestination.chat.path) {
      return AppDestination.chat;
    }
    if (path == AppDestination.agent.path) {
      return AppDestination.agent;
    }
    return null;
  }

  final auxiliaryBuilders = <AppDestination, WidgetBuilder>{
    AppDestination.chat: (_) => const ChatWorkspaceSidebar(),
    AppDestination.agent: (_) => const AgentNavigationDrawer(),
  };

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: initialLocation ?? AppDestination.chat.path,
    routes: [
      appMaterialRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/chat/images/:imageId',
        builder: (context, state) =>
            ChatImagePreviewPage(imageId: state.pathParameters['imageId']!),
      ),
      StatefulShellRoute(
        navigatorContainerBuilder: (context, navigationShell, children) =>
            AppStatefulBranchContainer(
              currentIndex: navigationShell.currentIndex,
              children: children,
            ),
        builder: (context, state, navigationShell) {
          final currentDestination =
              AppDestination.values[navigationShell.currentIndex];
          return AppShellHost(
            currentDestination: currentDestination,
            activeAuxiliaryDestination: resolveActiveAuxiliary(state),
            auxiliaryBuilders: auxiliaryBuilders,
            onDestinationSelected: (destination) =>
                navigationShell.goBranch(destination.index),
            child: navigationShell,
          );
        },
        branches: [
          StatefulShellBranch(
            navigatorKey: branchNavigatorKeys[AppDestination.chat],
            routes: [
              appShellDestinationRoute(
                path: AppDestination.chat.path,
                name: AppDestination.chat.name,
                builder: (context, state) => ChatScreen(
                  initialConversationId:
                      state.pathParameters[AppRouteParameter.conversationId] ??
                      state.uri.queryParameters[AppRouteParameter
                          .conversationId],
                ),
                routes: [
                  appMaterialRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path:
                        'conversations/:${AppRouteParameter.conversationId}/messages/:${AppRouteParameter.messageId}/edit',
                    name: AppRouteName.chatAssistantMessageEditor,
                    builder: (_, state) {
                      final conversationId = state
                          .pathParameters[AppRouteParameter.conversationId]!;
                      final messageId =
                          state.pathParameters[AppRouteParameter.messageId]!;
                      return ChatAssistantMessageEditorScreen(
                        key: ValueKey((conversationId, messageId)),
                        conversationId: conversationId,
                        messageId: messageId,
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: branchNavigatorKeys[AppDestination.history],
            routes: [
              appShellDestinationRoute(
                path: AppDestination.history.path,
                name: AppDestination.history.name,
                // 只消费 query 中的可序列化浏览窗口参数；校验与夹取在 controller。
                builder: (context, state) => HistoryScreen(
                  routeQuery: HistoryBrowseRouteQuery.fromQueryParameters(
                    state.uri.queryParameters,
                  ),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: branchNavigatorKeys[AppDestination.agent],
            routes: [
              appShellDestinationRoute(
                path: AppDestination.agent.path,
                name: AppDestination.agent.name,
                builder: (context, state) => const AgentScreen(),
                routes: [
                  appMaterialRoute(
                    path: 'workspaces/:workspaceId/runs/:runId',
                    name: 'agentRun',
                    builder: (context, state) => AgentRunScreen(
                      workspaceId: state.pathParameters['workspaceId']!,
                      runId: state.pathParameters['runId']!,
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: branchNavigatorKeys[AppDestination.favorites],
            routes: [
              appShellDestinationRoute(
                path: AppDestination.favorites.path,
                name: AppDestination.favorites.name,
                builder: (context, state) => const FavoriteCollectionsScreen(),
                routes: [
                  appMaterialRoute(
                    path: 'collections/:${AppRouteParameter.collectionId}',
                    name: AppRouteName.favoriteCollectionItems,
                    builder: (context, state) => FavoriteCollectionItemsScreen(
                      routeCollectionId:
                          state.pathParameters[AppRouteParameter.collectionId],
                      routePage: int.tryParse(
                        state.uri.queryParameters[AppRouteParameter.page] ?? '',
                      ),
                      routePageSize: int.tryParse(
                        state.uri.queryParameters[AppRouteParameter.pageSize] ??
                            '',
                      ),
                    ),
                  ),
                  appMaterialRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'items/:${AppRouteParameter.favoriteId}',
                    name: AppRouteName.favoriteItemDetail,
                    builder: (context, state) => FavoriteDetailScreen(
                      favoriteId:
                          state.pathParameters[AppRouteParameter.favoriteId],
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: branchNavigatorKeys[AppDestination.settings],
            routes: [
              appShellDestinationRoute(
                path: AppDestination.settings.path,
                name: AppDestination.settings.name,
                builder: (context, state) => const SettingsScreen(),
                routes: [
                  appMaterialRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'presets/new',
                    builder: (context, state) => const PresetEditorScreen(),
                  ),
                  appMaterialRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'presets/:presetId',
                    builder: (context, state) => PresetEditorScreen(
                      presetId: state.pathParameters['presetId'],
                    ),
                  ),
                  appMaterialRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'worldbooks/new',
                    builder: (_, _) => const WorldBookEditorScreen(),
                  ),
                  appMaterialRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'worldbooks/:worldBookId',
                    builder: (_, state) => WorldBookEditorScreen(
                      worldBookId: state.pathParameters['worldBookId'],
                    ),
                  ),
                  appMaterialRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'memory-prompts/new',
                    builder: (_, _) => const MemoryPromptEditorScreen(),
                  ),
                  appMaterialRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'memory-prompts/:promptId',
                    builder: (_, state) => MemoryPromptEditorScreen(
                      promptId: state.pathParameters['promptId'],
                    ),
                  ),
                  appMaterialRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'template-prompts/new',
                    builder: (_, _) => const TemplatePromptEditorScreen(),
                  ),
                  appMaterialRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'template-prompts/:promptId',
                    builder: (_, state) => TemplatePromptEditorScreen(
                      promptId: state.pathParameters['promptId'],
                    ),
                  ),
                  appMaterialRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'fixed-sequences/new',
                    builder: (_, _) => const FixedPromptSequenceEditorScreen(),
                  ),
                  appMaterialRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'fixed-sequences/:sequenceId',
                    builder: (_, state) => FixedPromptSequenceEditorScreen(
                      sequenceId: state.pathParameters['sequenceId'],
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: branchNavigatorKeys[AppDestination.sync],
            routes: [
              appShellDestinationRoute(
                path: AppDestination.sync.path,
                name: AppDestination.sync.name,
                builder: (context, state) => const SyncWorkspaceScreen(),
                routes: [
                  appMaterialRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'media/image',
                    name: AppRouteName.mediaImage,
                    builder: (context, state) => MediaImageRoutePage(
                      relativePath: state
                          .uri
                          .queryParameters[AppRouteParameter.mediaPath],
                    ),
                  ),
                  appMaterialRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'media/video',
                    name: AppRouteName.mediaVideo,
                    builder: (context, state) => MediaVideoRoutePage(
                      relativePath: state
                          .uri
                          .queryParameters[AppRouteParameter.mediaPath],
                      bindingsFactory: videoPlayerBindingsFactory,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) {
      return Scaffold(body: Center(child: Text('未找到页面：${state.uri}')));
    },
  );
}
