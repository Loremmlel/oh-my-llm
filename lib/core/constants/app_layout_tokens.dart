import 'package:flutter/widgets.dart';

final class AppSpacing {
  const AppSpacing._();
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
}

final class AppRadii {
  const AppRadii._();
  static const double tag = 6;
  static const double sm = 8;
  static const double md = 12;
  static const double dialog = 16;
}

final class AppContentWidths {
  const AppContentWidths._();
  static const double shortField = 320;
  static const double readable = 720;
  static const double chatReading = 900;
  static const double workspaceSidebar = 280;
  static const double form = 900;
  static const double wide = 1200;
  static const double navigationDrawer = 304;
  static const double chatDrawer = 440;
}

final class AppInteractionSizes {
  const AppInteractionSizes._();
  static const double minimumHitTarget = 48;
  static const double compactVisualControl = 32;
  static const double standardVisualControl = 40;
}

/// 应用统一的 UI 动画时长与曲线。
///
/// 仅收纳跨组件复用的同语义动画参数；防抖/节流等业务间隔
/// 由各 controller 自行命名，不在此处统一。
final class AppAnimations {
  const AppAnimations._();

  /// 快速 UI 过渡：配色高亮、图标旋转、选中态、按钮显隐等。
  static const Duration quickTransition = Duration(milliseconds: 167);

  /// 局部内容切换：面板展开/收起、工具栏模式切换、分段视图切换等。
  static const Duration panelTransition = Duration(milliseconds: 220);

  /// 通知、浮动按钮和媒体控件进入与退出。
  static const Duration overlayEnter = Duration(milliseconds: 250);
  static const Duration overlayExit = Duration(milliseconds: 150);

  /// 舒缓收尾的标准减速曲线，用于进入、展开与位置过渡。
  static const Curve standardCurve = Curves.easeOutCubic;

  /// 对称平滑曲线，用于尺寸变化与交叉过渡。
  static const Curve emphasizedCurve = Curves.easeInOutCubic;

  /// 浮层和独立元素加速离场，可逆的空间开合仍用对称曲线。
  static const Curve exitCurve = Curves.easeInCubic;

  /// 仅用于支持零时长的动效。程序滚动应单独选择即时定位。
  static Duration resolve(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;

  /// 弹出菜单正反向共用路由时长，退出时进度从 1 降到 0。
  static AnimationStyle menuStyle(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: panelTransition,
          curve: standardCurve,
          reverseCurve: FlippedCurve(exitCurve),
        );

  /// 距离以视口为单位，虚拟列表无法测量目标位置时保留原有滚动节奏。
  static Duration scrollDuration([double? viewports]) {
    if (viewports == null) return const Duration(milliseconds: 240);
    final milliseconds = (200 + 60 * viewports.abs()).clamp(200, 450);
    return Duration(milliseconds: milliseconds.round());
  }
}

/// 按布局职责定义的响应式断点。
///
/// 每个 token 只描述一种布局切换；判定统一为「小于断点走紧凑/单栏/近全宽分支，
/// 大于等于断点走宽侧/双栏/比例限宽分支」，等号永远属于宽侧。
/// 不要在调用处改写比较方向，也不要再引入 `compact`/`isCompact` 兼容别名。
final class AppBreakpoints {
  const AppBreakpoints._();

  /// 应用壳导航断点，接收窗口级宽度（顶层可用宽度）。
  ///
  /// 控制底部导航与侧向导航之间的切换；常驻辅助内容另受工作区尺寸约束。
  /// `width >= 720` 进入宽侧导航，等号属宽侧。
  static const double shellNavigation = 720.0;

  /// 常驻工作区侧栏需要给正文与历史列表同时保留可用空间。
  static const double workspaceSidebarWidth = 1100.0;
  static const double workspaceSidebarHeight = 640.0;

  /// 通用内容区主从布局默认双栏阈值，接收父组件分配宽度。
  ///
  /// 作为 [AdaptiveMasterDetailLayout] 的默认 `breakpoint` 使用，等号属宽侧
  /// （`width >= 840` 开始 master/detail 双栏）。调用方可注入自定义值。
  static const double contentMasterDetail = 840.0;

  /// 两个 Chat 主从选择对话框（检查点、消息过滤）的双栏阈值，接收父约束。
  ///
  /// `width >= 760` 开始 master/detail，等号属宽侧。
  static const double dialogMasterDetail = 760.0;

  /// Chat composer 操作行紧凑/完整阈值，接收 composer 父约束宽度。
  ///
  /// `width >= 680` 显示完整操作行（思考/重试/固定顺序/过滤），等号属宽侧。
  static const double formActions = 680.0;

  /// 两个 Settings 多面板表单（预设 Prompt、固定顺序提示词）的双栏阈值，
  /// 接收表单父约束宽度。`width >= 900` 开始 master/detail，等号属宽侧。
  static const double formMasterDetail = 900.0;

  /// 消息阅读区窄边距/标准边距阈值，接收消息父约束宽度。
  ///
  /// `width >= 600` 使用标准边距和阅读限宽，等号属宽侧。
  static const double messageBubble = 600.0;

  static bool useCompactShell(double availableWidth) =>
      availableWidth < shellNavigation;

  static bool useCompactFormActions(double availableWidth) =>
      availableWidth < formActions;

  static bool useFullWidthMessageBubble(double availableWidth) =>
      availableWidth < messageBubble;

  static bool isCompactShell(BuildContext context) =>
      useCompactShell(MediaQuery.sizeOf(context).width);
}
