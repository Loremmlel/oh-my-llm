import 'dart:async';

import 'package:oh_my_llm/core/llm/llm_call_control.dart';
import 'package:oh_my_llm/core/llm/llm_endpoint_resolver.dart';
import 'package:oh_my_llm/core/llm/llm_event.dart';
import 'package:oh_my_llm/core/llm/llm_request.dart';
import 'package:oh_my_llm/core/llm/llm_usage.dart';

abstract class LlmClient {
  /// 协议实现入口；业务调用方使用 streamCompletion 或 complete。
  Stream<LlmEvent> generate(LlmRequest request, LlmCallControl control);

  Stream<LlmEvent> streamCompletion(
    LlmRequest request, {
    LlmCallControl? control,
  }) {
    final call = control ?? LlmCallControl();
    StreamSubscription<LlmEvent>? subscription;
    LlmUsage? usage;
    late StreamController<LlmEvent> output;
    Object contextualize(Object error, StackTrace stack) {
      if (error is StateError) return error;
      if (error is! LlmException) {
        error = LlmException('响应结构无效', cause: error, causeStackTrace: stack);
      }
      Uri? uri = error.uri;
      try {
        uri ??= const LlmEndpointResolver().resolveGenerationEndpoint(
          rawUrl: request.target.endpoint,
          protocol: request.target.protocol,
        );
      } on LlmEndpointResolverException {
        /* 无效端点不伪造 URI。 */
      }
      return LlmException(
        error.message,
        kind: error.kind,
        requestId: call.requestId,
        protocol: error.protocol ?? request.target.protocol,
        uri: uri,
        statusCode: error.statusCode,
        apiErrorCode: error.apiErrorCode,
        responseBody: error.responseBody,
        usage: error.usage == null
            ? usage
            : usage?.merge(error.usage!) ?? error.usage,
        cause: error.cause,
        causeStackTrace: error.causeStackTrace,
      );
    }

    output = StreamController<LlmEvent>(
      onListen: () {
        try {
          call.claim();
          subscription = generate(request, call).listen(
            (event) {
              final usageUpdate = switch (event) {
                LlmTextDelta(:final usage) => usage,
                LlmCompleted(:final result) => result.usage,
                LlmToolArgumentsDelta() => null,
              };
              if (usageUpdate case final update?) {
                usage = usage?.merge(update) ?? update;
              }
              output.add(event);
            },
            onError: (Object error, StackTrace stack) {
              output.addError(contextualize(error, stack), stack);
            },
            onDone: output.close,
          );
        } catch (error, stack) {
          output.addError(contextualize(error, stack), stack);
          unawaited(output.close());
        }
      },
      onPause: () => subscription?.pause(),
      onResume: () => subscription?.resume(),
      onCancel: () {
        call.cancel();
        // 订阅者已取消，生成器退出时的错误只属于清理。
        subscription?.cancel().ignore();
      },
    );
    return output.stream;
  }

  Future<LlmResult> complete(LlmRequest request, {LlmCallControl? control}) =>
      collectLlmResult(streamCompletion(request, control: control));
}

Future<LlmResult> collectLlmResult(Stream<LlmEvent> events) async {
  final content = StringBuffer();
  final reasoning = StringBuffer();
  String? finishReason;
  LlmUsage? usage;
  LlmResult? completed;
  await for (final event in events) {
    switch (event) {
      case LlmCompleted(:final result):
        completed = result;
      case LlmToolArgumentsDelta():
        break;
      case LlmTextDelta():
        content.write(event.contentDelta);
        reasoning.write(event.reasoningDelta);
        finishReason = event.finishReason ?? finishReason;
        if (event.usage case final update?) {
          usage = usage?.merge(update) ?? update;
        }
    }
  }
  return completed ??
      LlmResult(
        content: content.toString(),
        reasoningContent: reasoning.toString(),
        finishReason: finishReason,
        usage: usage,
      );
}
