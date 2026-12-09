import 'dart:io';

import 'package:oh_my_llm/core/http/http_response_writer.dart';
import 'package:oh_my_llm/features/media/data/http/dto/media_file_item_dto.dart';
import 'package:oh_my_llm/features/media/data/http/media_http_handler_base.dart';

/// 处理 `GET /api/media/list` 及 `GET /api/media/list/*` 请求的 Handler。
class MediaHttpHandler extends MediaHttpHandlerBase {
  MediaHttpHandler({required super.scanner})
    : super(urlPrefix: '/api/media/list');

  @override
  bool canHandle(HttpRequest request) =>
      request.method == 'GET' &&
      (request.uri.path == urlPrefix ||
          request.uri.path.startsWith('$urlPrefix/'));

  @override
  Future<void> handleSafe(HttpRequest request, String relativePath) async {
    final items = await scanner.scan(relativePath);

    await writeJsonOk(request.response, [
      for (final item in items) MediaFileItemDto.fromDomain(item).toJson(),
    ]);
  }
}
