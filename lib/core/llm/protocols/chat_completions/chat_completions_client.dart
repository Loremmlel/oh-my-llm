import 'dart:convert';

import 'package:oh_my_llm/core/http/llm_http_stream_transport.dart';
import 'package:oh_my_llm/core/llm/llm_api_protocol.dart';
import 'package:oh_my_llm/core/llm/llm_call_control.dart';
import 'package:oh_my_llm/core/llm/llm_client.dart';
import 'package:oh_my_llm/core/llm/llm_endpoint_resolver.dart';
import 'package:oh_my_llm/core/llm/llm_event.dart';
import 'package:oh_my_llm/core/llm/llm_request.dart';
import 'package:oh_my_llm/core/llm/protocols/chat_completions/chat_completions_parser.dart';
import 'package:oh_my_llm/core/llm/protocols/llm_input_encoder.dart';
import 'package:oh_my_llm/core/llm/protocols/llm_response_accumulator.dart';

/// 官方 Chat Completions 协议客户端。
///
/// 请求目标携带原始 API URL，本客户端在发送前解析最终生成端点，并负责协议
/// 编码与解析：固定请求头与请求体形状，经共享
/// [LlmHttpStreamTransport] 发送与解码 SSE，再由 [ChatCompletionsParser]
/// 转换为协议中立增量。不包含任何厂商 host 匹配或请求补丁。
class ChatCompletionsClient extends LlmClient {
  ChatCompletionsClient({required this._transport});

  final LlmHttpStreamTransport _transport;

  static const _baseHeaders = <String, String>{
    'Content-Type': 'application/json',
    'Accept': 'text/event-stream',
  };

  /// 空响应诊断缓冲的原始 SSE 行数上限：只保留尾部，防止超长流撑爆内存。
  static const _maxRawSseLines = 200;

  @override
  Stream<LlmEvent> generate(LlmRequest request, LlmCallControl control) async* {
    if (request.target.protocol != LlmApiProtocol.chatCompletions) {
      throw LlmException(
        '协议不匹配：ChatCompletions 客户端只能处理 chatCompletions 协议请求',
        protocol: request.target.protocol,
      );
    }

    final uri = _resolveEndpoint(request);
    final startedAt = DateTime.now();
    var includeUsage = true;
    while (true) {
      control.throwIfCancelled();
      final payload = <String, Object>{
        'model': request.target.model,
        'stream': true,
        if (includeUsage) 'stream_options': {'include_usage': true},
        ...encodeLlmInput(request, uri),
        ...encodeLlmTools(request),
        ...encodeLlmOptions(request),
        // 只在模型支持 reasoning 且当前会话启用时发送，其余情况省略。
        if (request.options.reasoningEffort case final effort?)
          'reasoning_effort': effort.apiValue,
      };

      // 每次请求独立的 parser：参数的跨 chunk 状态不跨请求复用。
      final parser = ChatCompletionsParser(
        protocol: request.target.protocol,
        uri: uri,
      );
      final rawSseData = <String>[];
      final accumulated = LlmResponseAccumulator();

      try {
        await for (final event in _transport.streamEvents(
          uri: uri,
          headers: {
            ..._baseHeaders,
            'Authorization': 'Bearer ${request.target.apiKey}',
          },
          body: jsonEncode(payload),
          idleTimeout: request.options.streamIdleTimeout,
          responseHeaderTimeout: request.options.responseHeaderTimeout,
          control: control,
          requestId: control.requestId,
          attempt: includeUsage ? 1 : 2,
          logRawResponse: !request.hasNativeContext && !request.hasImages,
        )) {
          if (!request.hasNativeContext && !request.hasImages) {
            rawSseData.add(event.rawData);
          }
          // 诊断缓冲只保留尾部，超出的行直接丢弃。
          if (rawSseData.length > _maxRawSseLines) {
            rawSseData.removeRange(0, rawSseData.length - _maxRawSseLines);
          }
          final parsed = parser.parse(event);
          yield* Stream.fromIterable(parser.takeToolDeltas());
          final chunk = parsed.chunk;
          if (chunk != null) {
            accumulated.add(chunk);
            yield chunk;
          }
          if (parsed.isDone) {
            // [DONE]：正常流结束，停止消费。
            break;
          }
        }
      } on LlmHttpTransportException catch (error) {
        final responseBody = error.responseBody?.toLowerCase() ?? '';
        if (includeUsage &&
            (error.statusCode == 400 || error.statusCode == 422) &&
            (responseBody.contains('stream_options') ||
                responseBody.contains('include_usage'))) {
          includeUsage = false;
          continue;
        }
        // 传输层异常统一转换为业务异常，保留协议/URI/状态码与原始 cause。
        throw LlmException(
          error.message,
          kind: error.kind,
          protocol: request.target.protocol,
          uri: uri,
          statusCode: error.statusCode,
          responseBody: error.responseBody,
          cause: error.cause,
          causeStackTrace: error.causeStackTrace,
        );
      }

      final calls = parser.finishToolCalls();
      final textResult = accumulated.finish();
      final native = <String, Object?>{
        'role': 'assistant',
        'content': textResult.content,
        if (textResult.reasoningContent.isNotEmpty)
          'reasoning_content': textResult.reasoningContent,
        if (calls.isNotEmpty)
          'tool_calls': [
            for (final call in calls)
              {
                'id': call.callId,
                'type': 'function',
                'function': {
                  'name': call.name,
                  'arguments': call.argumentsJson,
                },
              },
          ],
      };
      final result = accumulated.finish(
        diagnosticBody: request.hasNativeContext || rawSseData.isEmpty
            ? null
            : rawSseData.join('\n'),
        requestId: control.requestId,
        request: request,
        endpoint: uri,
        nativeItems: [native],
        toolCalls: calls,
        stopKind: calls.isEmpty ? null : LlmStopKind.toolCalls,
      );
      _transport.recordCompletion(
        requestId: control.requestId,
        protocol: request.target.protocol.name,
        model: request.target.model,
        stopKind: result.stopKind.name,
        toolCallCount: result.toolCalls.length,
        elapsed: DateTime.now().difference(startedAt),
        usage: result.usage,
      );
      yield LlmCompleted(result);

      break;
    }
  }

  /// 在真正发送 HTTP 前把原始服务商 URL 解析为 Chat Completions 端点。
  Uri _resolveEndpoint(LlmRequest request) {
    try {
      return const LlmEndpointResolver().resolveGenerationEndpoint(
        rawUrl: request.target.endpoint,
        protocol: LlmApiProtocol.chatCompletions,
      );
    } on LlmEndpointResolverException catch (error, stack) {
      throw LlmException(
        error.message,
        kind: LlmFailureKind.invalidRequest,
        protocol: request.target.protocol,
        cause: error,
        causeStackTrace: stack,
      );
    }
  }
}
