import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_controller.dart';
import 'package:oh_my_llm/features/chat/domain/chat_conversation_groups.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_conversation.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_conversation_summary.dart';

/// 当前所有聊天会话列表（仅在会话增删改时重建）。
final chatConversationsProvider = Provider<List<ChatConversation>>((ref) {
  return ref.watch(chatSessionsProvider.select((state) => state.conversations));
});

/// 全量会话的轻量摘要列表，供侧栏分组渲染。
final chatConversationSummariesProvider =
    Provider<List<ChatConversationSummary>>((ref) {
      return ref.watch(
        chatSessionsProvider.select((state) => state.conversationSummaries),
      );
    });

/// 按更新时间预分组的会话摘要缓存，避免侧栏重建或切页时反复全量分组排序。
final chatGroupedConversationSummariesProvider =
    Provider<List<ChatConversationSummaryGroup>>((ref) {
      final summaries = ref.watch(chatConversationSummariesProvider);
      return groupConversationSummariesByUpdatedAt(summaries);
    });

/// 当前活动会话的 ID（仅在切换会话时重建）。
final activeConversationIdProvider = Provider<String>((ref) {
  return ref.watch(
    chatSessionsProvider.select((state) => state.activeConversationId),
  );
});

/// 是否正在进行流式请求（由 [ChatSessionsState.isStreaming] 派生，仅在流开始/
/// 结束时重建）。
final isChatStreamingProvider = Provider<bool>((ref) {
  return ref.watch(chatSessionsProvider.select((state) => state.isStreaming));
});

/// 是否正在创建检查点。
final isChatCheckpointingProvider = Provider<bool>((ref) {
  return ref.watch(
    chatSessionsProvider.select((state) => state.isCheckpointing),
  );
});

/// 是否有聊天相关请求正在进行。
final isChatBusyProvider = Provider<bool>((ref) {
  return ref.watch(
    chatSessionsProvider.select((state) {
      // generation phase（如 finalizing 的 durable save 窗口）保持 busy，阻止
      // UI 在终态落盘期间发送新 generation 覆盖 run 字段；派生布尔
      // （isStreaming/isAutoRetryWaiting）已被 phase.isBusy 涵盖，无需重复。
      return (state.generation?.phase.isBusy ?? false) || state.isCheckpointing;
    }),
  );
});

/// 当前错误提示文字，无错误时为 `null`（仅在错误状态变化时重建）。
final chatErrorMessageProvider = Provider<String?>((ref) {
  return ref.watch(chatSessionsProvider.select((state) => state.errorMessage));
});

/// 当前错误提示所关联的 assistant 消息 ID。
final chatErrorMessageAssistantIdProvider = Provider<String?>((ref) {
  return ref.watch(
    chatSessionsProvider.select((state) => state.errorMessageAssistantId),
  );
});

/// 当前空回复提示所关联的 assistant 消息 ID。
final chatEmptyReplyAssistantIdProvider = Provider<String?>((ref) {
  return ref.watch(
    chatSessionsProvider.select((state) => state.emptyReplyAssistantId),
  );
});

/// 历史列表变更计数器，每次会话增删改时递增，供历史页触发重新查询。
final chatHistoryRevisionProvider = Provider<int>((ref) {
  return ref.watch(
    chatSessionsProvider.select((state) => state.historyRevision),
  );
});

/// 当前活动会话的 canonical 快照，不合并流式正文。
///
/// 只随会话列表或活动会话 ID 变化，流式 chunk 不触发重建。
final activeBaseConversationProvider = Provider<ChatConversation>((ref) {
  final conversations = ref.watch(chatConversationsProvider);
  final activeConversationId = ref.watch(activeConversationIdProvider);
  return conversations.firstWhere(
    (conversation) => conversation.id == activeConversationId,
    orElse: () => conversations.first,
  );
});

/// 当前流式回复的窄投影，每个协议 chunk 更新一次。
final chatStreamingReplyProvider = Provider<ChatStreamingReply?>((ref) {
  return ref.watch(
    chatSessionsProvider.select((state) => state.streamingReply),
  );
});

/// 当前活动会话的完整视图，已将流式增量合并进消息列表（高频刷新）。
final activeChatConversationProvider = Provider<ChatConversation>((ref) {
  final conversation = ref.watch(activeBaseConversationProvider);
  final streamingReply = ref.watch(chatStreamingReplyProvider);
  return applyStreamingReplyToConversation(
    conversation: conversation,
    streamingReply: streamingReply,
  );
});
