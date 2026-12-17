import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/navigation/app_destination.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_entrance_transition.dart';

/// Windows 下钻时揭示新页，返回时由下层页负责揭示。
class AppDesktopPageTransitionsBuilder extends PageTransitionsBuilder {
  const AppDesktopPageTransitionsBuilder({required this.reduceMotion});

  final bool reduceMotion;

  @override
  Duration get transitionDuration =>
      reduceMotion ? Duration.zero : AppAnimations.overlayEnter;

  @override
  Duration get reverseTransitionDuration =>
      reduceMotion ? Duration.zero : AppAnimations.quickTransition;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final exiting = animation.status == AnimationStatus.reverse;
    final surface = switch (route.settings.name) {
      AppRouteName.mediaImage || AppRouteName.mediaVideo => Colors.black,
      _ => Theme.of(context).scaffoldBackgroundColor,
    };
    // 保持页面在树中的位置不变。Offstage 停止绘制和命中，焦点另行隔离。
    return Offstage(
      offstage: exiting,
      child: ExcludeFocus(
        excluding: exiting,
        child: _desktopReveal(
          surface: surface,
          primary: animation,
          secondary: secondaryAnimation,
          child: child,
        ),
      ),
    );
  }
}

/// 分支根页没有主转场。直接监听所属路由的次动画，避免委托转场的静态代理。
class AppBranchReturnTransition extends StatelessWidget {
  const AppBranchReturnTransition({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (theme.platform != TargetPlatform.windows) return child;
    final secondary = ModalRoute.of(context)!.secondaryAnimation!;
    return AnimatedBuilder(
      animation: secondary,
      child: child,
      builder: (context, content) => _desktopReveal(
        surface: theme.scaffoldBackgroundColor,
        primary: kAlwaysCompleteAnimation,
        secondary: secondary,
        child: content!,
      ),
    );
  }
}

Widget _desktopReveal({
  required Color surface,
  required Animation<double> primary,
  required Animation<double> secondary,
  required Widget child,
}) {
  final returning = secondary.status == AnimationStatus.reverse;
  return AppSurfaceScrimTransition(
    animation: returning ? ReverseAnimation(secondary) : primary,
    surfaceColor: surface,
    slideOffsetY: returning ? 6 : 16,
    child: child,
  );
}
