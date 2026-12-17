import 'dart:async';

import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';

/// [jump] 的参数是跳转后距目标剩余的有向视口数。未知距离由虚拟列表自行定位。
Future<void> scrollToTarget({
  required bool reduceMotion,
  required double? viewports,
  required FutureOr<void> Function(double remaining) jump,
  required Future<void> Function(Duration duration) animate,
}) async {
  if (reduceMotion) {
    await jump(0);
    return;
  }
  if (viewports != null && viewports.abs() > 3) {
    await jump(viewports.sign);
    viewports = viewports.sign;
  }
  await animate(AppAnimations.scrollDuration(viewports));
}
