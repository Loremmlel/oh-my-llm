import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/core/llm/llm_api_protocol.dart';
import 'package:oh_my_llm/core/llm/llm_reasoning_effort.dart';
import 'package:oh_my_llm/core/llm/llm_usage.dart';
import 'package:oh_my_llm/core/providers/llm_client_provider.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_image_store.dart';
import 'package:oh_my_llm/features/chat/data/generation/chat_text_generation_adapter.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_image_attachment.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_message.dart';
import 'package:oh_my_llm/features/settings/domain/preset_macros/preset_macro_renderer.dart';

/// 流式生成请求失败时抛出的业务异常。
///
/// 面向开发者：尽量携带原始诊断信息（请求目标、HTTP 状态码、厂商错误码、
/// 响应体、源异常与堆栈），由上层格式化为可复制的错误详情，
/// 而非「傻瓜友好」文案。
class ChatGenerationException implements Exception {
  const ChatGenerationException(
    this.message, {
    this.protocol,
    this.uri,
    this.statusCode,
    this.apiErrorCode,
    this.responseBody,
    this.usage,
    this.cause,
    this.causeStackTrace,
  });

  final String message;

  /// 请求目标协议（发生时可识别时填充）。
  final LlmApiProtocol? protocol;

  /// 请求目标 URI（URL 解析成功后可识别时填充）。
  final Uri? uri;

  /// HTTP 状态码（非 2xx 响应时可用）。
  final int? statusCode;

  /// 厂商错误码（从官方错误 envelope 提取）。
  final String? apiErrorCode;

  /// 原始响应体（HTTP 错误或 SSE 解析失败时的原文）。
  final String? responseBody;

  /// 失败终态自然携带的 Token 用量。
  final LlmUsage? usage;

  /// 被包装的源异常（连接中断、TLS 握手失败等）。
  final Object? cause;

  /// 源异常对应的堆栈。
  final StackTrace? causeStackTrace;

  @override
  String toString() => message;
}

/// 一次生成的请求目标（协议中立）。
///
/// [endpoint] 保留配置层 trim 后的原始 URL；最终协议端点由具体 data client
/// 在发送请求前通过共享 resolver 解析。
class ChatGenerationRequestTarget extends Equatable {
  const ChatGenerationRequestTarget({
    required this.protocol,
    required this.endpoint,
    required this.apiKey,
    required this.model,
    this.supportsImageInput = false,
  });

  final LlmApiProtocol protocol;

  /// 服务商配置中的原始 API URL（只清理首尾空白，不做端点改写）。
  final String endpoint;

  final String apiKey;

  /// 模型名（服务商侧模型标识）。
  final String model;
  final bool supportsImageInput;

  @override
  List<Object?> get props => [
    protocol,
    endpoint,
    apiKey,
    model,
    supportsImageInput,
  ];
}

/// 协议中立的生成请求。
///
/// 消息已按检查点、前置、历史、最新输入前、输入、后置完成拼接，
/// client 只按 [target] 路由与编码，
/// 不再感知会话级上下文。
class ChatGenerationRequest extends Equatable {
  const ChatGenerationRequest({
    required this.target,
    required this.messages,
    this.reasoningEffort,
    this.streamIdleTimeout,
    this.contextDiagnostics = const [],
    this.presetName = '',
    this.customReasoningTag = '',
  });

  final ChatGenerationRequestTarget target;

  final List<ChatRequestMessage> messages;
  final List<PresetMacroDiagnostic> contextDiagnostics;
  final String presetName;
  final String customReasoningTag;

  final ReasoningEffort? reasoningEffort;

  /// SSE 空闲超时；null 表示不启用。
  final Duration? streamIdleTimeout;

  @override
  List<Object?> get props => [
    target,
    messages,
    reasoningEffort,
    streamIdleTimeout,
    contextDiagnostics,
    presetName,
    customReasoningTag,
  ];
}

/// 聊天生成客户端抽象。
abstract class ChatGenerationClient {
  /// 以流式方式拉取模型回复增量。
  ///
  /// [ChatGenerationRequest.streamIdleTimeout] 非空时，若 SSE 流在该时长内
  /// 没有任何新数据，则抛出 [ChatGenerationException] 并关闭流。
  Stream<ChatGenerationChunk> streamCompletion(ChatGenerationRequest request);

  /// 以一次性方式获取完整回复（由基类折叠 [streamCompletion] 得到）。
  Future<ChatGenerationResult> complete(ChatGenerationRequest request) async {
    final contentBuffer = StringBuffer();
    final reasoningBuffer = StringBuffer();
    String? finishReason;
    LlmUsage? usage;
    await for (final chunk in streamCompletion(request)) {
      contentBuffer.write(chunk.contentDelta);
      reasoningBuffer.write(chunk.reasoningDelta);
      if (chunk.finishReason != null) {
        finishReason = chunk.finishReason;
      }
      if (chunk.usage != null) {
        usage = usage?.merge(chunk.usage!) ?? chunk.usage;
      }
    }
    return ChatGenerationResult(
      content: contentBuffer.toString(),
      reasoningContent: reasoningBuffer.toString(),
      finishReason: finishReason,
      usage: usage,
    );
  }
}

/// 流式返回的一段补全增量。
class ChatGenerationChunk {
  const ChatGenerationChunk({
    this.contentDelta = '',
    this.reasoningDelta = '',
    this.finishReason,
    this.usage,
  });

  final String contentDelta;
  final String reasoningDelta;

  /// 模型返回的停止原因（如 "stop"、"length"），仅最后一个 chunk 非空。
  final String? finishReason;

  /// 厂商响应自然携带的用量统计，仅流尾部非 null；协议未提供时保持 null。
  final LlmUsage? usage;

  /// 当内容增量和推理增量都为空时，说明这段 chunk 没有有效内容。
  bool get isEmpty => contentDelta.isEmpty && reasoningDelta.isEmpty;
}

/// 一次性请求返回的完整结果。
class ChatGenerationResult {
  const ChatGenerationResult({
    this.content = '',
    this.reasoningContent = '',
    this.finishReason,
    this.usage,
  });

  final String content;
  final String reasoningContent;

  /// 模型返回的停止原因（如 "stop"、"length"）。
  final String? finishReason;

  /// 协议流自然提供并跨事件合并后的 token 用量。
  final LlmUsage? usage;
}

/// 发给模型 API 的单条请求消息。
class ChatRequestMessage {
  const ChatRequestMessage({
    required this.role,
    required this.content,
    this.images = const [],
    this.sourceLabel = '',
    this.sourceId,
  });

  final ChatMessageRole role;
  final String content;

  final List<ChatImageAttachment> images;
  final String sourceLabel;
  final String? sourceId;

  /// 与 Messages 协议一致：合并开头连续的 System，后续 System 改为 User。
  static List<ChatRequestMessage> singleSystemPrompt(
    List<ChatRequestMessage> messages,
  ) {
    final leading = messages
        .takeWhile((message) => message.role == ChatMessageRole.system)
        .toList();
    return [
      if (leading.isNotEmpty)
        leading.length == 1
            ? leading.single
            : ChatRequestMessage(
                role: ChatMessageRole.system,
                content: leading.map((message) => message.content).join('\n'),
                images: [for (final message in leading) ...message.images],
                sourceLabel: leading
                    .map((message) => message.sourceLabel)
                    .where((label) => label.isNotEmpty)
                    .join('；'),
              ),
      for (final message in messages.skip(leading.length))
        message.role == ChatMessageRole.system
            ? ChatRequestMessage(
                role: ChatMessageRole.user,
                content: message.content,
                images: message.images,
                sourceLabel: message.sourceLabel,
                sourceId: message.sourceId,
              )
            : message,
    ];
  }

  /// 诊断用协议中立快照；图片仅包含引用，实际内容块由协议层编码。
  Map<String, dynamic> toJson() {
    return {
      'role': role.apiValue,
      'content': content,
      if (images.isNotEmpty)
        'images': images.map((image) => image.toJson()).toList(),
    };
  }
}

final chatGenerationClientProvider = Provider<ChatGenerationClient>((ref) {
  return ChatTextGenerationAdapter(
    ref.watch(llmClientProvider),
    imageStore: ref.watch(chatImageStoreProvider),
  );
});
