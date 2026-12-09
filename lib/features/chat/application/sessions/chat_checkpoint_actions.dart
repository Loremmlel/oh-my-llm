import 'dart:async';

import 'package:flutter/foundation.dart' show protected;
import 'package:oh_my_llm/core/llm/llm_client.dart';
import 'package:oh_my_llm/core/llm/llm_event.dart';
import 'package:oh_my_llm/core/llm/llm_reasoning_effort.dart';
import 'package:oh_my_llm/core/utils/app_utils.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_generation_client.dart';
import 'package:oh_my_llm/features/chat/application/requests/checkpoint_request_context.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_controller_streaming.dart';
import 'package:oh_my_llm/features/chat/domain/chat_error_messages.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_checkpoint.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/memory_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/models/providers/llm_model_config.dart';

mixin ChatCheckpointActions on ChatSessionsControllerStreaming {
  @protected
  bool get sessionBusy;
  @protected
  bool get sessionsDisposed;
  ChatGenerationRequest? _checkpointRequest;
  @protected
  ChatGenerationRequest? get checkpointRequest => _checkpointRequest;
  ChatGenerationClient get chatClient => ref.read(chatGenerationClientProvider);

  /// 基于当前上下文创建一个新的检查点。
  Future<ChatCheckpoint> createCheckpoint({
    required LlmModelConfig modelConfig,
    required MemoryPrompt memoryPrompt,
    required bool reasoningEnabled,
    required ReasoningEffort reasoningEffort,
    String? sourceCheckpointId,
  }) async {
    if (sessionBusy) {
      throw const LlmException(ChatErrorMessages.busy);
    }

    final currentConversation = state.activeConversation;
    final presetPrompt = resolvePresetPrompt(currentConversation);
    final sourceContext = resolveCheckpointRequestContext(
      checkpoints: currentConversation.checkpoints,
      selectedCheckpointId: sourceCheckpointId,
      conversationMessages: currentConversation.messages,
    );
    if (sourceCheckpointId != null && sourceContext.checkpointChain.isEmpty) {
      throw const LlmException(ChatErrorMessages.incompatibleCheckpoint);
    }

    final summaryMessages = sourceCheckpointId == null
        ? currentConversation.messages
        : sourceContext.tailMessages;
    if (summaryMessages.isEmpty) {
      throw const LlmException(ChatErrorMessages.noCheckpointContext);
    }

    state = state.copyWith(
      isCheckpointing: true,
      clearErrorMessage: true,
      clearEmptyReply: true,
    );
    try {
      final prepared = prepareCheckpointSummaryContext(
        memoryPrompt: memoryPrompt,
        conversationMessages: summaryMessages,
        checkpointChain: sourceContext.checkpointChain,
        presetPrompt: presetPrompt,
        worldBooks: resolveConversationWorldBooks(currentConversation),
        excludedMessageIds: currentConversation.excludedMessageIds.toSet(),
      );
      final request = ChatGenerationRequest(
        target: targetFromModelConfig(modelConfig),
        messages: prepared.requireMessages(),
        contextDiagnostics: prepared.preset.diagnostics,
        presetName: presetPrompt?.name ?? '',
        customReasoningTag: presetPrompt?.customReasoningTag ?? '',
        reasoningEffort: reasoningEnabled && modelConfig.supportsReasoning
            ? reasoningEffort
            : null,
      );
      _checkpointRequest = request;
      final result = await collectLlmResult(chatClient(request));
      final checkpointContent = result.content.trim();
      if (checkpointContent.isEmpty) {
        throw const LlmException('模型没有返回可用的检查点内容。');
      }

      final now = DateTime.now();
      final nextCheckpoint = ChatCheckpoint(
        id: generateEntityId(),
        title: buildNextCheckpointTitle(currentConversation.checkpoints),
        content: checkpointContent,
        createdAt: now,
        parentCheckpointId: sourceContext.activeCheckpoint?.id,
        coveredUntilMessageId: currentConversation.messages.lastOrNull?.id,
        sourceMemoryPromptName: memoryPrompt.name,
      );
      final nextConversation = currentConversation.copyWith(
        checkpoints: [...currentConversation.checkpoints, nextCheckpoint],
        updatedAt: now,
      );

      await saveConversation(nextConversation);
      if (sessionsDisposed) return nextCheckpoint;
      state = state.copyWith(
        conversations: replaceConversation(nextConversation),
        conversationSummaries: replaceOrAddSummary(
          state.conversationSummaries,
          summaryFromConversation(nextConversation),
        ),
        isCheckpointing: false,
        clearErrorMessage: true,
        clearEmptyReply: true,
        incrementHistoryRevision: true,
      );
      return nextCheckpoint;
    } catch (_) {
      if (!sessionsDisposed) state = state.copyWith(isCheckpointing: false);
      rethrow;
    } finally {
      _checkpointRequest = null;
    }
  }

  @protected
  ChatGenerationRequestTarget targetFromModelConfig(
    LlmModelConfig modelConfig,
  ) {
    return ChatGenerationRequestTarget(
      protocol: modelConfig.apiProtocol,
      endpoint: modelConfig.apiUrl.trim(),
      apiKey: modelConfig.apiKey,
      model: modelConfig.modelName,
      supportsImageInput: modelConfig.supportsImageInput,
    );
  }
}
