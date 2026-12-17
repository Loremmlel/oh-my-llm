import 'package:material_ui/material_ui.dart';

import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';

/// 退出时沿用最后一次可见的内容，避免错误清空、记录移除后读取失效数据。
abstract class _VisibilityTransition extends StatefulWidget {
  const _VisibilityTransition({
    required this.visible,
    required this.builder,
    super.key,
  });

  final bool visible;
  final WidgetBuilder builder;

  @override
  State<_VisibilityTransition> createState() => _VisibilityTransitionState();
}

/// 小控件显隐，退出期间保持原布局，结束后卸载。
class AppPresence extends _VisibilityTransition {
  const AppPresence({
    required super.visible,
    required super.builder,
    this.offset = const Offset(0, 6),
    super.key,
  });

  final Offset offset;
}

/// 仅在展开、收起时改变可见高度，展开后直接跟随内容尺寸。
class AppExpandTransition extends _VisibilityTransition {
  const AppExpandTransition({
    required super.visible,
    required super.builder,
    super.key,
  });
}

class _VisibilityTransitionState extends State<_VisibilityTransition>
    with SingleTickerProviderStateMixin {
  // 消息和列表项中的错误、复选框大多不会显示，首次出现时才分配 ticker。
  AnimationController? _controller;
  Widget? _content;
  bool _reduceMotion = false;

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && _content != null) {
      setState(() => _content = null);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_controller == null && widget.visible) {
      // 已经展开的执行记录在列表重新挂载时保持完整高度。
      _update(initial: true);
    } else if (_reduceMotion) {
      _controller?.value = widget.visible ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(covariant _VisibilityTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible != oldWidget.visible) _update();
  }

  void _update({bool initial = false}) {
    final presence = widget is AppPresence;
    final controller = _controller ??= (AnimationController(
      vsync: this,
      duration: presence
          ? AppAnimations.overlayEnter
          : AppAnimations.panelTransition,
      reverseDuration: presence
          ? AppAnimations.overlayExit
          : AppAnimations.panelTransition,
    )..addStatusListener(_handleStatus));
    if (_reduceMotion || (initial && !presence)) {
      controller.value = widget.visible ? 1 : 0;
    } else if (widget.visible) {
      controller.animateTo(
        1,
        curve: presence
            ? AppAnimations.standardCurve
            : AppAnimations.emphasizedCurve,
      );
    } else {
      controller.animateBack(
        0,
        curve: presence
            ? AppAnimations.exitCurve
            : AppAnimations.emphasizedCurve,
      );
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.visible) _content = widget.builder(context);
    if (_content == null) return const SizedBox.shrink();
    final controller = _controller!;
    final hidden = !widget.visible;
    final child = IgnorePointer(
      ignoring: hidden,
      child: ExcludeFocus(
        excluding: hidden,
        child: ExcludeSemantics(excluding: hidden, child: _content),
      ),
    );
    if (widget case AppPresence(:final offset)) {
      return FadeTransition(
        opacity: controller,
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, child) => Transform.translate(
            offset: offset * (1 - controller.value),
            child: child,
          ),
          child: child,
        ),
      );
    }
    return SizeTransition(
      alignment: Alignment.topCenter,
      sizeFactor: controller,
      child: child,
    );
  }
}

/// 轻量入场过渡：以淡入与轻微位移平滑呈现新出现的内容，
/// 同时首帧即保持完整布局尺寸与可点击区域，移除时立即卸载不滞留旧子树。
class AppEntranceTransition extends StatelessWidget {
  const AppEntranceTransition({
    required this.child,
    this.duration = AppAnimations.quickTransition,
    this.offset = const Offset(0, 6),
    super.key,
  });

  final Widget child;
  final Duration duration;
  final Offset offset;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: duration,
      curve: AppAnimations.standardCurve,
      builder: (context, value, child) {
        Widget current = child!;
        if (offset != Offset.zero) {
          current = Transform.translate(
            offset: Offset(offset.dx * (1 - value), offset.dy * (1 - value)),
            child: current,
          );
        }
        return Opacity(opacity: value, child: current);
      },
      child: child,
    );
  }
}

/// 零 `saveLayer` 的底色遮罩揭示过渡：通过同色半透明遮罩淡出与轻微位移落位，
/// 等价实现内容从纯色背景淡入，避免整页 `FadeTransition` 离屏合成卡顿与背景闪动。
///
/// `child` 始终位于固定子树槽位并包裹 [RepaintBoundary]；动画期间只平移缓存图层
/// 并绘制单层纯色四边形，动画结束后保持树形稳定不卸载子状态，零额外绘制开销。
class AppSurfaceScrimTransition extends StatelessWidget {
  const AppSurfaceScrimTransition({
    required this.animation,
    required this.surfaceColor,
    required this.child,
    this.curve = AppAnimations.standardCurve,
    this.slideOffsetY = 6.0,
    super.key,
  });

  final Animation<double> animation;
  final Color surfaceColor;
  final Curve curve;
  final double slideOffsetY;
  final Widget child;

  double _progress(bool disableAnimations) {
    if (disableAnimations || animation.value >= 1.0) return 1.0;
    if (animation.value <= 0.0) return 0.0;
    return curve.transform(animation.value);
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: animation,
      child: RepaintBoundary(child: child),
      builder: (context, content) {
        final t = _progress(disableAnimations);
        final opacity = (1.0 - t).clamp(0.0, 1.0);
        final isAnimating = opacity > 0.0;
        return Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(
              child: isAnimating
                  ? ColoredBox(color: surfaceColor)
                  : const SizedBox.shrink(),
            ),
            Transform.translate(
              offset: Offset(0, slideOffsetY * (1.0 - t)),
              child: content,
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: isAnimating
                    ? ColoredBox(color: surfaceColor.withValues(alpha: opacity))
                    : const SizedBox.shrink(),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 当 [revealKey] 变化时触发一次零 `saveLayer` 的底色遮罩揭示动画。
///
/// 相比 `AnimatedSwitcher`，旧子树立即卸载不产生重影，也不会在初始挂载时
/// 与外层路由动画叠跑；当 [revealKey] 变为 `null` 时静默清空。
class AppSurfaceReveal extends StatefulWidget {
  const AppSurfaceReveal({
    required this.child,
    required this.surfaceColor,
    required this.revealKey,
    this.duration = AppAnimations.quickTransition,
    this.slideOffsetY = 6.0,
    this.animateOnMount = false,
    super.key,
  });

  final Widget child;
  final Color surfaceColor;
  final Object? revealKey;
  final Duration duration;
  final double slideOffsetY;
  final bool animateOnMount;

  @override
  State<AppSurfaceReveal> createState() => _AppSurfaceRevealState();
}

class _AppSurfaceRevealState extends State<AppSurfaceReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: widget.animateOnMount && widget.revealKey != null ? 0.0 : 1.0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    if (widget.animateOnMount && widget.revealKey != null) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1.0;
      } else {
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void didUpdateWidget(covariant AppSurfaceReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (oldWidget.revealKey != widget.revealKey) {
      if (widget.revealKey == null || MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1.0;
      } else {
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppSurfaceScrimTransition(
      animation: _controller,
      surfaceColor: widget.surfaceColor,
      slideOffsetY: widget.slideOffsetY,
      child: widget.child,
    );
  }
}

/// 小块内容的尺寸过渡。零时长会让 RenderAnimatedSize 在布局中同步请求重新布局。
class AppAnimatedSize extends StatefulWidget {
  const AppAnimatedSize({
    required this.child,
    this.duration = AppAnimations.panelTransition,
    this.alignment = Alignment.topCenter,
    super.key,
  });

  final Widget child;
  final Duration duration;
  final Alignment alignment;

  @override
  State<AppAnimatedSize> createState() => _AppAnimatedSizeState();
}

class _AppAnimatedSizeState extends State<AppAnimatedSize> {
  // 增减动画包装层时保留输入焦点、选区和编辑状态。
  final _contentKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final content = KeyedSubtree(key: _contentKey, child: widget.child);
    final duration = AppAnimations.resolve(context, widget.duration);
    if (duration == Duration.zero) return content;
    return AnimatedSize(
      duration: duration,
      curve: AppAnimations.emphasizedCurve,
      alignment: widget.alignment,
      child: content,
    );
  }
}
