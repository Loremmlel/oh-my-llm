import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/features/chat/application/composer/composer_collapsed_controller.dart';
import 'package:oh_my_llm/features/chat/application/composer/composer_draft_controller.dart';
import 'package:oh_my_llm/features/chat/application/favorites/chat_favorites_facade.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_controller.dart';
import 'package:oh_my_llm/features/chat/application/workspace/chat_workspace_composer_state.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_conversation.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_message.dart';
import 'package:oh_my_llm/features/settings/application/preferences/chat_defaults_controller.dart';
import 'package:oh_my_llm/features/settings/application/preferences/trailing_directive_settings_controller.dart';
import 'package:oh_my_llm/features/settings/application/prompts/fixed_prompt_sequences_controller.dart';
import 'package:oh_my_llm/features/settings/application/prompts/template_prompts_controller.dart';
import 'package:oh_my_llm/features/settings/application/providers/llm_model_configs_controller.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/preset_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/template_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/models/providers/llm_model_config.dart';
import 'package:oh_my_llm/features/settings/domain/models/providers/llm_provider_config.dart';

export 'package:oh_my_llm/features/chat/application/workspace/chat_workspace_composer_state.dart';

/// 消息面板的不可变显示快照，只含既有 owner 的投影值。
class ChatWorkspaceMessagesState extends Equatable {
  const ChatWorkspaceMessagesState({
    required this.conversation,
    required this.structureConversation,
    required this.messages,
    required this.userMessages,
    required this.hasModels,
    required this.isBusy,
    required this.errorMessage,
    required this.errorMessageAssistantId,
    required this.emptyReplyAssistantId,
    required this.errorModelDisplayName,
    required this.autoRetryCount,
    required this.favoritedAssistantContents,
  });

  final ChatConversation conversation;

  /// 不含流式正文覆盖的稳定消息树，仅用于版本关系等结构计算。
  final ChatConversation structureConversation;

  /// activeConversation 已合并 streaming reply 的可见消息。
  final List<ChatMessage> messages;
  final List<ChatMessage> userMessages;
  final bool hasModels;
  final bool isBusy;
  final String? errorMessage;
  final String? errorMessageAssistantId;
  final String? emptyReplyAssistantId;
  final String errorModelDisplayName;
  final int autoRetryCount;
  final Set<String> favoritedAssistantContents;

  @override
  List<Object?> get props => [
    conversation,
    structureConversation,
    messages,
    userMessages,
    hasModels,
    isBusy,
    errorMessage,
    errorMessageAssistantId,
    emptyReplyAssistantId,
    errorModelDisplayName,
    autoRetryCount,
    favoritedAssistantContents,
  ];
}

// ── 纯 resolver（可单测）───────────────────────────────────────────────────

/// conversation 选中模型 → remembered default → 首模型 的 fallback 顺序。
LlmModelConfig? resolveSelectedModel({
  required List<LlmModelConfig> modelConfigs,
  required String? selectedModelId,
  required String? rememberedModelId,
}) {
  if (modelConfigs.isEmpty) return null;
  final conversationSelected = modelConfigs
      .where((config) => config.id == selectedModelId)
      .firstOrNull;
  if (conversationSelected != null) return conversationSelected;
  final rememberedSelected = modelConfigs
      .where((config) => config.id == rememberedModelId)
      .firstOrNull;
  if (rememberedSelected != null) return rememberedSelected;
  return modelConfigs.first;
}

String? resolveSelectedProviderId({
  required List<LlmProviderConfig> providers,
  required LlmModelConfig? selectedModel,
}) {
  if (providers.isEmpty) return null;
  if (selectedModel != null &&
      providers.any((p) => p.id == selectedModel.providerId)) {
    return selectedModel.providerId;
  }
  return providers.first.id;
}

TemplatePrompt? resolveSelectedTemplatePrompt(
  List<TemplatePrompt> templatePrompts,
  String? selectedTemplatePromptId,
) {
  if (selectedTemplatePromptId == null) return null;
  return templatePrompts
      .where((templatePrompt) => templatePrompt.id == selectedTemplatePromptId)
      .firstOrNull;
}

/// 预设 Prompt 解析：null / sentinel / ID 无效均视为未选。
PresetPrompt? resolveSelectedPresetPrompt(
  List<PresetPrompt> presetPrompts,
  String? selectedPresetPromptId,
) {
  if (selectedPresetPromptId == null ||
      selectedPresetPromptId == noPresetPromptSelectedId) {
    return null;
  }
  return presetPrompts
      .where((prompt) => prompt.id == selectedPresetPromptId)
      .firstOrNull;
}

// ── derived provider ───────────────────────────────────────────────────────

/// 当前活动会话中已收藏的助手正文。
///
/// 只依赖 canonical 会话和收藏 revision；流式 chunk 不会触发 SQLite 查询。
final chatFavoritedAssistantContentsProvider = Provider<Set<String>>((ref) {
  final conversation = ref.watch(activeBaseConversationProvider);
  final facade = ref.watch(chatFavoritesFacadeProvider);
  final assistantContents = {
    for (final message in conversation.messages)
      if (message.role == ChatMessageRole.assistant &&
          message.content.isNotEmpty)
        message.content,
  };
  return Set.unmodifiable(
    facade.favoritedAssistantContentsFor(assistantContents),
  );
});

/// 当前 canonical 路径中的用户消息，只在消息树结构变化时重算。
final _activeBaseUserMessagesProvider = Provider<List<ChatMessage>>((ref) {
  final conversation = ref.watch(activeBaseConversationProvider);
  return List.unmodifiable(
    conversation.messages.where(
      (message) => message.role == ChatMessageRole.user,
    ),
  );
});

/// composer 的低频只读快照，不依赖流式回复正文。
final chatWorkspaceComposerReadModelProvider =
    Provider<ChatWorkspaceComposerReadModel>((ref) {
      final conversation = ref.watch(activeBaseConversationProvider);
      final isStreaming = ref.watch(isChatStreamingProvider);
      final isAutoRetryWaiting = ref.watch(
        chatSessionsProvider.select((state) => state.isAutoRetryWaiting),
      );
      final isBusy = ref.watch(isChatBusyProvider);
      final rememberedSelections = ref.watch(chatDefaultsProvider);
      final fixedPromptSequences = ref.watch(fixedPromptSequencesProvider);
      final modelProviders = ref.watch(llmProviderConfigsProvider);
      final modelConfigs = ref.watch(llmModelConfigsProvider);
      final templatePrompts = ref.watch(templatePromptsProvider);
      final activeConversationId = ref.watch(activeConversationIdProvider);
      final selectedTemplatePromptId = ref.watch(
        composerTemplateSelectionProvider(activeConversationId),
      );
      final isComposerCollapsed = ref.watch(composerCollapsedProvider);
      final hasTrailingDirectiveContent = ref.watch(
        trailingDirectiveSettingsProvider.select((s) => s.hasContent),
      );
      final selectedModel = resolveSelectedModel(
        modelConfigs: modelConfigs,
        selectedModelId: conversation.selectedModelId,
        rememberedModelId: rememberedSelections.defaultModelId,
      );
      final selectableProviders = modelProviders
          .where((provider) => provider.models.isNotEmpty)
          .toList(growable: false);
      final selectedProviderId = resolveSelectedProviderId(
        providers: selectableProviders,
        selectedModel: selectedModel,
      );
      final selectableModels = selectedProviderId == null
          ? const <LlmModelConfig>[]
          : modelConfigs
                .where((config) => config.providerId == selectedProviderId)
                .toList(growable: false);
      final selectedTemplatePrompt = resolveSelectedTemplatePrompt(
        templatePrompts,
        selectedTemplatePromptId,
      );
      final activeMessages = conversation.messages;
      final excludedVisibleMessageCount = activeMessages
          .where((message) => conversation.isMessageExcluded(message.id))
          .length;
      final supportsReasoning = selectedModel?.supportsReasoning ?? false;

      return ChatWorkspaceComposerReadModel(
        modelProviders: List.unmodifiable(selectableProviders),
        modelConfigs: List.unmodifiable(selectableModels),
        selectedProviderId: selectedProviderId,
        selectedModel: selectedModel,
        templatePrompts: List.unmodifiable(templatePrompts),
        selectedTemplatePrompt: selectedTemplatePrompt,
        fixedPromptSequences: List.unmodifiable(fixedPromptSequences),
        isComposerCollapsed: isComposerCollapsed,
        reasoningEnabled: supportsReasoning && conversation.reasoningEnabled,
        reasoningEffort: conversation.reasoningEffort,
        supportsReasoning: supportsReasoning,
        autoRetryEnabled: conversation.autoRetryEnabled,
        trailingDirectiveEnabled: conversation.trailingDirectiveEnabled,
        hasTrailingDirectiveContent: hasTrailingDirectiveContent,
        isBusy: isBusy,
        isStreaming: isStreaming,
        isAutoRetryWaiting: isAutoRetryWaiting,
        excludedMessageCount: excludedVisibleMessageCount,
        usageSummary: conversation.usageSummary,
      );
    });

/// 消息区域的高频只读快照；每个流式 chunk 仅使此 provider 的消费方重建。
final chatWorkspaceMessagesStateProvider = Provider<ChatWorkspaceMessagesState>(
  (ref) {
    final conversation = ref.watch(activeChatConversationProvider);
    final structureConversation = ref.watch(activeBaseConversationProvider);
    final composer = ref.watch(chatWorkspaceComposerReadModelProvider);
    final activeMessages = conversation.messages;
    final userMessages = ref.watch(_activeBaseUserMessagesProvider);

    return ChatWorkspaceMessagesState(
      conversation: conversation,
      structureConversation: structureConversation,
      messages: activeMessages,
      userMessages: userMessages,
      hasModels: composer.modelConfigs.isNotEmpty,
      isBusy: ref.watch(isChatBusyProvider),
      errorMessage: ref.watch(chatErrorMessageProvider),
      errorMessageAssistantId: ref.watch(chatErrorMessageAssistantIdProvider),
      emptyReplyAssistantId: ref.watch(chatEmptyReplyAssistantIdProvider),
      errorModelDisplayName: composer.selectedModel?.displayName ?? '模型',
      autoRetryCount: ref.watch(
        chatSessionsProvider.select((state) => state.autoRetryCount),
      ),
      favoritedAssistantContents: ref.watch(
        chatFavoritedAssistantContentsProvider,
      ),
    );
  },
);
