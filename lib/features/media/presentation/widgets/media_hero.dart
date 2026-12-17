import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';

/// 只让已解码的缩略图参与转场。路径与媒体库一致，文件名相同也不会串图。
class MediaThumbnailHero extends StatelessWidget {
  const MediaThumbnailHero({
    required this.path,
    required this.child,
    super.key,
  });

  final String path;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return Hero(
      tag: _MediaTag(path),
      createRectTween: _mediaRect,
      flightShuttleBuilder: (context, animation, direction, from, to) {
        return Flow(delegate: _ThumbnailFit(animation), children: [child]);
      },
      child: child,
    );
  }
}

/// 网格按 cover 裁切，查看器按 contain 留边。只缩放同一张缩略图，
/// 不让横图、竖图在起飞时突然改变裁切，也不重新请求或解码原图。
class _ThumbnailFit extends FlowDelegate {
  _ThumbnailFit(this.animation) : super(repaint: animation);

  final Animation<double> animation;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      const BoxConstraints();

  @override
  void paintChildren(FlowPaintingContext context) {
    final image = context.getChildSize(0)!;
    if (image.isEmpty) return;
    final bounds = context.size;
    final x = bounds.width / image.width;
    final y = bounds.height / image.height;
    final scale = math.max(x, y) - (x - y).abs() * animation.value;
    final origin =
        bounds.center(Offset.zero) - image.center(Offset.zero) * scale;
    context.paintChild(
      0,
      transform: Matrix4.translationValues(origin.dx, origin.dy, 0)
        ..scaleByDouble(scale, scale, 1, 1),
    );
  }

  @override
  bool shouldRepaint(_ThumbnailFit oldDelegate) =>
      animation != oldDelegate.animation;
}

/// 只把查看器的可视区域作为终点。原图、手势和播放器留在原树中继续初始化，
/// 不随 Hero 占位而卸载，也不会在 Overlay 中再创建一个播放器。
class MediaViewerHero extends StatelessWidget {
  const MediaViewerHero({required this.path, super.key});

  final String path;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return const SizedBox.shrink();
    return IgnorePointer(
      child: Hero(
        tag: _MediaTag(path),
        curve: AppAnimations.standardCurve,
        createRectTween: _mediaRect,
        placeholderBuilder: (_, _, _) => const ColoredBox(color: Colors.black),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _MediaTag extends ValueKey<String> {
  const _MediaTag(super.value);
}

RectTween _mediaRect(Rect? begin, Rect? end) =>
    RectTween(begin: begin, end: end);
