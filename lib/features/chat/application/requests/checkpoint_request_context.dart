import 'package:equatable/equatable.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_generation_client.dart';
import 'package:oh_my_llm/features/chat/application/requests/chat_request_message_builder.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_checkpoint.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_message.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/memory_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/preset_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/models/worldbooks/world_book.dart';

/// 选中检查点后，真正参与请求拼装的上下文视图。
class CheckpointRequestContext extends Equatable {
  const CheckpointRequestContext({
    this.checkpointChain = const [],
    this.tailMessages = const [],
  });

  final List<ChatCheckpoint> checkpointChain;
  final List<ChatMessage> tailMessages;

  bool get hasCheckpoint => checkpointChain.isNotEmpty;
  ChatCheckpoint? get activeCheckpoint => checkpointChain.lastOrNull;

  /// 当前激活检查点的标题，无检查点时返回空字符串。
  String get activeCheckpointTitle => activeCheckpoint?.title ?? '';

  @override
  List<Object?> get props => [checkpointChain, tailMessages];
}

/// 解析当前请求可用的检查点链与其后的增量消息。
CheckpointRequestContext resolveCheckpointRequestContext({
  required List<ChatCheckpoint> checkpoints,
  required String? selectedCheckpointId,
  required List<ChatMessage> conversationMessages,
}) {
  if (selectedCheckpointId == null) {
    return CheckpointRequestContext(
      tailMessages: List.unmodifiable(conversationMessages),
    );
  }

  final checkpointChain = resolveCheckpointChain(
    checkpoints: checkpoints,
    selectedCheckpointId: selectedCheckpointId,
  );
  if (checkpointChain.isEmpty) {
    return CheckpointRequestContext(
      tailMessages: List.unmodifiable(conversationMessages),
    );
  }

  final coveredUntilMessageId = checkpointChain.last.coveredUntilMessageId;
  if (coveredUntilMessageId == null) {
    return CheckpointRequestContext(
      checkpointChain: List.unmodifiable(checkpointChain),
      tailMessages: List.unmodifiable(conversationMessages),
    );
  }

  final coveredIndex = conversationMessages.indexWhere((message) {
    return message.id == coveredUntilMessageId;
  });
  if (coveredIndex == -1) {
    return CheckpointRequestContext(
      tailMessages: List.unmodifiable(conversationMessages),
    );
  }

  return CheckpointRequestContext(
    checkpointChain: List.unmodifiable(checkpointChain),
    tailMessages: List.unmodifiable(
      conversationMessages.skip(coveredIndex + 1).toList(growable: false),
    ),
  );
}

/// 按祖先顺序解析检查点链。
List<ChatCheckpoint> resolveCheckpointChain({
  required List<ChatCheckpoint> checkpoints,
  required String? selectedCheckpointId,
}) {
  if (selectedCheckpointId == null) {
    return const [];
  }

  final checkpointsById = <String, ChatCheckpoint>{
    for (final checkpoint in checkpoints) checkpoint.id: checkpoint,
  };
  final chain = <ChatCheckpoint>[];
  final visitedIds = <String>{};
  String? currentId = selectedCheckpointId;
  while (currentId != null) {
    if (!visitedIds.add(currentId)) {
      break;
    }
    final checkpoint = checkpointsById[currentId];
    if (checkpoint == null) {
      break;
    }
    chain.add(checkpoint);
    currentId = checkpoint.parentCheckpointId;
  }
  return chain.reversed.toList(growable: false);
}

/// 构建创建新检查点时的总结请求。
List<ChatRequestMessage> buildCheckpointSummaryMessages({
  List<WorldBook> worldBooks = const [],
  required MemoryPrompt memoryPrompt,
  required List<ChatMessage> conversationMessages,
  List<ChatCheckpoint> checkpointChain = const [],
  PresetPrompt? presetPrompt,
  Set<String> excludedMessageIds = const {},
}) => prepareCheckpointSummaryContext(
  worldBooks: worldBooks,
  memoryPrompt: memoryPrompt,
  conversationMessages: conversationMessages,
  checkpointChain: checkpointChain,
  presetPrompt: presetPrompt,
  excludedMessageIds: excludedMessageIds,
).requireMessages();

ChatPreparedContext prepareCheckpointSummaryContext({
  List<WorldBook> worldBooks = const [],
  required MemoryPrompt memoryPrompt,
  required List<ChatMessage> conversationMessages,
  List<ChatCheckpoint> checkpointChain = const [],
  PresetPrompt? presetPrompt,
  Set<String> excludedMessageIds = const {},
}) {
  // 合成输入不属于历史过滤范围，避免排除规则误伤总结指令。
  final summaryInput = ChatMessage(
    id: '__checkpoint_summary_input__',
    role: ChatMessageRole.user,
    content: '请按照以下记忆总结提示词生成新的检查点：\n\n${memoryPrompt.content.trim()}',
    createdAt: DateTime.fromMillisecondsSinceEpoch(0),
  );
  return prepareChatContext(
    worldBooks: worldBooks,
    presetPrompt: presetPrompt,
    conversationMessages: [
      ...conversationMessages.where((m) => !excludedMessageIds.contains(m.id)),
      summaryInput,
    ],
    latestInputMessageId: summaryInput.id,
    checkpointChain: checkpointChain,
    prefixMessages: [
      ChatRequestMessage(
        role: ChatMessageRole.system,
        sourceLabel: '检查点总结规则',
        content: checkpointChain.isEmpty
            ? '你正在为当前对话创建根检查点。请提炼可长期复用的重要事实、约束、决定、待办和上下文。输出应简洁、结构清晰，并适合后续继续对话时直接作为记忆使用。'
            : '你正在为当前对话创建新的链式检查点。已有检查点会与本次新检查点一起在后续对话中使用。除非为了消除歧义必须重述，否则不要机械重复旧检查点，重点总结自最后一个已提供检查点之后新增或变化的重要信息。',
      ),
    ],
  );
}
