import 'package:oh_my_llm/core/llm/llm_event.dart';
import 'package:oh_my_llm/features/chat/application/generation/output_regex_processor.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_message_tree.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_controller_support.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_state.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_conversation.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_message.dart';
import 'package:oh_my_llm/features/settings/application/preferences/output_processing_settings_controller.dart';

/// 为 [ChatSessionsController] 提供流式与终态投影辅助。
///
/// 只保留无 generation 状态的纯投影/格式化 helper：流式增量刷新、输出正则、
/// 终态分支（成功/空回复/异常 finish/失败）与错误格式化。generation 的异步
/// 时序、attempt、retry、cancel 由 [ChatGenerationCoordinator] 独占；controller
/// 通过桥接字段与之协作，不再经 mixin 持有 subscription/completer/取消标志。
mixin ChatSessionsControllerStreaming on ChatSessionsControllerSupport {
  /// 在流式请求失败时，保留已生成内容或清除空白占位节点。
  Future<void> handleStreamingFailure({
    required ChatConversation conversation,
    required ChatStreamingReply streamingReply,
    required String assistantMessageId,
    required String errorMessage,
  }) async {
    final tree = resolveMessageTreeState(conversation);
    final isEmpty =
        streamingReply.content.trim().isEmpty &&
        streamingReply.reasoningContent.trim().isEmpty;
    final nextTree = isEmpty
        ? replaceAssistantMessageInTree(
            treeState: tree,
            assistantMessageId: assistantMessageId,
            nextContent: '',
            nextReasoningContent: '',
            isStreaming: false,
            finishReason: streamingReply.finishReason,
          )
        : replaceAssistantMessageInTree(
            treeState: tree,
            assistantMessageId: assistantMessageId,
            nextContent: streamingReply.content,
            nextReasoningContent: streamingReply.reasoningContent,
            isStreaming: false,
            finishReason: streamingReply.finishReason,
          );

    final nextConversation = mergeStreamingResultIntoActive(
      streamingConversation: conversation,
      messageNodes: nextTree.nodes,
      selectedChildByParentId: nextTree.selections,
    );

    state = state.copyWith(
      conversations: replaceConversation(nextConversation),
      conversationSummaries: replaceOrAddSummary(
        state.conversationSummaries,
        summaryFromConversation(nextConversation),
      ),
      errorMessage: errorMessage,
      errorMessageAssistantId: assistantMessageId,
      clearStreamingReply: true,
      incrementHistoryRevision: true,
    );
    // durable save 由 completeAttempt 统一 await。
  }

  /// 仅刷新流式增量，不去改动完整会话列表。
  void replaceStreamingReplyInMemory(ChatStreamingReply streamingReply) {
    if (state.streamingReply == streamingReply) {
      return;
    }

    state = state.copyWith(streamingReply: streamingReply);
  }

  ChatConversation buildConversationAfterStreamingInterrupt({
    required ChatConversation conversation,
    required ChatStreamingReply? streamingReply,
  }) {
    if (streamingReply == null) {
      return conversation.copyWith(updatedAt: DateTime.now());
    }

    final tree = resolveMessageTreeState(conversation);
    // 无论是否收到内容，都保留助手占位节点：有内容则写入部分内容，
    // 无内容则写空并标记 isStreaming=false，让 UI 显示终止提示卡片与重试入口，
    // 避免直接删除节点导致用户无法重试。
    final nextTree = replaceAssistantMessageInTree(
      treeState: tree,
      assistantMessageId: streamingReply.assistantMessageId,
      nextContent: applyOutputProcessing(streamingReply.content),
      nextReasoningContent: streamingReply.reasoningContent,
      isStreaming: false,
      finishReason: streamingReply.finishReason,
    );

    return mergeStreamingResultIntoActive(
      streamingConversation: conversation,
      messageNodes: nextTree.nodes,
      selectedChildByParentId: nextTree.selections,
    );
  }

  /// 对模型正文应用用户配置的输出正则规则（过滤/替换）。
  ///
  /// 仅作用于正文 content，推理内容不处理。空回判定使用原始 content，
  /// 因此规则删除全部内容不会被误判为空回。
  String applyOutputProcessing(String content) {
    final rules = ref.read(outputProcessingSettingsProvider).rules;
    return applyOutputRegexRules(content, rules);
  }

  /// 处理流式回复失败：格式化错误 + handleStreamingFailure。
  ///
  /// caller 负责在调用前先 complete completer 并清理会话字段。
  Future<void> finishGenerationError({
    required ChatConversation streamingConversation,
    required ChatStreamingReply? streamingReply,
    required ChatMessage assistantMessage,
    required Object error,
    required StackTrace stackTrace,
  }) async {
    final errorMessage = formatStreamingError(error, stackTrace);
    await handleStreamingFailure(
      conversation: streamingConversation,
      streamingReply:
          streamingReply ??
          ChatStreamingReply(
            conversationId: streamingConversation.id,
            assistantMessageId: assistantMessage.id,
          ),
      assistantMessageId: assistantMessage.id,
      errorMessage: errorMessage,
    );
  }

  /// 保留原始异常并附加堆栈，方便开发者直接定位问题。
  String formatUnexpectedStreamingError(Object error, StackTrace stackTrace) {
    final rawError = error.toString();
    final normalizedError = rawError.trim();
    final header = normalizedError.isEmpty
        ? '请求未完成，请检查网络、API URL 或模型配置。'
        : normalizedError;
    return '$header\n\n```text\n$stackTrace\n```';
  }

  /// 统一将流式错误格式化为面向开发者的详细文本（原始信息 + 堆栈）。
  ///
  /// 不做「傻瓜友好」简化：`LlmException` 附带的协议、请求地址、
  /// 厂商错误码、HTTP 状态码、响应体、源异常与源堆栈都会展开；其余异常
  /// 直接展示 `toString()` + 堆栈。
  String formatStreamingError(Object error, StackTrace stackTrace) {
    if (error is! LlmException) {
      return formatUnexpectedStreamingError(error, stackTrace);
    }

    final buffer = StringBuffer(error.message);
    final protocol = error.protocol;
    if (protocol != null) {
      buffer.write('\n\n协议：${protocol.displayName}');
    }
    final uri = error.uri;
    if (uri != null) {
      buffer.write('\n\n请求地址：$uri');
    }
    final apiErrorCode = error.apiErrorCode;
    if (apiErrorCode != null) {
      buffer.write('\n\nAPI 错误码：$apiErrorCode');
    }
    if (error.statusCode != null) {
      buffer.write('\n\nHTTP 状态码：${error.statusCode}');
    }
    final responseBody = error.responseBody?.trim();
    if (responseBody != null && responseBody.isNotEmpty) {
      buffer.write(
        '\n\n响应体：\n```text\n${_truncateForError(responseBody)}\n```',
      );
    }
    final cause = error.cause;
    if (cause != null) {
      buffer.write('\n\n源异常：${cause.toString().trim()}');
    }
    final causeStack = error.causeStackTrace;
    if (causeStack != null) {
      buffer.write('\n\n```text\n$causeStack\n```');
    } else {
      buffer.write('\n\n```text\n$stackTrace\n```');
    }
    return buffer.toString();
  }

  /// 响应体上限，防止超长错误体撑爆错误卡片。
  static const _maxErrorBodyLength = 4000;

  /// 截断过长文本，超出上限时保留头部并附省略提示。
  static String _truncateForError(String text) {
    if (text.length <= _maxErrorBodyLength) {
      return text;
    }
    final omitted = text.length - _maxErrorBodyLength;
    return '${text.substring(0, _maxErrorBodyLength)}\n…（已截断 $omitted 字符）';
  }
}
