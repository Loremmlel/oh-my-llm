import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/theme/app_page_transitions.dart';

/// 显式使用应用的 Material 页面，让子页面转场和系统预测性返回共用同一套主题。
GoRoute appMaterialRoute({
  required String path,
  String? name,
  GlobalKey<NavigatorState>? parentNavigatorKey,
  required Widget Function(BuildContext, GoRouterState) builder,
  List<RouteBase> routes = const [],
}) => GoRoute(
  path: path,
  name: name,
  parentNavigatorKey: parentNavigatorKey,
  routes: routes,
  pageBuilder: (context, state) => MaterialPage<void>(
    key: state.pageKey,
    name: state.name ?? state.path,
    restorationId: state.pageKey.value,
    arguments: {...state.pathParameters, ...state.uri.queryParameters},
    child: builder(context, state),
  ),
);

/// 壳内顶层分支根路由：分支间切换由外层 [StatefulShellRoute] 容器统一做零
/// `saveLayer` 揭示动效并保活页面状态，根页自身不再叠加二次整页转场；
/// 压栈子路由仍由 [appMaterialRoute] 提供原生转场与预测性返回预览。
GoRoute appShellDestinationRoute({
  required String path,
  String? name,
  required Widget Function(BuildContext, GoRouterState) builder,
  List<RouteBase> routes = const [],
}) => GoRoute(
  path: path,
  name: name,
  routes: routes,
  pageBuilder: (context, state) => NoTransitionPage<void>(
    key: state.pageKey,
    name: state.name ?? state.path,
    restorationId: state.pageKey.value,
    arguments: {...state.pathParameters, ...state.uri.queryParameters},
    child: AppBranchReturnTransition(child: builder(context, state)),
  ),
);
