import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'package:oh_my_llm/features/media/application/models/media_resource.dart';
import 'package:oh_my_llm/features/media/presentation/widgets/media_hero.dart';

/// 按 [MediaResource] 渲染图片：本地文件走 [Image.file]，远端走 [Image.network]。
///
/// 加载中/失败的可选呈现由调用方通过 [loading] 与 [errorBuilder] 注入；
/// 未注入时加载态显示细进度条，失败态交给 Image 默认行为。
/// 本地文件不在本组件内做 IO 预检，解码失败由 errorBuilder 呈现。
class MediaImageResourceView extends StatelessWidget {
  const MediaImageResourceView({
    super.key,
    required this.resource,
    this.fit,
    this.errorBuilder,
    this.loading,
    this.thumbnailPath,
  });

  final MediaResource resource;
  final BoxFit? fit;
  final ImageErrorWidgetBuilder? errorBuilder;

  /// 加载中占位；未提供时使用细进度条。
  final Widget? loading;

  /// 仅已解码的网格图片参与查看器转场。
  final String? thumbnailPath;

  @override
  Widget build(BuildContext context) {
    return switch (resource) {
      LocalMediaResource(:final uri) => Image.file(
        File.fromUri(uri),
        fit: fit,
        errorBuilder: errorBuilder,
        frameBuilder: _frameBuilder,
      ),
      NetworkMediaResource(:final uri, :final headers) => Image.network(
        uri.toString(),
        headers: headers,
        fit: fit,
        errorBuilder: errorBuilder,
        frameBuilder: _frameBuilder,
      ),
    };
  }

  Widget _frameBuilder(
    BuildContext context,
    Widget child,
    int? frame,
    bool wasSynchronouslyLoaded,
  ) {
    if (frame == null && !wasSynchronouslyLoaded) {
      return loading ??
          const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    final path = thumbnailPath;
    return path == null ? child : MediaThumbnailHero(path: path, child: child);
  }
}
