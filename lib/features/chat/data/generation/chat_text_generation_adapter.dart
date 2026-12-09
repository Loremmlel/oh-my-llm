import 'dart:async';

import 'package:oh_my_llm/core/llm/llm_api_protocol.dart';
import 'package:oh_my_llm/core/llm/llm_call_control.dart';
import 'package:oh_my_llm/core/llm/llm_client.dart';
import 'package:oh_my_llm/core/llm/llm_content.dart';
import 'package:oh_my_llm/core/llm/llm_event.dart';
import 'package:oh_my_llm/core/llm/llm_request.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_generation_client.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_image_store.dart';
import 'package:oh_my_llm/features/chat/application/requests/chat_image_input_policy.dart';
import 'package:oh_my_llm/features/chat/data/generation/anthropic/anthropic_message_transformer.dart';
import 'package:oh_my_llm/features/chat/data/generation/chat_completions/inline_reasoning_tag_splitter.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_message.dart';

/// 聊天文本政策留在此边界，共享调用保留模型原始输出。
class ChatTextGenerationAdapter extends ChatGenerationClient {
  ChatTextGenerationAdapter(this.client, {this.imageStore});
  final LlmClient client;
  final ChatImageStore? imageStore;

  Future<LlmInputItem> _inputMessage(
    List<ChatRequestMessage> sources,
    LlmRole role,
    String text,
  ) async {
    if (sources.every((m) => m.images.isEmpty)) {
      return LlmTextMessage(role: role, text: text);
    }
    if (role != LlmRole.user || imageStore == null) {
      throw const ChatGenerationException('图片只能用于用户消息，且必须配置图片存储');
    }
    final parts = <LlmContentPart>[];
    for (final (index, message) in sources.indexed) {
      for (final image in message.images) {
        parts.add(
          LlmImagePart(
            mimeType: image.mimeType,
            bytes: await imageStore!.read(image.id),
          ),
        );
      }
      final text = '${index == 0 ? '' : '\n'}${message.content}';
      if (text.isNotEmpty) parts.add(LlmTextPart(text));
    }
    return LlmUserMessage(content: parts);
  }

  @override
  Stream<ChatGenerationChunk> streamCompletion(ChatGenerationRequest request) {
    final control = LlmCallControl();
    StreamSubscription<ChatGenerationChunk>? subscription;
    late StreamController<ChatGenerationChunk> output;
    output = StreamController<ChatGenerationChunk>(
      onListen: () {
        subscription = _stream(
          request,
          control,
        ).listen(output.add, onError: output.addError, onDone: output.close);
      },
      onPause: () => subscription?.pause(),
      onResume: () => subscription?.resume(),
      onCancel: () {
        control.cancel();
        // 订阅者已取消，生成器退出时的错误只属于清理。
        subscription?.cancel().ignore();
      },
    );
    return output.stream;
  }

  Stream<ChatGenerationChunk> _stream(
    ChatGenerationRequest request,
    LlmCallControl control,
  ) async* {
    final protocol = request.target.protocol;
    if (!request.target.supportsImageInput &&
        request.messages.any((message) => message.images.isNotEmpty)) {
      throw const ChatGenerationException(unsupportedChatImageInputMessage);
    }
    final totalImageBytes = request.messages
        .expand((message) => message.images)
        .fold(0, (size, image) => size + image.byteLength);
    if (totalImageBytes > LlmImagePart.maxRequestBytes) {
      throw const ChatGenerationException('本次上下文的图片总大小超过 20 MiB，请排除较早的图片消息');
    }
    if (request.messages.any(
      (m) => m.images.isNotEmpty && m.role != ChatMessageRole.user,
    )) {
      throw const ChatGenerationException('图片只能用于用户消息');
    }
    final input = <LlmInputItem>[];
    if (protocol == LlmApiProtocol.anthropic) {
      final transformed = transformAnthropicMessages(request.messages);
      input.addAll([
        if (transformed.system case final system?)
          LlmTextMessage(role: LlmRole.system, text: system),
      ]);
      for (final m in transformed.messages) {
        input.add(
          await _inputMessage(
            m.sources,
            LlmRole.values.byName(m.role),
            m.content,
          ),
        );
      }
    } else {
      for (final m in request.messages) {
        input.add(
          await _inputMessage(
            [m],
            LlmRole.values.byName(m.role.name),
            m.content,
          ),
        );
      }
    }
    if (control.isCancelled) return;
    final llmRequest = LlmRequest(
      target: LlmRequestTarget(
        protocol: protocol,
        endpoint: request.target.endpoint,
        apiKey: request.target.apiKey,
        model: request.target.model,
      ),
      input: input,
      options: LlmGenerationOptions(
        reasoningEffort: request.reasoningEffort,
        streamIdleTimeout: request.streamIdleTimeout,
        responseHeaderTimeout: const Duration(seconds: 60),
        maxOutputTokens: protocol == LlmApiProtocol.anthropic ? 8192 : null,
        protocolOptions: switch (protocol) {
          LlmApiProtocol.chatCompletions => null,
          LlmApiProtocol.responses when request.reasoningEffort != null =>
            const ResponsesOptions(
              reasoningSummary: ResponsesReasoningSummary.auto,
              reasoningContext: ResponsesReasoningContext.currentTurn,
            ),
          LlmApiProtocol.responses => null,
          LlmApiProtocol.anthropic => const MessagesOptions(
            automaticCacheControl: true,
          ),
        },
      ),
    );
    final splitInlineReasoning =
        protocol == LlmApiProtocol.chatCompletions ||
        request.customReasoningTag.isNotEmpty;
    final splitter = InlineReasoningTagSplitter(
      customTag: request.customReasoningTag,
      includeDefaultTags: protocol == LlmApiProtocol.chatCompletions,
    );
    var hadContent = false;
    String? diagnosticBody;
    String? finishReason;
    try {
      await for (final event in client.streamCompletion(
        llmRequest,
        control: control,
      )) {
        if (event is LlmCompleted) {
          diagnosticBody = event.result.diagnosticBody;
          if (event.usage != null) {
            yield ChatGenerationChunk(
              finishReason: finishReason ?? event.finishReason,
              usage: event.usage,
            );
          }
          continue;
        }
        final split = splitInlineReasoning
            ? splitter.splitContent(event.contentDelta)
            : InlineReasoningSplitResult(content: event.contentDelta);
        final chunk = ChatGenerationChunk(
          contentDelta: split.content,
          reasoningDelta: event.reasoningDelta + split.reasoning,
          finishReason: event.finishReason,
          usage: event.usage,
        );
        finishReason = event.finishReason ?? finishReason;
        hadContent |= !chunk.isEmpty;
        yield chunk;
      }
      if (splitInlineReasoning) {
        final trailing = splitter.flushRemainder();
        if (trailing != null && !trailing.isEmpty) {
          hadContent = true;
          yield trailing;
        }
      }
      if (!hadContent) {
        throw ChatGenerationException(
          '请求未返回有效内容',
          protocol: protocol,
          responseBody: diagnosticBody,
        );
      }
    } on LlmException catch (error) {
      throw ChatGenerationException(
        error.message,
        protocol: error.protocol,
        uri: error.uri,
        statusCode: error.statusCode,
        apiErrorCode: error.apiErrorCode,
        responseBody: error.responseBody,
        usage: error.usage,
        cause: error.cause,
        causeStackTrace: error.causeStackTrace,
      );
    }
  }
}
