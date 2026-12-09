import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/core/http/llm_client_provider.dart';
import 'package:oh_my_llm/core/llm/llm_event.dart';
import 'package:oh_my_llm/core/llm/llm_reasoning_effort.dart';
import 'package:oh_my_llm/core/llm/llm_request.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_image_store.dart';
import 'package:oh_my_llm/features/chat/data/generation/chat_text_generation_adapter.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_image_attachment.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_message.dart';
import 'package:oh_my_llm/features/settings/domain/preset_macros/preset_macro_renderer.dart';

/// 一次生成的请求目标（协议中立）。
///
/// [endpoint] 保留配置层 trim 后的原始 URL；最终协议端点由具体 data client
/// 在发送请求前通过共享 resolver 解析。
class ChatGenerationRequestTarget extends LlmRequestTarget {
  const ChatGenerationRequestTarget({
    required super.protocol,
    required super.endpoint,
    required super.apiKey,
    required super.model,
    this.supportsImageInput = false,
  });

  final bool supportsImageInput;

  @override
  List<Object?> get props => [...super.props, supportsImageInput];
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

typedef ChatGenerationClient = Stream<LlmTextDelta> Function(
  ChatGenerationRequest request,
);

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
  ).streamCompletion;
});
