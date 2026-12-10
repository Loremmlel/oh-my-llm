import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/widgets/app_entrance_transition.dart';

/// 单个保活分支的活跃状态作用域，仅在自身切入/切出时通知该分支内的返回拦截器。
class ShellBranchActiveScope extends InheritedWidget {
  const ShellBranchActiveScope({
    required this.isActive,
    required super.child,
    super.key,
  });

  final bool isActive;

  static bool isActiveOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<ShellBranchActiveScope>()
          ?.isActive ??
      true;

  @override
  bool updateShouldNotify(ShellBranchActiveScope oldWidget) =>
      isActive != oldWidget.isActive;
}

/// 顶层保活分支容器：保留所有已访问页面的滚动与状态，同时对非活跃分支做焦点、语义、
/// 指针与动画隔离，并在切换分支时播放零 `saveLayer` 的底色遮罩揭示动画。
class AppStatefulBranchContainer extends StatelessWidget {
  const AppStatefulBranchContainer({
    required this.currentIndex,
    required this.children,
    super.key,
  });

  final int currentIndex;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return AppSurfaceReveal(
      surfaceColor: Theme.of(context).scaffoldBackgroundColor,
      revealKey: currentIndex,
      child: IndexedStack(
        index: currentIndex,
        children: [
          for (var i = 0; i < children.length; i++)
            ShellBranchSlot(active: i == currentIndex, child: children[i]),
        ],
      ),
    );
  }
}

class ShellBranchSlot extends StatelessWidget {
  const ShellBranchSlot({required this.active, required this.child, super.key});

  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ShellBranchActiveScope(
      isActive: active,
      child: IgnorePointer(
        ignoring: !active,
        child: ExcludeSemantics(
          excluding: !active,
          child: ExcludeFocus(
            excluding: !active,
            child: TickerMode(
              enabled: active,
              child: RepaintBoundary(child: child),
            ),
          ),
        ),
      ),
    );
  }
}
