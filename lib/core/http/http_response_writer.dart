import 'dart:convert';
import 'dart:io';

/// 写入 JSON 错误响应，统一设置 CORS 头。
///
/// [statusCode] HTTP 状态码。
/// [message] 错误消息（写入 `{"error": message}`）。
Future<void> writeJsonError(
  HttpResponse response,
  int statusCode,
  String message,
) => _writeJson(response, statusCode, {'error': message});

Future<void> writeJsonOk(HttpResponse response, Object value) =>
    _writeJson(response, HttpStatus.ok, value);

Future<void> _writeJson(
  HttpResponse response,
  int statusCode,
  Object value,
) async {
  response
    ..statusCode = statusCode
    ..headers.contentType = ContentType.json
    ..headers.set('Access-Control-Allow-Origin', '*')
    ..write(jsonEncode(value));
  await response.close();
}
