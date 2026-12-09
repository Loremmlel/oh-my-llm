import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/core/persistence/app_database_provider.dart';
import 'package:oh_my_llm/features/chat/data/persistence/background_chat_repository.dart';
import 'package:oh_my_llm/features/chat/data/persistence/sqlite_chat_conversation_repository.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_conversation.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_conversation_summary.dart';

final chatConversationRepositoryProvider = Provider<ChatConversationRepository>(
  (ref) {
    final database = ref.watch(appDatabaseProvider);
    final repository = BackgroundChatConversationRepository(
      SqliteChatConversationRepository(database),
      database.path,
    );
    ref.onDispose(() => unawaited(repository.close()));
    return repository;
  },
);

/// 聊天会话持久化仓库接口。
abstract interface class ChatConversationRepository {
  /// 读取全部会话；空存储会返回空列表。
  List<ChatConversation> loadAll();

  /// 读取单个会话的完整数据（消息树、分支选择、检查点）。
  /// 找不到时返回 `null`。
  ChatConversation? loadConversation(String id);

  /// 按历史页需求读取会话摘要，并支持按标题和用户消息搜索。
  ///
  /// 传入 [limit] 时分页返回；不传时返回全部数据。
  List<ChatConversationSummary> loadHistorySummaries({
    String keyword = '',
    int? limit,
    int? offset,
  });

  /// 返回满足 [keyword] 条件的会话总数（与 [loadHistorySummaries] 的
  /// 过滤语义一致：标题 + 用户消息，忽略无消息/无 checkpoint 的空会话）。
  int countHistorySummaries({String keyword = ''});

  /// 将指定会话列表增量写回持久层（不存在则插入，存在则更新）。
  Future<void> saveConversations(List<ChatConversation> conversations);

  /// 保存单条会话，空会话（无消息、无检查点、无标题）将被跳过。
  Future<void> saveConversation(ChatConversation conversation);

  /// 原地更新指定助手消息的正文；消息不存在时抛出异常。
  Future<void> updateAssistantMessageContent({
    required String conversationId,
    required String messageId,
    required String content,
  });

  /// 从持久层删除指定 ID 的会话及其所有关联数据。
  Future<void> deleteConversations(List<String> ids);

  /// 等待所有已排队的写入耐久落盘。
  ///
  /// 调用 [saveConversation] 后若需确保数据已写入 SQLite，可 await 此方法。
  Future<void> flush();

  /// 排空所有待写入并关闭后台 Isolate。
  ///
  /// 应在应用退出或 repository 销毁前调用。调用后不应再调用 save* 方法。
  Future<void> close();
}
