import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/navigation/app_destination.dart';
import 'package:oh_my_llm/core/constants/app_animations.dart';
import 'package:oh_my_llm/core/constants/app_breakpoints.dart';
import 'package:oh_my_llm/core/constants/app_identity.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/theme/app_ui_colors.dart';
import 'package:oh_my_llm/core/widgets/app_adaptive_actions.dart';
import 'package:oh_my_llm/core/widgets/app_entrance_transition.dart';

/// 外层常驻壳通过 InheritedWidget 向下传递壳层布局状态，仅窗口尺寸/断点变化时通知，
/// 顶层标签切换不触发已保活分支重建。
class _AppShellHostScope extends InheritedWidget {
  const _AppShellHostScope({
    required this.shellWidth,
    required this.isCompact,
    required this.spacious,
    this.onDestinationSelected,
    required super.child,
  });

  final double shellWidth;
  final bool isCompact;
  final bool spacious;
  final ValueChanged<AppDestination>? onDestinationSelected;

  static _AppShellHostScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_AppShellHostScope>();

  @override
  bool updateShouldNotify(_AppShellHostScope oldWidget) =>
      shellWidth != oldWidget.shellWidth ||
      isCompact != oldWidget.isCompact ||
      spacious != oldWidget.spacious;
}

/// 单个保活分支的活跃状态作用域，仅在自身切入/切出时通知该分支内的返回拦截器。
class _AppShellBranchActiveScope extends InheritedWidget {
  const _AppShellBranchActiveScope({
    required this.isActive,
    required super.child,
  });

  final bool isActive;

  static bool isActiveOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_AppShellBranchActiveScope>()
          ?.isActive ??
      true;

  @override
  bool updateShouldNotify(_AppShellBranchActiveScope oldWidget) =>
      isActive != oldWidget.isActive;
}

/// 对话页临时返回目标作用域，仅对话分支的返回拦截器依赖，变化时不触发页面重建。
class _AppShellBackScope extends InheritedWidget {
  const _AppShellBackScope({
    required this.chatReturnDestination,
    required this.onReturnFromChat,
    required super.child,
  });

  final AppDestination? chatReturnDestination;
  final VoidCallback onReturnFromChat;

  static _AppShellBackScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_AppShellBackScope>();

  @override
  bool updateShouldNotify(_AppShellBackScope oldWidget) =>
      chatReturnDestination != oldWidget.chatReturnDestination;
}

/// 顶层路由共享的常驻导航壳层。
///
/// 负责固定桌面侧栏与移动端底部导航栏，使顶层目的地切换时导航栏保持静止，
/// 并独立驱动选中高亮与宽屏保活辅助面板的平滑过渡，只让右侧/上方内容区执行转场。
class AppShellHost extends StatefulWidget {
  const AppShellHost({
    required this.currentDestination,
    required this.child,
    this.auxiliary,
    this.activeAuxiliaryDestination,
    this.auxiliaryBuilders = const {},
    this.onDestinationSelected,
    super.key,
  });

  final AppDestination currentDestination;
  final Widget child;
  final Widget? auxiliary;

  /// 当前宽屏侧栏应展示的保活辅助面板所属目的地；为 `null` 时隐藏辅助区但保留已访问面板。
  final AppDestination? activeAuxiliaryDestination;

  /// 各顶层目的地对应的宽屏辅助面板构造器，首次访问后按需保活。
  final Map<AppDestination, WidgetBuilder> auxiliaryBuilders;

  /// 顶层导航入口点击回调；未提供时回退到 `context.go(destination.path)`。
  final ValueChanged<AppDestination>? onDestinationSelected;

  /// 从其他顶层页面切入对话页。
  ///
  /// 在常驻保活壳内通过顶层分支跳转复用唯一 [ChatScreen]，避免在来源分支上
  /// 叠加第二份对话页；同时可选记住单次系统返回目标，使返回回到来源页原位。
  /// 脱离常驻壳独立挂载（如孤立路由测试）时回退为 `context.push`。
  static void openChat(
    BuildContext context, {
    String? location,
    AppDestination? returnDestination,
  }) {
    final targetLocation = location ?? AppDestination.chat.path;
    final hostState = context.findAncestorStateOfType<_AppShellHostState>();
    if (hostState != null) {
      hostState._openChat(
        location: targetLocation,
        returnDestination: returnDestination,
      );
      return;
    }
    unawaited(context.push(targetLocation));
  }

  @override
  State<AppShellHost> createState() => _AppShellHostState();
}

class _AppShellHostState extends State<AppShellHost> {
  AppDestination? _chatReturnDestination;

  @override
  void didUpdateWidget(AppShellHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentDestination == AppDestination.chat &&
        widget.currentDestination != AppDestination.chat &&
        _chatReturnDestination != null) {
      _chatReturnDestination = null;
    }
  }

  void _selectDestination(AppDestination destination) {
    if (_chatReturnDestination != null) {
      setState(() => _chatReturnDestination = null);
    }
    if (widget.onDestinationSelected case final select?) {
      select(destination);
    } else {
      context.go(destination.path);
    }
  }

  void _openChat({
    required String location,
    required AppDestination? returnDestination,
  }) {
    final resolvedReturn = returnDestination == AppDestination.chat
        ? null
        : returnDestination;
    if (_chatReturnDestination != resolvedReturn) {
      setState(() => _chatReturnDestination = resolvedReturn);
    }
    context.go(location);
  }

  void _returnFromChat() {
    final target = _chatReturnDestination;
    if (target == null) return;
    _selectDestination(target);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = AppBreakpoints.useCompactShell(constraints.maxWidth);
        final spacious =
            constraints.maxWidth >= AppBreakpoints.workspaceSidebarWidth &&
            constraints.maxHeight >= AppBreakpoints.workspaceSidebarHeight;
        final scopedChild = _AppShellBackScope(
          chatReturnDestination: _chatReturnDestination,
          onReturnFromChat: _returnFromChat,
          child: _AppShellHostScope(
            shellWidth: constraints.maxWidth,
            isCompact: isCompact,
            spacious: spacious,
            onDestinationSelected: _selectDestination,
            child: widget.child,
          ),
        );

        return Scaffold(
          bottomNavigationBar: isCompact
              ? _CompactNavigationBar(
                  currentDestination: widget.currentDestination,
                  onDestinationSelected: _selectDestination,
                )
              : null,
          body: Row(
            children: [
              if (!isCompact) ...[
                _DesktopNavigationRail(
                  currentDestination: widget.currentDestination,
                  spacious: spacious,
                  auxiliary: spacious ? widget.auxiliary : null,
                  activeAuxiliaryDestination: spacious
                      ? widget.activeAuxiliaryDestination
                      : null,
                  auxiliaryBuilders: spacious
                      ? widget.auxiliaryBuilders
                      : const {},
                  onDestinationSelected: _selectDestination,
                ),
                const VerticalDivider(width: 1),
              ],
              Expanded(child: scopedChild),
            ],
          ),
        );
      },
    );
  }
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
            _KeepAliveBranchSlot(active: i == currentIndex, child: children[i]),
        ],
      ),
    );
  }
}

class _KeepAliveBranchSlot extends StatelessWidget {
  const _KeepAliveBranchSlot({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return _AppShellBranchActiveScope(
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

/// 应用顶层页面共用的脚手架。
///
/// 在 [AppShellHost] 内仅渲染页面级顶栏、局部抽屉与返回拦截，把常驻侧栏与底栏
/// 交给外层壳持有；脱离外层壳独立挂载（如组件测试）时自动回退为自包含完整布局。
class AppShellScaffold extends StatelessWidget {
  const AppShellScaffold({
    required this.currentDestination,
    required this.title,
    required this.body,
    this.actions,
    this.adaptiveActions,
    this.endDrawer,
    this.endDrawerOnWide = false,
    this.hasLocalBackTarget = false,
    this.onLocalBack,
    super.key,
  }) : assert(!hasLocalBackTarget || onLocalBack != null);

  final AppDestination currentDestination;
  final String title;
  final Widget body;
  final List<Widget>? actions;

  /// 按壳层断点自动选择显示的响应式动作；与固定 [actions] 并存、追加在后。
  final AppAdaptiveActions? adaptiveActions;

  final Widget? endDrawer;

  /// 页面辅助内容在宽屏也通过右侧抽屉打开。
  final bool endDrawerOnWide;

  /// 是否存在需要优先于路由切换处理的页面本地返回目标（历史选择态、聊天
  /// 显式消息编辑事务）。普通 composer 草稿不属于本地返回目标，不拦返回。
  final bool hasLocalBackTarget;

  /// [hasLocalBackTarget] 为 true 时，系统返回应执行的本地清理回调。
  final VoidCallback? onLocalBack;

  /// 构建唯一的 App Shell 返回层级：系统返回先清本地目标；压栈子路由
  /// （如收藏夹内容页）pop 回上一级；顶层非对话目的地退回对话页；对话根
  /// 无本地目标时交系统退出。
  ///
  /// 用 PopScope 而非 WillPopScope/Navigator.willPop：Android 预测性返回
  /// 手势只认 PopScope 的 canPop/onPopInvokedWithResult 机制，旧 API 会被
  /// 系统忽略。canPop 只依赖 build 时的同步 UI 状态，不在回调里查询异步
  /// 条件后再决定是否放行路由 pop。
  @override
  Widget build(BuildContext context) {
    final host = _AppShellHostScope.maybeOf(context);
    return _ShellBackGuard(
      currentDestination: currentDestination,
      hasLocalBackTarget: hasLocalBackTarget,
      onLocalBack: onLocalBack,
      onReturnToChat: host?.onDestinationSelected == null
          ? null
          : () => host!.onDestinationSelected!(AppDestination.chat),
      child: _buildShellLayout(context, host),
    );
  }

  /// 构建自适应页面脚手架，并把路由切换交给 GoRouter。
  Widget _buildShellLayout(BuildContext context, _AppShellHostScope? host) {
    if (host != null) {
      return _buildHostedPage(
        shellWidth: host.shellWidth,
        isCompact: host.isCompact,
        spacious: host.spacious,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = AppBreakpoints.useCompactShell(constraints.maxWidth);
        final spacious =
            constraints.maxWidth >= AppBreakpoints.workspaceSidebarWidth &&
            constraints.maxHeight >= AppBreakpoints.workspaceSidebarHeight;
        final hasWorkspaceSidebar = _hasWorkspaceSidebar;
        final showEndDrawer = _shouldShowEndDrawer(
          isCompact: isCompact,
          spacious: spacious,
        );
        final appBar = _buildAppBar(
          shellWidth: constraints.maxWidth,
          showEndDrawer: showEndDrawer,
        );

        return Scaffold(
          appBar: spacious ? null : appBar,
          endDrawer: showEndDrawer ? endDrawer : null,
          // Android 边缘返回手势与抽屉右缘拖拽抢占同一块屏幕边缘：禁用
          // open drag，把右缘让回系统 Back。抽屉仍可由图标打开，由
          // barrier 点击或系统返回关闭。
          endDrawerEnableOpenDragGesture: false,
          bottomNavigationBar: isCompact
              ? _CompactNavigationBar(currentDestination: currentDestination)
              : null,
          body: Row(
            children: [
              if (!isCompact) ...[
                _DesktopNavigationRail(
                  currentDestination: currentDestination,
                  spacious: spacious,
                  auxiliary: spacious && hasWorkspaceSidebar ? endDrawer : null,
                ),
                const VerticalDivider(width: 1),
              ],
              Expanded(
                child: spacious
                    ? Column(
                        children: [
                          appBar,
                          Expanded(child: body),
                        ],
                      )
                    : body,
              ),
            ],
          ),
        );
      },
    );
  }

  bool get _hasWorkspaceSidebar =>
      currentDestination == AppDestination.chat ||
      currentDestination == AppDestination.agent;

  bool _shouldShowEndDrawer({
    required bool isCompact,
    required bool spacious,
  }) =>
      endDrawer != null &&
      (isCompact || (endDrawerOnWide && (!_hasWorkspaceSidebar || !spacious)));

  AppBar _buildAppBar({
    required double shellWidth,
    required bool showEndDrawer,
  }) => AppBar(
    title: Text(title),
    actions: [
      ...?actions,
      // 响应式动作跟随壳层断点切换紧凑/宽侧分支，排在固定动作之后。
      ...?adaptiveActions?.resolve(shellWidth),
      if (showEndDrawer) _buildDrawerButton(),
    ],
  );

  /// 在 [AppShellHost] 内仅构建内容页自身的顶栏、浮动抽屉与正文。
  Widget _buildHostedPage({
    required double shellWidth,
    required bool isCompact,
    required bool spacious,
  }) {
    final showEndDrawer = _shouldShowEndDrawer(
      isCompact: isCompact,
      spacious: spacious,
    );
    final appBar = _buildAppBar(
      shellWidth: shellWidth,
      showEndDrawer: showEndDrawer,
    );
    return Scaffold(
      appBar: appBar,
      endDrawer: showEndDrawer ? endDrawer : null,
      endDrawerEnableOpenDragGesture: false,
      body: body,
    );
  }
}

/// 隔离监听当前分支活跃状态的系统返回拦截器，避免切页时触发整个页面 Scaffold 重建。
class _ShellBackGuard extends StatelessWidget {
  const _ShellBackGuard({
    required this.currentDestination,
    required this.hasLocalBackTarget,
    required this.onLocalBack,
    required this.onReturnToChat,
    required this.child,
  });

  final AppDestination currentDestination;
  final bool hasLocalBackTarget;
  final VoidCallback? onLocalBack;
  final VoidCallback? onReturnToChat;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isActiveBranch = _AppShellBranchActiveScope.isActiveOf(context);
    final backScope = currentDestination == AppDestination.chat
        ? _AppShellBackScope.maybeOf(context)
        : null;
    final hasChatReturnTarget = backScope?.chatReturnDestination != null;
    final router = GoRouter.maybeOf(context);
    final canPop =
        !isActiveBranch ||
        (!hasLocalBackTarget &&
            ((currentDestination == AppDestination.chat &&
                    !hasChatReturnTarget) ||
                (router?.canPop() ?? false)));

    return PopScope<void>(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || !isActiveBranch) return;
        if (hasLocalBackTarget) {
          onLocalBack!.call();
          return;
        }
        if (currentDestination == AppDestination.chat && hasChatReturnTarget) {
          backScope!.onReturnFromChat();
          return;
        }
        if (currentDestination != AppDestination.chat) {
          if (onReturnToChat != null) {
            onReturnToChat!.call();
          } else {
            context.go(AppDestination.chat.path);
          }
        }
      },
      child: child,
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

/// 构建打开 endDrawer 的按钮；仅在当前布局提供抽屉时使用。
///
/// 用 Builder 就近取 ScaffoldState，避免依赖 body 内部的 context。
Widget _buildDrawerButton() {
  return Builder(
    builder: (context) {
      return IconButton(
        onPressed: Scaffold.of(context).openEndDrawer,
        tooltip: '打开侧边内容',
        icon: const Icon(Icons.view_sidebar_rounded),
      );
    },
  );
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

    final selectionColor = theme.uiColors.selection;
    final item = AnimatedContainer(
      duration: AppAnimations.quickTransition,
      curve: AppAnimations.standardCurve,
      decoration: BoxDecoration(
        // 同色零透明终点，避免从 Colors.transparent (纯黑) 插值时发灰闪暗。
        color: selected ? selectionColor : selectionColor.withValues(alpha: 0),
        borderRadius: BorderRadius.circular(AppRadii.sm),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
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
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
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

  @override
  Widget build(BuildContext context) {
    final active = widget.activeDestination;
    if (active != null && widget.builders.containsKey(active)) {
      _builtDestinations.add(active);
    }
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
            _KeepAliveBranchSlot(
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
