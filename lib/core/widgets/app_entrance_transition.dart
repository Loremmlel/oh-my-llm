import 'package:material_ui/material_ui.dart';

import 'package:oh_my_llm/core/constants/app_animations.dart';

/// 轻量入场过渡：以淡入与轻微位移平滑呈现新出现的内容，
/// 同时首帧即保持完整布局尺寸与可点击区域，移除时立即卸载不滞留旧子树。
class AppEntranceTransition extends StatelessWidget {
  const AppEntranceTransition({
    required this.child,
    this.duration = AppAnimations.quickTransition,
    this.offset = const Offset(0, 6),
    this.beginScale = 1.0,
    super.key,
  });

  final Widget child;
  final Duration duration;
  final Offset offset;
  final double beginScale;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: duration,
      curve: AppAnimations.standardCurve,
      builder: (context, value, child) {
        Widget current = child!;
        if (beginScale != 1.0) {
          current = Transform.scale(
            scale: beginScale + (1 - beginScale) * value,
            child: current,
          );
        }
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
