import 'dart:collection';
import 'dart:convert';

import 'package:oh_my_llm/core/http/llm_headers.dart';
import 'package:oh_my_llm/core/http/llm_http_stream_transport.dart';
import 'package:oh_my_llm/core/llm/llm_api_protocol.dart';
import 'package:oh_my_llm/core/llm/llm_call_control.dart';
import 'package:oh_my_llm/core/llm/llm_client.dart';
import 'package:oh_my_llm/core/llm/llm_endpoint_resolver.dart';
import 'package:oh_my_llm/core/llm/llm_event.dart';
import 'package:oh_my_llm/core/llm/llm_request.dart';
import 'package:oh_my_llm/core/llm/protocols/llm_response_accumulator.dart';
import 'package:oh_my_llm/core/llm/protocols/streaming_protocol_parser.dart';

abstract class StreamingProtocolClient extends LlmClient {
  StreamingProtocolClient({required this.transport, required this.protocol});
  final LlmHttpStreamTransport transport;
  final LlmApiProtocol protocol;
  StreamingProtocolParser createParser(Uri uri);
  Map<String, Object> buildPayload(LlmRequest request, Uri uri, int attempt);
  bool retryWithoutUsage(LlmHttpTransportException error) => false;

  @override
  Stream<LlmEvent> generate(LlmRequest request, LlmCallControl control) async* {
    if (request.target.protocol != protocol) {
      throw LlmException(
        '协议不匹配：客户端只能处理 ${protocol.name} 协议请求',
        protocol: request.target.protocol,
      );
    }
    final Uri uri;
    try {
      uri = const LlmEndpointResolver().resolveGenerationEndpoint(
        rawUrl: request.target.endpoint,
        protocol: protocol,
      );
    } on LlmEndpointResolverException catch (error, stack) {
      throw LlmException(
        error.message,
        kind: LlmFailureKind.invalidRequest,
        protocol: protocol,
        cause: error,
        causeStackTrace: stack,
      );
    }
    final startedAt = DateTime.now();
    final logRaw = !request.hasNativeContext && !request.hasImages;
    for (var attempt = 1; ; attempt++) {
      control.throwIfCancelled();
      final payload = buildPayload(request, uri, attempt);
      final parser = createParser(uri);
      final accumulated = LlmResponseAccumulator();
      final raw = ListQueue<String>();
      try {
        await for (final event in transport.streamEvents(
          uri: uri,
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'text/event-stream',
            ...llmAuthHeaders(protocol, request.target.apiKey),
          },
          body: jsonEncode(payload),
          idleTimeout: request.options.streamIdleTimeout,
          responseHeaderTimeout: request.options.responseHeaderTimeout,
          control: control,
          requestId: control.requestId,
          attempt: attempt,
          logRawResponse: logRaw,
        )) {
          if (logRaw) {
            if (raw.length == 200) raw.removeFirst();
            raw.addLast(event.rawData);
          }
          final parsed = parser.parse(event);
          parser.validateEvent(event, toolsDeclared: request.tools.isNotEmpty);
          for (final delta in parser.takeToolDeltas()) {
            yield delta;
          }
          if (parsed.chunk case final chunk?) {
            accumulated.add(chunk);
            yield chunk;
          }
          if (parsed.isDone) break;
        }
      } on LlmHttpTransportException catch (error) {
        if (attempt == 1 && retryWithoutUsage(error)) continue;
        throw LlmException(
          error.message,
          kind: error.kind,
          protocol: protocol,
          uri: uri,
          statusCode: error.statusCode,
          responseBody: error.responseBody,
          cause: error.cause,
          causeStackTrace: error.causeStackTrace,
        );
      }
      final calls = parser.finishToolCalls();
      final result = accumulated.finish(
        request: request,
        endpoint: uri,
        requestId: control.requestId,
        diagnosticBody: raw.isEmpty ? null : raw.join('\n'),
        nativeItems: parser.replayItems(accumulated, calls),
        toolCalls: calls,
        completedText: parser.completedText,
        stopKind: calls.isNotEmpty ? LlmStopKind.toolCalls : parser.stopKind,
        rawFinishReason: parser.rawFinishReason,
      );
      transport.recordCompletion(
        requestId: control.requestId,
        protocol: protocol.name,
        model: request.target.model,
        stopKind: result.stopKind.name,
        toolCallCount: calls.length,
        elapsed: DateTime.now().difference(startedAt),
        usage: result.usage,
      );
      yield LlmCompleted(result);
      return;
    }
  }
}
