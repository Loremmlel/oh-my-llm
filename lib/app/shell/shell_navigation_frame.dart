import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/navigation/app_destination.dart';
import 'package:oh_my_llm/app/shell/app_shell_branch.dart';
import 'package:oh_my_llm/core/constants/app_constants.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_entrance_transition.dart';
import 'package:oh_my_llm/core/widgets/app_selectable_surface.dart';

import 'package:oh_my_llm/features/agent/presentation/agent_navigation_drawer.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/sidebar/chat_navigation_drawer.dart';

final workspaceSidebarBuilders = <AppDestination, WidgetBuilder>{
  AppDestination.chat: (_) => const ChatWorkspaceSidebar(),
  AppDestination.agent: (_) => const AgentNavigationDrawer(),
};

class ShellNavigationFrame extends StatelessWidget {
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
  Widget build(BuildContext context) => Scaffold(
    appBar: appBar,
    endDrawer: endDrawer,
    endDrawerEnableOpenDragGesture: false,
    bottomNavigationBar: compact
        ? _CompactNavigationBar(
            currentDestination: destination,
            onDestinationSelected: onSelected,
          )
        : null,
    body: Row(
      children: [
        if (!compact) ...[
          _DesktopNavigationRail(
            currentDestination: destination,
            spacious: spacious,
            auxiliary: spacious ? auxiliary : null,
            activeAuxiliaryDestination: spacious
                ? activeAuxiliaryDestination
                : null,
            auxiliaryBuilders: spacious ? auxiliaryBuilders : const {},
            onDestinationSelected: onSelected,
          ),
          const VerticalDivider(width: 1),
        ],
        Expanded(child: body),
      ],
    ),
  );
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

/// 供 [AppShellHost] 与独立 [AppShellScaffold] 在桌面端使用的导航栏。
class _DesktopNavigationRail extends StatelessWidget {
  const _DesktopNavigationRail({
    required this.currentDestination,
    required this.spacious,
    this.auxiliary,
    this.activeAuxiliaryDestination,
    this.auxiliaryBuilders = const {},
    this.onDestinationSelected,
  });

  final Widget? auxiliary;
  final AppDestination? activeAuxiliaryDestination;
  final Map<AppDestination, WidgetBuilder> auxiliaryBuilders;
  final ValueChanged<AppDestination>? onDestinationSelected;
  final bool spacious;
  final AppDestination currentDestination;

  /// 构建侧边导航栏，并在入口变化时跳转到对应页面。
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final primaryItems = [
      for (final destination in AppDestination.values.where(
        (destination) =>
            destination != AppDestination.settings &&
            destination != AppDestination.sync,
      ))
        _navigationItem(context, destination),
    ];

    return SizedBox(
      width: spacious ? AppContentWidths.workspaceSidebar : 68,
      child: Material(
        color: theme.colorScheme.surfaceContainer,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (spacious)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      AppIdentity.displayName,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 28,
                        letterSpacing: 2,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: Text(
                        AppIdentity.latinName,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (spacious)
              ...primaryItems
            else
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: Column(children: primaryItems),
                ),
              ),
            if (spacious) ...[
              const SizedBox(height: AppSpacing.sm),
              Expanded(
                child: auxiliaryBuilders.isNotEmpty
                    ? _KeepAliveAuxiliarySlot(
                        activeDestination: activeAuxiliaryDestination,
                        builders: auxiliaryBuilders,
                        surfaceColor: theme.colorScheme.surfaceContainer,
                      )
                    : AppSurfaceReveal(
                        surfaceColor: theme.colorScheme.surfaceContainer,
                        revealKey: auxiliary != null
                            ? currentDestination
                            : null,
                        slideOffsetY: 4,
                        child: auxiliary ?? const SizedBox.shrink(),
                      ),
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
            for (final destination in const [
              AppDestination.settings,
              AppDestination.sync,
            ])
              _navigationItem(context, destination),
            const SizedBox(height: AppSpacing.sm),
          ],
        ),
      ),
    );
  }

  Widget _navigationItem(BuildContext context, AppDestination destination) {
    final theme = Theme.of(context);
    final selected = destination == currentDestination;
    final iconWidget = AnimatedSwitcher(
      duration: AppAnimations.quickTransition,
      switchInCurve: AppAnimations.standardCurve,
      switchOutCurve: Curves.easeInCubic,
      child: Icon(
        selected ? destination.selectedIcon : destination.icon,
        key: ValueKey(selected),
        size: 22,
        color: selected
            ? theme.colorScheme.onSurface
            : theme.colorScheme.onSurfaceVariant,
      ),
    );

    final item = AppSelectableSurface(
      selected: selected,
      borderRadius: BorderRadius.circular(AppRadii.sm),
      child: ListTile(
        dense: true,
        minTileHeight: 48,
        contentPadding: spacious ? null : EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.sm),
        ),
        selected: selected,
        selectedTileColor: Colors.transparent,
        leading: spacious ? iconWidget : null,
        title: spacious
            ? AnimatedDefaultTextStyle(
                duration: AppAnimations.quickTransition,
                curve: AppAnimations.standardCurve,
                style: (theme.textTheme.bodyMedium ?? const TextStyle())
                    .copyWith(
                      color: theme.colorScheme.onSurface,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                child: Text(destination.label),
              )
            : iconWidget,
        onTap: () {
          if (selected) return;
          if (onDestinationSelected case final select?) {
            select(destination);
          } else {
            context.go(destination.path);
          }
        },
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 2,
      ),
      child: spacious ? item : Tooltip(message: destination.label, child: item),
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
