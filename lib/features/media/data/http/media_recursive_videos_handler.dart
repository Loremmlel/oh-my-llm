import 'dart:io';

import 'package:oh_my_llm/core/http/http_response_writer.dart';
import 'package:oh_my_llm/features/media/data/http/media_http_handler_base.dart';

/// 处理 `GET /api/media/videos/recursive` 及 `GET /api/media/videos/recursive/*` 请求的 Handler。
class MediaRecursiveVideosHandler extends MediaHttpHandlerBase {
  MediaRecursiveVideosHandler({required super.scanner})
    : super(urlPrefix: '/api/media/videos/recursive');

  @override
  bool canHandle(HttpRequest request) =>
      request.method == 'GET' &&
      (request.uri.path == urlPrefix ||
          request.uri.path.startsWith('$urlPrefix/'));

  @override
  Future<void> handleSafe(HttpRequest request, String relativePath) async {
    final videos = await scanner.scanRecursiveVideos(relativePath);

    await writeJsonOk(request.response, videos.map((v) => v.toJson()).toList());
  }
}
