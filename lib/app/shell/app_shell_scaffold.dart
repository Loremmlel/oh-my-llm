import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/navigation/app_destination.dart';
import 'package:oh_my_llm/app/shell/app_shell_branch.dart';
import 'package:oh_my_llm/app/shell/shell_navigation_frame.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_adaptive_actions.dart';

export 'package:oh_my_llm/app/shell/app_shell_branch.dart'
    show AppStatefulBranchContainer;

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

        return ShellNavigationFrame(
          destination: widget.currentDestination,
          compact: isCompact,
          spacious: spacious,
          auxiliary: widget.auxiliary,
          activeAuxiliaryDestination: widget.activeAuxiliaryDestination,
          auxiliaryBuilders: widget.auxiliaryBuilders,
          onSelected: _selectDestination,
          body: scopedChild,
        );
      },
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
          spacious: spacious,
        );

        return ShellNavigationFrame(
          destination: currentDestination,
          compact: isCompact,
          spacious: spacious,
          appBar: spacious ? null : appBar,
          endDrawer: showEndDrawer ? endDrawer : null,
          auxiliary: hasWorkspaceSidebar ? endDrawer : null,
          body: spacious
              ? Column(
                  children: [
                    appBar,
                    Expanded(child: body),
                  ],
                )
              : body,
        );
      },
    );
  }

  bool get _hasWorkspaceSidebar =>
      workspaceSidebarBuilders.containsKey(currentDestination);

  bool _shouldShowEndDrawer({
    required bool isCompact,
    required bool spacious,
  }) =>
      endDrawer != null &&
      (isCompact || (endDrawerOnWide && (!_hasWorkspaceSidebar || !spacious)));

  AppBar _buildAppBar({
    required double shellWidth,
    required bool showEndDrawer,
    required bool spacious,
  }) => AppBar(
    leading: spacious && _hasWorkspaceSidebar && endDrawer != null
        ? const WorkspaceSidebarButton()
        : null,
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
      spacious: spacious,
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
    final isActiveBranch = ShellBranchActiveScope.isActiveOf(context);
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
