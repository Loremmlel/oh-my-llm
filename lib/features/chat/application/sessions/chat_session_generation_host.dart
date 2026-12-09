import 'dart:async';

import 'package:flutter/foundation.dart' show protected;
import 'package:oh_my_llm/core/llm/llm_reasoning_effort.dart';
import 'package:oh_my_llm/core/llm/llm_usage.dart';
import 'package:oh_my_llm/core/utils/app_utils.dart';
import 'package:oh_my_llm/features/chat/application/generation/chat_generation_contract.dart';
import 'package:oh_my_llm/features/chat/application/generation/chat_generation_coordinator.dart';
import 'package:oh_my_llm/features/chat/application/generation/chat_generation_lifecycle.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_generation_client.dart';
import 'package:oh_my_llm/features/chat/application/requests/chat_request_message_builder.dart';
import 'package:oh_my_llm/features/chat/application/requests/checkpoint_request_context.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_checkpoint_actions.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_message_tree.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_state.dart';
import 'package:oh_my_llm/features/chat/domain/chat_error_messages.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_conversation.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_message.dart';
import 'package:oh_my_llm/features/settings/application/preferences/auto_retry_settings_controller.dart';
import 'package:oh_my_llm/features/settings/application/preferences/trailing_directive_settings_controller.dart';
import 'package:oh_my_llm/features/settings/domain/models/preferences/auto_retry_settings.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/preset_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/models/providers/llm_model_config.dart';

mixin ChatSessionGenerationHost on ChatCheckpointActions
    implements ChatGenerationHost {
  // ── ChatGenerationCoordinator 桥接 ────────────────────────────────────────

  ChatGenerationCoordinator? _generationCoordinator;

  /// 懒初始化协调器：首次发送时才读取 chatClient，避免 build() 阶段触发
  /// chatGenerationClientProvider（连带 appNetworkLogger）在未发送消息的
  /// 场景（如 widget bootstrap）下产生副作用。
  ChatGenerationCoordinator get _coordinator {
    _generationCoordinator ??= ChatGenerationCoordinator(client: chatClient);
    return _generationCoordinator!;
  }

  /// controller 是否已 dispose。host 方法 await 后据此跳过 state 写入。
  bool _disposed = false;
  @override
  bool get sessionsDisposed => _disposed;
  @protected
  void disposeGeneration() {
    _disposed = true;
    _generationCoordinator?.dispose();
  }

  /// 是否占用（阻止新 generation / 会话切换 / 冲突 CRUD）。
  ///
  /// 从 [ChatSessionsState.generation] 的 phase 单向派生，使 attempt 终态后的
  /// durable save 窗口（`finalizing`）仍保持 busy，阻止新 generation 覆盖 run
  /// 字段（不变量 5）。无 generation snapshot 时仅检查点占用生效。
  @override
  bool get sessionBusy {
    if (_generationCoordinator?.hasActive ?? false) {
      return true;
    }
    return (state.generation?.phase.isBusy ?? false) || state.isCheckpointing;
  }

  /// 将 [ChatGenerationProgress] 投影到 state：写入 canonical snapshot 与流式
  /// 增量，并在流式开始时清除错误/空回复标记、在 persistenceFailed 时补齐错误
  /// 文案。派生布尔（isStreaming/isAutoRetryWaiting/autoRetryCount）由
  /// [ChatSessionsState] 从 phase 单向派生，controller 不再单独维护（不变量：
  /// 生命周期状态唯一事实来源）。run 在调 host 前预投影 finalizing/stopping。
  @override
  void projectProgress(ChatGenerationProgress progress) {
    final snapshot = progress.snapshot;
    assert(checkGenerationInvariants(snapshot));
    final phase = snapshot.phase;
    // preparing 也计为「流式形态」：清除上一次的错误与空回复标记，保持停止
    // 按钮可用（ComposerSendButton 的 isStopping 依据派生的 isStreaming）。
    final isStreamingLike =
        phase == ChatGenerationPhase.preparing ||
        phase == ChatGenerationPhase.streaming;
    // persistenceFailed 是终态，但 run 的 _terminal 只投影 phase；错误文字在此
    // 统一补齐，使 save 失败对用户显式可见。
    final isPersistenceFailed = phase == ChatGenerationPhase.persistenceFailed;
    state = state.copyWith(
      generation: snapshot,
      streamingReply: progress.streamingReply,
      clearStreamingReply: progress.streamingReply == null,
      errorMessage: isPersistenceFailed
          ? ChatErrorMessages.persistenceFailed
          : null,
      clearErrorMessage: isStreamingLike,
      clearEmptyReply: isStreamingLike,
    );
  }

  /// 构造 [ChatGenerationCommand] 并交给 coordinator 启动一次 generation。
  /// retry 策略从 settings 一次性快照，等待窗口期内用户改动不影响当前 generation。
  @protected
  Future<void> sendWithOptionalAutoRetry({
    required ChatConversation conversation,
    required LlmModelConfig modelConfig,
    required PresetPrompt? presetPrompt,
    required CheckpointRequestContext requestContext,
    required String? parentMessageId,
    required bool reasoningEnabled,
    required ReasoningEffort reasoningEffort,
    Duration? retryDelay,
  }) async {
    final worldBooks = resolveConversationWorldBooks(conversation);
    final trailingDirective = ref.read(trailingDirectiveSettingsProvider);
    final checked = prepareChatContext(
      worldBooks: worldBooks,
      presetPrompt: presetPrompt,
      conversationMessages: requestContext.tailMessages,
      latestInputMessageId: parentMessageId,
      checkpointChain: requestContext.checkpointChain,
      excludedMessageIds: conversation.excludedMessageIds.toSet(),
      trailingDirective: trailingDirective,
      trailingDirectiveEnabled: conversation.trailingDirectiveEnabled,
    );
    if (checked.hasErrors) {
      setErrorMessage(checked.errorText);
      return;
    }
    final retryPolicy = ChatRetryPolicy.fromSnapshot(
      conversationAutoRetryEnabled: conversation.autoRetryEnabled,
      settings: ref.read(autoRetrySettingsProvider),
    );
    final command = ChatGenerationCommand(
      worldBooks: worldBooks,
      conversation: conversation,
      modelConfig: modelConfig,
      presetPrompt: presetPrompt,
      requestContext: requestContext,
      parentMessageId: parentMessageId,
      reasoningEnabled: reasoningEnabled,
      reasoningEffort: reasoningEffort,
      retryPolicy: retryPolicy,
      trailingDirective: trailingDirective,
      retryDelay: retryDelay,
    );
    await _coordinator.start(command, this);
  }

  /// 停止当前 generation（facade）。
  ///
  /// 无 run 返回当前会话；有 run 记录停止意图并返回同一 completion（幂等）。
  /// preparing/streaming/retryWaiting/finalizing 各阶段的 durable save 与终态
  /// 投影均由 run 的串行路径 + host.stop 统一处理，controller 不再猜阶段。
  Future<ChatConversation?> stopStreaming() async {
    final completion = _coordinator.currentCompletion;
    if (completion == null) {
      // 无 active run：无 snapshot 时派生布尔（isStreaming/isAutoRetryWaiting/
      // autoRetryCount）本就为 false/0，此处仅清除遗留错误标记。
      state = state.copyWith(clearErrorMessage: true);
      return state.activeConversation;
    }
    unawaited(_coordinator.stop());
    return (await completion) ?? state.activeConversation;
  }

  // ── ChatGenerationHost ───────────────────────────────────────────────────

  ChatGenerationRequest? get currentRequest =>
      _coordinator.currentRequest ?? checkpointRequest;

  @override
  Future<ChatPrepareResult> prepare(ChatGenerationCommand command) async {
    // 创建占位 assistant、追加到树、写 state（conversation/streamingReply 业务
    // 字段）、durable pending checkpoint。错误清除由 run 的 preparing 投影统一
    // 提供，此处不写。失败返回 ChatPrepareFailure，run 据此中止、不启动网络。
    final timestamp = DateTime.now();
    final tree = resolveMessageTreeState(command.conversation);
    final assistantParentId =
        command.parentMessageId ?? rootConversationParentId;
    final assistantMessage = ChatMessage(
      id: generateEntityId(),
      role: ChatMessageRole.assistant,
      content: '',
      createdAt: timestamp.add(const Duration(milliseconds: 1)),
      parentId: assistantParentId,
      isStreaming: true,
      assistantModelDisplayName: command.modelConfig.displayName,
      appliedCheckpointTitle: command.requestContext.activeCheckpointTitle,
    );
    final initialTree = appendNodeToTree(
      treeState: tree,
      node: assistantMessage,
      parentId: assistantParentId,
    );
    final streamingConversation = command.conversation.copyWith(
      messageNodes: initialTree.nodes,
      selectedChildByParentId: initialTree.selections,
      updatedAt: timestamp,
      reasoningEnabled: command.reasoningEnabled,
      reasoningEffort: command.reasoningEffort,
    );
    final streamingReply = ChatStreamingReply(
      conversationId: streamingConversation.id,
      assistantMessageId: assistantMessage.id,
    );
    state = state.copyWith(
      conversations: replaceConversation(streamingConversation),
      conversationSummaries: replaceOrAddSummary(
        state.conversationSummaries,
        summaryFromConversation(streamingConversation),
      ),
      streamingReply: streamingReply,
      incrementHistoryRevision: true,
    );
    final pendingError = await saveConversationDurable(streamingConversation);
    if (_disposed) {
      return ChatPrepareFailure(StateError('disposed'));
    }
    if (pendingError != null) {
      return ChatPrepareFailure(pendingError);
    }
    final preparedContext = prepareChatContext(
      worldBooks: command.worldBooks,
      presetPrompt: command.presetPrompt,
      conversationMessages: command.requestContext.tailMessages,
      latestInputMessageId: command.parentMessageId,
      checkpointChain: command.requestContext.checkpointChain,
      excludedMessageIds: command.conversation.excludedMessageIds.toSet(),
      trailingDirective: command.trailingDirective,
      trailingDirectiveEnabled: command.conversation.trailingDirectiveEnabled,
    );
    final request = ChatGenerationRequest(
      target: targetFromModelConfig(command.modelConfig),
      messages: preparedContext.requireMessages(),
      contextDiagnostics: preparedContext.preset.diagnostics,
      presetName: command.presetPrompt?.name ?? '',
      customReasoningTag: command.presetPrompt?.customReasoningTag ?? '',
      reasoningEffort:
          command.reasoningEnabled && command.modelConfig.supportsReasoning
          ? command.reasoningEffort
          : null,
      streamIdleTimeout:
          command.retryPolicy.retryOnTimeout && command.retryPolicy.enabled
          ? command.retryPolicy.timeout
          : null,
    );
    return ChatPrepareSuccess(
      request: request,
      streamingConversation: streamingConversation,
      assistantMessage: assistantMessage,
      streamingReply: streamingReply,
    );
  }

  @override
  Future<ChatAttemptDecision> completeAttempt(
    ChatAttemptSnapshot attempt,
  ) async {
    final streamingConversation = attempt.streamingConversation;
    final assistantMessage = attempt.assistantMessage;
    final streamingReply = attempt.streamingReply;
    final retryPolicy = attempt.retryPolicy;
    ChatAttemptDecision decision;
    switch (attempt.attemptOutcome) {
      case ChatGenerationSuccess(
        :final content,
        :final reasoningContent,
        :final finishReason,
      ):
        final updated = streamingReply.copyWith(
          content: content,
          reasoningContent: reasoningContent,
          finishReason: finishReason,
        );
        replaceStreamingReplyInMemory(updated);
        decision = _finishGenerationSuccess(attempt, updated);
      case ChatGenerationEmptyReply(:final finishReason):
        final updated = streamingReply.copyWith(finishReason: finishReason);
        replaceStreamingReplyInMemory(updated);
        decision = _finishGenerationSuccess(attempt, updated);
      case ChatGenerationFailure(:final error, :final stackTrace):
        await finishGenerationError(
          streamingConversation: streamingConversation,
          streamingReply: streamingReply,
          assistantMessage: assistantMessage,
          error: error,
          stackTrace: stackTrace ?? StackTrace.empty,
        );
        decision = const ChatAttemptRetry();
      case ChatGenerationCancelled():
      case ChatGenerationPersistenceFailure():
        // 不可达：attemptOutcome 只会是 success/empty/failure。
        decision = const ChatAttemptRetry();
    }
    if (_disposed) {
      return ChatAttemptPersistenceFailed(StateError('disposed'));
    }
    final ChatConversation conversation;
    switch (decision) {
      case ChatAttemptSucceed(conversation: final completed) ||
          ChatAttemptOutputRuleFailed(conversation: final completed):
        conversation = completed;
      case ChatAttemptRetry():
        if (_canRetry(retryPolicy, attempt.attempt)) {
          conversation = state.activeConversation;
        } else {
          conversation = _terminalConversation(
            state.activeConversation,
            attempt,
          );
          decision = ChatAttemptGiveUp(_retryExhaustedOutcome(attempt));
        }
      case ChatAttemptGiveUp() || ChatAttemptPersistenceFailed():
        return decision;
    }
    final error = await saveConversationDurable(conversation);
    if (_disposed) return ChatAttemptPersistenceFailed(StateError('disposed'));
    if (error != null) return ChatAttemptPersistenceFailed(error);
    if (decision is ChatAttemptGiveUp && retryPolicy.enabled) {
      state = state.copyWith(
        errorMessage: '自动重试已达上限（${retryPolicy.maxRetryCount} 次），请检查网络或调整重试设置',
        clearErrorMessage: false,
      );
    }
    return decision;
  }

  ChatAttemptDecision _finishGenerationSuccess(
    ChatAttemptSnapshot attempt,
    ChatStreamingReply streamingReply,
  ) {
    final streamingConversation = attempt.streamingConversation;
    final assistantMessage = attempt.assistantMessage;
    // 空回复保留可重试的助手占位。

    if (attempt.attemptOutcome is ChatGenerationEmptyReply &&
        streamingReply.content.trim().isEmpty &&
        streamingReply.reasoningContent.trim().isEmpty) {
      final cleanedTree = resolveMessageTreeState(streamingConversation);
      final nextTree = replaceAssistantMessageInTree(
        treeState: cleanedTree,
        assistantMessageId: assistantMessage.id,
        nextContent: '',
        nextReasoningContent: '',
        isStreaming: false,
        finishReason: streamingReply.finishReason,
      );
      final cleanedConversation = mergeStreamingResultIntoActive(
        streamingConversation: streamingConversation,
        messageNodes: nextTree.nodes,
        selectedChildByParentId: nextTree.selections,
      );
      state = state.copyWith(
        conversations: replaceConversation(cleanedConversation),
        conversationSummaries: replaceOrAddSummary(
          state.conversationSummaries,
          summaryFromConversation(cleanedConversation),
        ),
        emptyReplyAssistantId: assistantMessage.id,
        errorMessage: ChatErrorMessages.emptyReply,
        errorMessageAssistantId: assistantMessage.id,
        clearStreamingReply: true,
        incrementHistoryRevision: true,
      );
      // durable save 由 completeAttempt 统一 await。
      return const ChatAttemptRetry();
    }

    // 正常或异常结束时，输出规则清空正文都按规则错误处理。
    final processedContent = applyOutputProcessing(streamingReply.content);
    if (processedContent.trim().isEmpty &&
        streamingReply.content.trim().isNotEmpty) {
      final cleanedTree = resolveMessageTreeState(streamingConversation);
      final nextTree = replaceAssistantMessageInTree(
        treeState: cleanedTree,
        assistantMessageId: assistantMessage.id,
        nextContent: '',
        nextReasoningContent: streamingReply.reasoningContent,
        isStreaming: false,
        finishReason: streamingReply.finishReason,
      );
      final cleanedConversation = mergeStreamingResultIntoActive(
        streamingConversation: streamingConversation,
        messageNodes: nextTree.nodes,
        selectedChildByParentId: nextTree.selections,
      );
      state = state.copyWith(
        conversations: replaceConversation(cleanedConversation),
        conversationSummaries: replaceOrAddSummary(
          state.conversationSummaries,
          summaryFromConversation(cleanedConversation),
        ),
        errorMessage: ChatErrorMessages.outputRuleEmptied,
        errorMessageAssistantId: assistantMessage.id,
        clearStreamingReply: true,
        incrementHistoryRevision: true,
      );
      // durable save 由 completeAttempt 统一 await。
      return ChatAttemptOutputRuleFailed(
        _terminalConversation(cleanedConversation, attempt),
        ChatGenerationFailure(
          generationId: attempt.generationId,
          attempt: attempt.attempt,
          error: ChatErrorMessages.outputRuleEmptied,
        ),
      );
    }

    if (attempt.retryPolicy.enabled &&
        attempt.retryPolicy.retryOnAbnormalFinishReason &&
        isAbnormalFinishReason(streamingReply.finishReason)) {
      // 异常结束时保留本次输出供重试或终止。
      final abnormalTree = resolveMessageTreeState(streamingConversation);
      final nextTree = replaceAssistantMessageInTree(
        treeState: abnormalTree,
        assistantMessageId: assistantMessage.id,
        nextContent: processedContent,
        nextReasoningContent: streamingReply.reasoningContent,
        isStreaming: false,
        finishReason: streamingReply.finishReason,
      );
      final abnormalConversation = mergeStreamingResultIntoActive(
        streamingConversation: streamingConversation,
        messageNodes: nextTree.nodes,
        selectedChildByParentId: nextTree.selections,
      );
      state = state.copyWith(
        conversations: replaceConversation(abnormalConversation),
        conversationSummaries: replaceOrAddSummary(
          state.conversationSummaries,
          summaryFromConversation(abnormalConversation),
        ),
        errorMessage:
            '模型返回异常停止原因（finish_reason: ${streamingReply.finishReason}），正在自动重试...',
        errorMessageAssistantId: assistantMessage.id,
        clearStreamingReply: true,
        incrementHistoryRevision: true,
      );
      // durable save 由 completeAttempt 统一 await。
      return const ChatAttemptRetry();
    }

    // 正常完成
    final streamingContent = streamingReply.copyWith(content: processedContent);
    final streamingTree = applyStreamingReplyToConversation(
      conversation: streamingConversation,
      streamingReply: streamingContent,
      isStreaming: false,
    );
    final completedConversation = mergeStreamingResultIntoActive(
      streamingConversation: streamingConversation,
      messageNodes: streamingTree.messageNodes,
      selectedChildByParentId: streamingTree.selectedChildByParentId,
    );
    state = state.copyWith(
      conversations: replaceConversation(completedConversation),
      conversationSummaries: replaceOrAddSummary(
        state.conversationSummaries,
        summaryFromConversation(completedConversation),
      ),
      clearStreamingReply: true,
      incrementHistoryRevision: true,
    );
    // durable save 由 completeAttempt 统一 await。
    return ChatAttemptSucceed(
      _terminalConversation(completedConversation, attempt),
    );
  }

  @override
  Future<ChatStopDecision> stop(ChatPartialSnapshot partial) async {
    final streamingReply =
        partial.streamingReply?.copyWith(
          content: partial.content,
          reasoningContent: partial.reasoning,
        ) ??
        ChatStreamingReply(
          conversationId: partial.streamingConversation.id,
          assistantMessageId: partial.assistantMessage.id,
        );
    final stoppedConversation = _withAssistantTokenUsage(
      buildConversationAfterStreamingInterrupt(
        conversation: state.activeConversation,
        streamingReply: streamingReply,
      ),
      partial.assistantMessage.id,
      partial.usage,
    );
    final assistantMessageId = streamingReply.assistantMessageId;
    final isEmpty =
        partial.content.trim().isEmpty && partial.reasoning.trim().isEmpty;
    final shouldMarkEmptyReply = isEmpty;
    // 派生布尔（isStreaming/isAutoRetryWaiting/autoRetryCount）由 stopping phase
    // 单向派生归位，此处只写终态业务字段（conversation/错误/空回复标记）与清流式
    // reply（停止后不再流式渲染）。
    state = state.copyWith(
      conversations: replaceConversation(stoppedConversation),
      conversationSummaries: replaceOrAddSummary(
        state.conversationSummaries,
        summaryFromConversation(stoppedConversation),
      ),
      clearStreamingReply: true,
      incrementHistoryRevision: true,
      emptyReplyAssistantId: shouldMarkEmptyReply ? assistantMessageId : null,
      errorMessage: shouldMarkEmptyReply
          ? ChatErrorMessages.stoppedByUser
          : null,
      errorMessageAssistantId: shouldMarkEmptyReply ? assistantMessageId : null,
      clearErrorMessage: !shouldMarkEmptyReply,
      clearEmptyReply: !shouldMarkEmptyReply,
    );
    final error = await saveConversationDurable(stoppedConversation);
    if (_disposed) {
      return ChatStopPersistenceFailed(StateError('disposed'));
    }
    if (error != null) {
      return ChatStopPersistenceFailed(error);
    }
    return ChatStopCancelled(stoppedConversation);
  }

  ChatConversation _terminalConversation(
    ChatConversation conversation,
    ChatAttemptSnapshot attempt,
  ) {
    final result = _withAssistantTokenUsage(
      conversation,
      attempt.assistantMessage.id,
      attempt.usage,
    );
    state = state.copyWith(conversations: replaceConversation(result));
    return result;
  }

  ChatConversation _withAssistantTokenUsage(
    ChatConversation conversation,
    String assistantMessageId,
    LlmUsage? usage,
  ) {
    if (usage == null) return conversation;
    return conversation.copyWith(
      messageNodes: [
        for (final message in conversation.messageNodes)
          if (message.id == assistantMessageId)
            message.copyWith(tokenUsage: usage)
          else
            message,
      ],
    );
  }

  /// 是否还能再重试一次（移植自旧 _GenerationHandle.scheduleRetry 的上限判定）。
  bool _canRetry(ChatRetryPolicy policy, int attempt) {
    if (!policy.enabled) return false;
    if (policy.maxRetryCount > 0 && attempt >= policy.maxRetryCount) {
      return false;
    }
    return true;
  }

  /// retry 耗尽时的终态 outcome：异常 finish（Success）转 Failure，其余原样保留
  /// （移植自旧 _retryExhaustedOutcome）。
  ChatGenerationOutcome _retryExhaustedOutcome(ChatAttemptSnapshot attempt) {
    final outcome = attempt.attemptOutcome;
    if (outcome is ChatGenerationSuccess) {
      return ChatGenerationFailure(
        generationId: outcome.generationId,
        attempt: outcome.attempt,
        error: '模型返回异常停止原因（finish_reason: ${outcome.finishReason}），自动重试已达上限',
      );
    }
    return outcome;
  }
}
