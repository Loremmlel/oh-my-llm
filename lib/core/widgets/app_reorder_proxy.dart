import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';

/// 拖动时沿用列表的抬升进度，减少动效时直接显示拖起样式。
Widget appReorderProxy(Widget child, int index, Animation<double> animation) {
  return AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final progress = MediaQuery.disableAnimationsOf(context)
          ? 1.0
          : animation.value;
      return Material(
        elevation: 4 * progress,
        animationDuration: Duration.zero,
        shadowColor: Colors.black38,
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadii.sm),
        child: child,
      );
    },
  );
}
