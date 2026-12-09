import 'dart:convert';

import 'package:equatable/equatable.dart';

import 'package:oh_my_llm/core/persistence/has_id_and_updated_at.dart';

import 'package:oh_my_llm/features/settings/domain/models/prompts/prompt_message.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/prompt_message_placement.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/prompt_message_role.dart';

export 'package:oh_my_llm/features/settings/domain/models/prompts/prompt_message.dart';
export 'package:oh_my_llm/features/settings/domain/models/prompts/prompt_message_placement.dart';
export 'package:oh_my_llm/features/settings/domain/models/prompts/prompt_message_role.dart';

const defaultSystemPromptTitle = 'system';

enum PresetPromptSyntax {
  plain,
  sillyTavernSubsetV1;

  static PresetPromptSyntax fromJson(Object? value) => switch (value) {
    null || 'plain' => plain,
    'sillyTavernSubsetV1' => sillyTavernSubsetV1,
    _ => throw FormatException('不支持的预设语法版本：$value'),
  };
}

/// 可复用的 Prompt 模板，使用统一消息列表表示 system / user / assistant 条目。
class PresetPrompt extends Equatable with HasIdAndUpdatedAt {
  const PresetPrompt({
    required this.id,
    required this.name,
    required this.messages,
    required this.updatedAt,
    this.syntax = PresetPromptSyntax.plain,
    this.singleSystemPrompt = false,
    this.randomHeader = false,
    this.customReasoningTag = '',
  });

  @override
  final String id;
  final String name;
  final List<PromptMessage> messages;
  final PresetPromptSyntax syntax;
  final bool singleSystemPrompt;
  final bool randomHeader;
  final String customReasoningTag;

  static bool isValidReasoningTag(String value) =>
      value.isEmpty || RegExp(r'''^[^\s<>/="']+$''').hasMatch(value);
  @override
  final DateTime updatedAt;

  Iterable<PromptMessage> messagesForPlacement(
    PromptMessagePlacement placement,
  ) {
    return messages.where((message) => message.placement == placement);
  }

  /// 复制模板，并允许覆盖标题、消息和更新时间。
  PresetPrompt copyWith({
    String? id,
    String? name,
    List<PromptMessage>? messages,
    bool? singleSystemPrompt,
    bool? randomHeader,
    String? customReasoningTag,
    DateTime? updatedAt,
    PresetPromptSyntax? syntax,
  }) {
    return PresetPrompt(
      id: id ?? this.id,
      name: name ?? this.name,
      messages: messages ?? this.messages,
      singleSystemPrompt: singleSystemPrompt ?? this.singleSystemPrompt,
      randomHeader: randomHeader ?? this.randomHeader,
      customReasoningTag: customReasoningTag ?? this.customReasoningTag,
      updatedAt: updatedAt ?? this.updatedAt,
      syntax: syntax ?? this.syntax,
    );
  }

  /// 将模板序列化为 JSON。
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'syntax': syntax.name,
      'messages': messages.map((message) => message.toJson()).toList(),
      'singleSystemPrompt': singleSystemPrompt,
      'randomHeader': randomHeader,
      'customReasoningTag': customReasoningTag,
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  /// 从 JSON 反序列化模板。
  factory PresetPrompt.fromJson(Map<String, dynamic> json) {
    final rawMessages = json['messages'] as List<dynamic>? ?? const [];
    final messages = _deserializePromptMessages(rawMessages);

    return PresetPrompt(
      id: json['id'] as String,
      name: json['name'] as String,
      syntax: PresetPromptSyntax.fromJson(json['syntax']),
      messages: messages,
      singleSystemPrompt: json['singleSystemPrompt'] as bool? ?? false,
      randomHeader: json['randomHeader'] as bool? ?? false,
      customReasoningTag: (json['customReasoningTag'] as String? ?? '').trim(),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
    );
  }

  /// 返回模板内容的摘要，便于列表页快速浏览。
  String get summary {
    if (messages.isEmpty) {
      return '暂无模板消息';
    }

    return '共 ${messages.length} 条消息';
  }

  @override
  String toString() => jsonEncode(toJson());

  @override
  List<Object> get props => [
    id,
    name,
    messages,
    singleSystemPrompt,
    randomHeader,
    customReasoningTag,
    updatedAt,
    syntax,
  ];
}

List<PromptMessage> _deserializePromptMessages(List<dynamic> rawMessages) {
  final messageCounters = <String, int>{};
  return rawMessages
      .map((item) {
        final messageJson = Map<String, dynamic>.from(item as Map);
        final role = PromptMessageRole.fromApiValue(
          messageJson['role'] as String,
        );
        final placement = PromptMessagePlacement.fromApiValue(
          (messageJson['placement'] as String?) ??
              PromptMessagePlacement.before.apiValue,
        );
        final counterKey = '${placement.apiValue}:${role.apiValue}';
        final nextSequence = (messageCounters[counterKey] ?? 0) + 1;
        messageCounters[counterKey] = nextSequence;
        return PromptMessage.fromJson(
          messageJson,
          fallbackTitle: buildPresetPromptMessageFallbackTitle(
            role: role,
            placement: placement,
            sequence: nextSequence,
          ),
        );
      })
      .toList(growable: false);
}
