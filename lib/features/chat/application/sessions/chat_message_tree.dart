import 'package:oh_my_llm/features/chat/domain/models/chat_conversation.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_message.dart';

/// 消息树状态，包含当前节点序列与父子选择映射。
class ChatMessageTreeState {
  const ChatMessageTreeState({required this.nodes, required this.selections});

  final List<ChatMessage> nodes;
  final Map<String, String> selections;
}

/// 从会话中恢复可编辑的消息树状态。
ChatMessageTreeState resolveMessageTreeState(ChatConversation conversation) {
  return ChatMessageTreeState(
    nodes: List<ChatMessage>.from(conversation.messageNodes),
    selections: Map<String, String>.from(conversation.selectedChildByParentId),
  );
}

/// 向当前消息树追加一个节点，并同步更新选中分支。
ChatMessageTreeState appendNodeToTree({
  required ChatMessageTreeState treeState,
  required ChatMessage node,
  required String parentId,
}) {
  final nextNodes = [...treeState.nodes, node];
  final nextSelections = Map<String, String>.from(treeState.selections);
  nextSelections[parentId] = node.id;
  return ChatMessageTreeState(nodes: nextNodes, selections: nextSelections);
}

List<String> resolveAncestorPath(
  List<ChatMessage> nodes, {
  required String targetId,
}) {
  final nodeById = <String, ChatMessage>{
    for (final node in nodes) node.id: node,
  };

  if (!nodeById.containsKey(targetId)) return const [];

  final path = <String>[];
  var currentId = targetId;
  while (true) {
    final node = nodeById[currentId];
    if (node == null) break;
    path.add(currentId);
    final parentId = node.effectiveParentId;
    if (parentId == rootConversationParentId) break;
    currentId = parentId;
  }

  return path.reversed.toList(growable: false);
}

/// 在消息树中替换某条 assistant 消息的内容。
ChatMessageTreeState replaceAssistantMessageInTree({
  required ChatMessageTreeState treeState,
  required String assistantMessageId,
  required String nextContent,
  String? nextReasoningContent,
  bool? isStreaming,
  String? finishReason,
}) {
  final nextNodes = treeState.nodes
      .map((message) {
        if (message.id != assistantMessageId) {
          return message;
        }

        return message.copyWith(
          content: nextContent,
          reasoningContent: nextReasoningContent,
          isStreaming: isStreaming,
          finishReason: finishReason,
        );
      })
      .toList(growable: false);
  return ChatMessageTreeState(
    nodes: nextNodes,
    selections: Map<String, String>.from(treeState.selections),
  );
}

/// 从消息树中删除某个节点及其全部后代。
ChatMessageTreeState removeNodeFromTree({
  required ChatMessageTreeState treeState,
  required String nodeId,
}) {
  final childIdsByParent = <String, List<String>>{};
  for (final node in treeState.nodes) {
    final parentId = node.effectiveParentId;
    childIdsByParent.putIfAbsent(parentId, () => <String>[]).add(node.id);
  }

  final removedNodeIds = <String>{};
  final queue = <String>[nodeId];
  while (queue.isNotEmpty) {
    final currentId = queue.removeLast();
    if (!removedNodeIds.add(currentId)) {
      continue;
    }
    queue.addAll(childIdsByParent[currentId] ?? const []);
  }

  final nextNodes = treeState.nodes
      .where((node) => !removedNodeIds.contains(node.id))
      .toList(growable: false);
  final nextSelections = Map<String, String>.from(treeState.selections)
    ..removeWhere((key, value) {
      return removedNodeIds.contains(key) || removedNodeIds.contains(value);
    });
  return ChatMessageTreeState(nodes: nextNodes, selections: nextSelections);
}
