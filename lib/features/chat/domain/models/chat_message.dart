import 'package:equatable/equatable.dart';
import 'package:oh_my_llm/core/constants/model_display_name.dart';
import 'package:oh_my_llm/core/llm/llm_usage.dart';

import 'package:oh_my_llm/features/chat/domain/models/chat_image_attachment.dart';

/// 聊天消息的发送角色。
enum ChatMessageRole {
  system('system'),
  user('user'),
  assistant('assistant');

  const ChatMessageRole(this.apiValue);

  final String apiValue;
}

/// 用户消息中的一个可着色文本片段。
enum UserMessageSegmentKind {
  body('body'),
  template('template');

  const UserMessageSegmentKind(this.apiValue);

  final String apiValue;

  /// 从持久化字符串解析片段类型。
  static UserMessageSegmentKind fromApiValue(String value) {
    return UserMessageSegmentKind.values.firstWhere(
      (kind) => kind.apiValue == value,
      orElse: () => UserMessageSegmentKind.body,
    );
  }
}

/// 用户消息展示时的一个文本片段。
class UserMessageSegment extends Equatable {
  const UserMessageSegment({required this.text, required this.kind});

  final String text;
  final UserMessageSegmentKind kind;

  /// 将片段序列化为持久化 JSON。
  Map<String, dynamic> toJson() {
    return {'text': text, 'kind': kind.apiValue};
  }

  /// 从持久化 JSON 反序列化片段。
  factory UserMessageSegment.fromJson(Map<String, dynamic> json) {
    return UserMessageSegment(
      text: json['text'] as String,
      kind: UserMessageSegmentKind.fromApiValue(json['kind'] as String),
    );
  }

  @override
  List<Object> get props => [text, kind];
}

/// 单条聊天消息，包含正文、推理内容和树结构位置。
class ChatMessage extends Equatable {
  const ChatMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.createdAt,
    this.parentId,
    this.isStreaming = false,
    this.reasoningContent = '',
    this.assistantModelDisplayName = '',
    this.appliedCheckpointTitle = '',
    this.userMessageSegments = const [],
    this.templatePromptId,
    this.templateVariableValues = const {},
    this.finishReason,
    this.tokenUsage,
    this.images = const [],
  });

  final String id;
  final ChatMessageRole role;
  final String content;
  final DateTime createdAt;
  final String? parentId;
  final bool isStreaming;
  final String reasoningContent;
  final String assistantModelDisplayName;
  final String appliedCheckpointTitle;
  final List<UserMessageSegment> userMessageSegments;
  final String? templatePromptId;
  final Map<String, String> templateVariableValues;
  final String? finishReason;
  final LlmUsage? tokenUsage;
  final List<ChatImageAttachment> images;

  /// 复制消息，并允许覆盖常用字段。
  ChatMessage copyWith({
    String? id,
    ChatMessageRole? role,
    String? content,
    DateTime? createdAt,
    String? parentId,
    bool? isStreaming,
    String? reasoningContent,
    String? assistantModelDisplayName,
    String? appliedCheckpointTitle,
    List<UserMessageSegment>? userMessageSegments,
    String? templatePromptId,
    Map<String, String>? templateVariableValues,
    String? finishReason,
    LlmUsage? tokenUsage,
    List<ChatImageAttachment>? images,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      role: role ?? this.role,
      content: content ?? this.content,
      createdAt: createdAt ?? this.createdAt,
      parentId: parentId ?? this.parentId,
      isStreaming: isStreaming ?? this.isStreaming,
      reasoningContent: reasoningContent ?? this.reasoningContent,
      assistantModelDisplayName:
          assistantModelDisplayName ?? this.assistantModelDisplayName,
      appliedCheckpointTitle:
          appliedCheckpointTitle ?? this.appliedCheckpointTitle,
      userMessageSegments: userMessageSegments ?? this.userMessageSegments,
      templatePromptId: templatePromptId ?? this.templatePromptId,
      templateVariableValues:
          templateVariableValues ?? this.templateVariableValues,
      finishReason: finishReason ?? this.finishReason,
      tokenUsage: tokenUsage ?? this.tokenUsage,
      images: List.unmodifiable(images ?? this.images),
    );
  }

  /// 将消息序列化为持久化 JSON。
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'role': role.apiValue,
      'content': content,
      'createdAt': createdAt.toIso8601String(),
      'parentId': parentId,
      'reasoningContent': reasoningContent,
      'assistantModelDisplayName': assistantModelDisplayName,
      'appliedCheckpointTitle': appliedCheckpointTitle,
      'userMessageSegments': userMessageSegments
          .map((segment) => segment.toJson())
          .toList(),
      'templatePromptId': templatePromptId,
      'templateVariableValues': templateVariableValues,
      'finishReason': finishReason,
      'tokenUsage': tokenUsage?.toJson(),
      'images': images.map((image) => image.toJson()).toList(),
    };
  }

  /// 从持久化 JSON 反序列化消息。
  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final role = ChatMessageRole.values.firstWhere(
      (role) => role.apiValue == json['role'],
    );
    final rawSegments =
        json['userMessageSegments'] as List<dynamic>? ?? const [];
    return ChatMessage(
      id: json['id'] as String,
      role: role,
      content: json['content'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      parentId: json['parentId'] as String?,
      reasoningContent: json['reasoningContent'] as String? ?? '',
      assistantModelDisplayName:
          json['assistantModelDisplayName'] as String? ??
          (role == ChatMessageRole.assistant
              ? anonymousAssistantModelDisplayName
              : ''),
      appliedCheckpointTitle: json['appliedCheckpointTitle'] as String? ?? '',
      userMessageSegments: rawSegments
          .map(
            (segment) => UserMessageSegment.fromJson(
              Map<String, dynamic>.from(segment as Map),
            ),
          )
          .toList(growable: false),
      templatePromptId: json['templatePromptId'] as String?,
      templateVariableValues:
          (json['templateVariableValues'] as Map<String, dynamic>?)?.map(
            (k, v) => MapEntry(k, v as String),
          ) ??
          const {},
      finishReason: json['finishReason'] as String?,
      tokenUsage: LlmUsage.fromJson(json['tokenUsage']),
      images: List.unmodifiable(
        (json['images'] as List? ?? const []).map(
          (image) => ChatImageAttachment.fromJson(
            Map<String, dynamic>.from(image as Map),
          ),
        ),
      ),
    );
  }

  /// 用于 UI 展示的助手模型名称；为空时回退匿名名称。
  String get resolvedAssistantModelDisplayName {
    final normalized = assistantModelDisplayName.trim();
    return normalized.isEmpty ? anonymousAssistantModelDisplayName : normalized;
  }

  @override
  List<Object?> get props => [
    id,
    role,
    content,
    createdAt,
    parentId,
    isStreaming,
    reasoningContent,
    assistantModelDisplayName,
    appliedCheckpointTitle,
    userMessageSegments,
    templatePromptId,
    templateVariableValues,
    finishReason,
    tokenUsage,
    images,
  ];
}
