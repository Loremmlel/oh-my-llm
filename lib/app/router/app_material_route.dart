import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'package:oh_my_llm/core/constants/app_animations.dart';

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

/// 壳内顶层目的地页面路由：侧栏与底栏由外层常驻壳层保持静止，仅内容区做平滑过渡。
///
/// 同级切换时旧内容快速淡出、新内容淡入并轻微上浮落位；当子路由压栈覆盖其上时
/// 保持底层页面可见，确保子页面推入与 Android 预测性返回预览自然衔接。
GoRoute appShellDestinationRoute({
  required String path,
  String? name,
  required Widget Function(BuildContext, GoRouterState) builder,
  List<RouteBase> routes = const [],
}) => GoRoute(
  path: path,
  name: name,
  routes: routes,
  pageBuilder: (context, state) => CustomTransitionPage<void>(
    key: state.pageKey,
    name: state.name ?? state.path,
    restorationId: state.pageKey.value,
    arguments: {...state.pathParameters, ...state.uri.queryParameters},
    transitionDuration: AppAnimations.pageTransition,
    reverseTransitionDuration: AppAnimations.panelTransition,
    child: builder(context, state),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (MediaQuery.disableAnimationsOf(context)) {
        return child;
      }
      final isReversing = animation.status == AnimationStatus.reverse;
      final fadeAnimation = CurvedAnimation(
        parent: animation,
        curve: isReversing
            ? const Interval(0.65, 1.0, curve: Curves.easeInCubic)
            : const Interval(0.15, 1.0, curve: AppAnimations.standardCurve),
      );
      if (isReversing) {
        return FadeTransition(opacity: fadeAnimation, child: child);
      }
      final slideAnimation =
          Tween<Offset>(
            begin: const Offset(0, 0.015),
            end: Offset.zero,
          ).animate(
            CurvedAnimation(
              parent: animation,
              curve: AppAnimations.standardCurve,
            ),
          );
      return FadeTransition(
        opacity: fadeAnimation,
        child: SlideTransition(position: slideAnimation, child: child),
      );
    },
  ),
);
