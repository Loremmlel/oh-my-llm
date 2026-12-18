import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/navigation/app_destination.dart';
import 'package:oh_my_llm/app/shell/app_shell_branch.dart';
import 'package:oh_my_llm/core/constants/app_constants.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/theme/app_typography.dart';
import 'package:oh_my_llm/core/widgets/app_entrance_transition.dart';
import 'package:oh_my_llm/core/widgets/app_selectable_surface.dart';

import 'package:oh_my_llm/features/agent/presentation/agent_navigation_drawer.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/sidebar/chat_navigation_drawer.dart';

final workspaceSidebarBuilders = <AppDestination, WidgetBuilder>{
  AppDestination.chat: (_) => const ChatWorkspaceSidebar(),
  AppDestination.agent: (_) => const AgentNavigationDrawer(),
};

class ShellNavigationFrame extends StatefulWidget {
  const ShellNavigationFrame({
    required this.destination,
    required this.compact,
    required this.spacious,
    required this.body,
    this.appBar,
    this.endDrawer,
    this.auxiliary,
    this.activeAuxiliaryDestination,
    this.auxiliaryBuilders = const {},
    this.onSelected,
    super.key,
  });
  final AppDestination destination;
  final bool compact, spacious;
  final PreferredSizeWidget? appBar;
  final Widget? endDrawer, auxiliary;
  final Widget body;
  final AppDestination? activeAuxiliaryDestination;
  final Map<AppDestination, WidgetBuilder> auxiliaryBuilders;
  final ValueChanged<AppDestination>? onSelected;

  @override
  State<ShellNavigationFrame> createState() => _ShellNavigationFrameState();
}

class _ShellNavigationFrameState extends State<ShellNavigationFrame>
    with SingleTickerProviderStateMixin {
  final _collapsed = <AppDestination>{};
  late final AnimationController _sidebar;

  bool get _hasPanel =>
      widget.auxiliary != null || widget.activeAuxiliaryDestination != null;

  bool get _expanded => !_collapsed.contains(widget.destination);

  @override
  void initState() {
    super.initState();
    _sidebar = AnimationController(
      vsync: this,
      duration: AppAnimations.panelTransition,
      value: 1,
    );
  }

  @override
  void didUpdateWidget(ShellNavigationFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 仅手动收放时播放动画，切页或跨过布局断点时直接恢复目标状态。
    if (widget.destination != oldWidget.destination ||
        widget.spacious != oldWidget.spacious) {
      _sidebar.value = _expanded ? 1 : 0;
    }
  }

  @override
  void dispose() {
    _sidebar.dispose();
    super.dispose();
  }

  void _toggleSidebar() {
    setState(() {
      if (!_collapsed.remove(widget.destination)) {
        _collapsed.add(widget.destination);
      }
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _sidebar.value = _expanded ? 1 : 0;
    } else if (_expanded) {
      _sidebar.forward();
    } else {
      _sidebar.reverse();
    }
  }

  Widget _buildWorkspaceSidebar(BuildContext context) {
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    const dividerWidth = 1.0;
    const width = AppContentWidths.workspaceSidebar + dividerWidth;
    final surface = Theme.of(context).colorScheme.surfaceContainer;
    final panel = widget.auxiliaryBuilders.isEmpty
        ? widget.auxiliary
        : _KeepAliveAuxiliarySlot(
            activeDestination: widget.activeAuxiliaryDestination,
            builders: widget.auxiliaryBuilders,
            surfaceColor: surface,
          );
    final sidebar = SizedBox(
      width: AppContentWidths.workspaceSidebar,
      child: Material(
        color: surface,
        child: Padding(
          padding: const EdgeInsets.only(top: AppSpacing.md),
          child: panel,
        ),
      ),
    );
    return AnimatedBuilder(
      animation: _sidebar,
      builder: (context, child) {
        final progress = AppAnimations.emphasizedCurve.transform(
          _sidebar.value,
        );
        // 对齐物理像素，避免侧栏平移时文字反复落在不同的亚像素位置。
        final visibleWidth =
            (progress * width * pixelRatio).round() / pixelRatio;
        // 只改变可见宽度，让面板滑入导航列后方，避免表单在动画中换行。
        return Visibility(
          visible: _hasPanel && progress > 0,
          maintainState: true,
          child: ClipRect(
            child: Align(
              alignment: Alignment.centerRight,
              widthFactor: progress == 1 ? 1 : visibleWidth / width,
              child: child,
            ),
          ),
        );
      },
      child: IgnorePointer(
        ignoring: !_expanded,
        child: RepaintBoundary(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              sidebar,
              const VerticalDivider(width: dividerWidth),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.appBar,
      endDrawer: widget.endDrawer,
      endDrawerEnableOpenDragGesture: false,
      bottomNavigationBar: widget.compact
          ? _CompactNavigationBar(
              currentDestination: widget.destination,
              onDestinationSelected: widget.onSelected,
            )
          : null,
      body: Row(
        children: [
          if (!widget.compact) ...[
            _DesktopNavigationRail(
              currentDestination: widget.destination,
              onDestinationSelected: widget.onSelected,
            ),
            const VerticalDivider(width: 1),
          ],
          if (widget.spacious) _buildWorkspaceSidebar(context),
          Expanded(
            child: _SidebarScope(
              visible: widget.spacious && _hasPanel && _expanded,
              toggle: _toggleSidebar,
              child: widget.body,
            ),
          ),
        ],
      ),
    );
  }
}

/// 仅通知顶栏按钮，避免收放侧栏时重建保活页面。
class _SidebarScope extends InheritedWidget {
  const _SidebarScope({
    required this.visible,
    required this.toggle,
    required super.child,
  });

  final bool visible;
  final VoidCallback toggle;

  @override
  bool updateShouldNotify(_SidebarScope oldWidget) =>
      visible != oldWidget.visible;
}

class WorkspaceSidebarButton extends StatelessWidget {
  const WorkspaceSidebarButton({super.key});

  @override
  Widget build(BuildContext context) {
    final sidebar = context
        .dependOnInheritedWidgetOfExactType<_SidebarScope>()!;
    return IconButton(
      tooltip: sidebar.visible ? '收起侧栏' : '展开侧栏',
      onPressed: sidebar.toggle,
      icon: Transform.flip(
        flipX: !sidebar.visible,
        child: const Icon(Icons.menu_open_rounded),
      ),
    );
  }
}

/// 紧凑窗口使用的底部导航栏，在常驻壳内保持静止并播放原生选中指示器动画。
class _CompactNavigationBar extends StatelessWidget {
  const _CompactNavigationBar({
    required this.currentDestination,
    this.onDestinationSelected,
  });

  final AppDestination currentDestination;
  final ValueChanged<AppDestination>? onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: NavigationBar(
        height: 60,
        selectedIndex: currentDestination.index,
        onDestinationSelected: (index) {
          final destination = AppDestination.values[index];
          if (destination == currentDestination) {
            return;
          }

          if (onDestinationSelected case final select?) {
            select(destination);
          } else {
            context.go(destination.path);
          }
        },
        destinations: [
          for (final destination in AppDestination.values)
            NavigationDestination(
              icon: Icon(destination.icon),
              selectedIcon: Icon(destination.selectedIcon),
              label: destination.label,
            ),
        ],
      ),
    );
  }
}

/// 桌面全局导航独占一列，页面切换与工作侧栏收放都不改变入口位置。
class _DesktopNavigationRail extends StatelessWidget {
  const _DesktopNavigationRail({
    required this.currentDestination,
    this.onDestinationSelected,
  });

  final ValueChanged<AppDestination>? onDestinationSelected;
  final AppDestination currentDestination;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 68,
      child: Material(
        color: theme.colorScheme.surfaceContainer,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  primary: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xs,
                          vertical: AppSpacing.lg,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            AppIdentity.displayName,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontSize: 19,
                              letterSpacing: 2,
                            ),
                          ),
                        ),
                      ),
                      for (final destination in AppDestination.values)
                        if (destination != AppDestination.settings &&
                            destination != AppDestination.sync)
                          _navigationItem(context, destination),
                    ],
                  ),
                ),
              ),
              _navigationItem(context, AppDestination.settings),
              _navigationItem(context, AppDestination.sync),
              const SizedBox(height: AppSpacing.sm),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navigationItem(BuildContext context, AppDestination destination) {
    final theme = Theme.of(context);
    final selected = destination == currentDestination;
    final color = selected
        ? theme.colorScheme.onSurface
        : theme.colorScheme.onSurfaceVariant;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: Tooltip(
        message: destination.label,
        child: Semantics(
          selected: selected,
          button: true,
          child: AppSelectableSurface(
            selected: selected,
            borderRadius: BorderRadius.circular(AppRadii.sm),
            child: InkWell(
              onTap: () {
                if (selected) return;
                if (onDestinationSelected case final select?) {
                  select(destination);
                } else {
                  context.go(destination.path);
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedSwitcher(
                      duration: AppAnimations.resolve(
                        context,
                        AppAnimations.quickTransition,
                      ),
                      switchInCurve: AppAnimations.standardCurve,
                      switchOutCurve: AppAnimations.standardCurve,
                      child: Icon(
                        selected ? destination.selectedIcon : destination.icon,
                        key: ValueKey(selected),
                        size: 22,
                        color: color,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        destination.label,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: color,
                          fontWeight: theme.appTypography.weight(
                            selected ? FontWeight.w600 : FontWeight.w400,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 宽屏侧栏辅助区保活槽位：按需懒挂载并在切走后保留会话/作品列表滚动与搜索状态。
class _KeepAliveAuxiliarySlot extends StatefulWidget {
  const _KeepAliveAuxiliarySlot({
    required this.activeDestination,
    required this.builders,
    required this.surfaceColor,
  });

  final AppDestination? activeDestination;
  final Map<AppDestination, WidgetBuilder> builders;
  final Color surfaceColor;

  @override
  State<_KeepAliveAuxiliarySlot> createState() =>
      _KeepAliveAuxiliarySlotState();
}

class _KeepAliveAuxiliarySlotState extends State<_KeepAliveAuxiliarySlot> {
  final Set<AppDestination> _builtDestinations = <AppDestination>{};

  void _remember() {
    final active = widget.activeDestination;
    if (active != null && widget.builders.containsKey(active)) {
      _builtDestinations.add(active);
    }
  }

  @override
  void initState() {
    super.initState();
    _remember();
  }

  @override
  void didUpdateWidget(_KeepAliveAuxiliarySlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    _remember();
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.activeDestination;
    final destinations = widget.builders.keys.toList(growable: false);
    final activeSlotIndex = active == null
        ? 0
        : destinations.indexOf(active) + 1;
    final resolvedIndex = activeSlotIndex < 0 ? 0 : activeSlotIndex;

    return AppSurfaceReveal(
      surfaceColor: widget.surfaceColor,
      revealKey: resolvedIndex == 0 ? null : active,
      slideOffsetY: 4,
      child: IndexedStack(
        index: resolvedIndex,
        children: [
          const SizedBox.shrink(),
          for (var i = 0; i < destinations.length; i++)
            ShellBranchSlot(
              active: resolvedIndex == i + 1,
              child: _builtDestinations.contains(destinations[i])
                  ? widget.builders[destinations[i]]!(context)
                  : const SizedBox.shrink(),
            ),
        ],
      ),
    );
  }
}
