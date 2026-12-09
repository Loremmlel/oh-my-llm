import 'package:equatable/equatable.dart';

import 'package:oh_my_llm/core/llm/llm_api_protocol.dart';
import 'package:oh_my_llm/core/llm/llm_content.dart';
import 'package:oh_my_llm/core/llm/llm_event.dart';
import 'package:oh_my_llm/core/llm/llm_reasoning_effort.dart';

class LlmRequestTarget extends Equatable {
  const LlmRequestTarget({
    required this.protocol,
    required this.endpoint,
    required this.apiKey,
    required this.model,
  });
  final LlmApiProtocol protocol;
  final String endpoint;
  final String apiKey;
  final String model;
  @override
  List<Object?> get props => [protocol, endpoint, apiKey, model];
}

class LlmRequest extends Equatable {
  LlmRequest({
    required this.target,
    required List<LlmInputItem> input,
    this.options = const LlmGenerationOptions(),
    List<LlmToolDefinition> tools = const [],
    this.toolChoice = const LlmToolChoice.auto(),
    this.parallelToolCalls,
  }) : input = List.unmodifiable(input),
       tools = List.unmodifiable(tools);
  final LlmRequestTarget target;
  final List<LlmInputItem> input;
  final LlmGenerationOptions options;
  final List<LlmToolDefinition> tools;
  final LlmToolChoice toolChoice;
  final bool? parallelToolCalls;
  @override
  List<Object?> get props => [
    target,
    input,
    options,
    tools,
    toolChoice,
    parallelToolCalls,
  ];
  bool get hasNativeContext =>
      tools.isNotEmpty ||
      input.any((item) => item is LlmAssistantTurn || item is LlmToolResult);

  bool get hasImages => input.whereType<LlmUserMessage>().any(
    (message) => message.content.any((part) => part is LlmImagePart),
  );
}

class LlmToolDefinition extends Equatable {
  LlmToolDefinition({
    required this.name,
    required this.description,
    required Map<String, Object?> parameters,
  }) : parameters = immutableLlmJson(parameters) as Map<String, Object?> {
    if (name.trim().isEmpty || this.parameters['type'] != 'object') {
      throw const LlmException(
        '工具必须有名称和 object schema',
        kind: LlmFailureKind.invalidRequest,
      );
    }
  }
  final String name;
  final String description;
  final Map<String, Object?> parameters;
  @override
  List<Object?> get props => [name, description, parameters];
}

sealed class LlmToolChoice extends Equatable {
  const LlmToolChoice._();
  const factory LlmToolChoice.auto() = LlmToolAuto;
  const factory LlmToolChoice.none() = LlmToolNone;
  const factory LlmToolChoice.required() = LlmToolRequired;
  const factory LlmToolChoice.named(String name) = LlmToolNamed;

  @override
  List<Object?> get props => [];
}

final class LlmToolAuto extends LlmToolChoice {
  const LlmToolAuto() : super._();
}

final class LlmToolNone extends LlmToolChoice {
  const LlmToolNone() : super._();
}

final class LlmToolRequired extends LlmToolChoice {
  const LlmToolRequired() : super._();
}

final class LlmToolNamed extends LlmToolChoice {
  const LlmToolNamed(this.name) : super._();
  final String name;
  @override
  List<Object?> get props => [name];
}

class LlmGenerationOptions extends Equatable {
  const LlmGenerationOptions({
    this.reasoningEffort,
    this.maxOutputTokens,
    this.responseHeaderTimeout,
    this.streamIdleTimeout,
    this.protocolOptions,
  });
  final ReasoningEffort? reasoningEffort;
  final int? maxOutputTokens;
  final Duration? responseHeaderTimeout;
  final Duration? streamIdleTimeout;
  final LlmProtocolOptions? protocolOptions;
  @override
  List<Object?> get props => [
    reasoningEffort,
    maxOutputTokens,
    responseHeaderTimeout,
    streamIdleTimeout,
    protocolOptions,
  ];
}

sealed class LlmProtocolOptions extends Equatable {
  const LlmProtocolOptions();
}

final class ResponsesOptions extends LlmProtocolOptions {
  const ResponsesOptions({
    this.reasoningSummary,
    this.reasoningContext,
    this.promptCacheKey,
  });
  final ResponsesReasoningSummary? reasoningSummary;
  final ResponsesReasoningContext? reasoningContext;
  final String? promptCacheKey;
  @override
  List<Object?> get props => [
    reasoningSummary,
    reasoningContext,
    promptCacheKey,
  ];
}

enum ResponsesReasoningSummary { auto }

enum ResponsesReasoningContext { currentTurn }

final class MessagesOptions extends LlmProtocolOptions {
  const MessagesOptions({this.automaticCacheControl = false, this.cacheTtl});
  final bool automaticCacheControl;
  final MessagesCacheTtl? cacheTtl;
  @override
  List<Object?> get props => [automaticCacheControl, cacheTtl];
}

enum MessagesCacheTtl { fiveMinutes, oneHour }

final class ChatCompletionsOptions extends LlmProtocolOptions {
  const ChatCompletionsOptions({this.promptCacheKey});
  final String? promptCacheKey;
  @override
  List<Object?> get props => [promptCacheKey];
}
