import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/navigation/app_destination.dart';
import 'package:oh_my_llm/app/shell/app_shell_scaffold.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_adaptive_actions.dart';
import 'package:oh_my_llm/core/widgets/long_text_editing_controller.dart';
import 'package:oh_my_llm/core/widgets/notification_bubble/notification_bubble_data.dart';
import 'package:oh_my_llm/core/widgets/notification_bubble/notification_bubble_provider.dart';
import 'package:oh_my_llm/features/chat/application/composer/chat_composer_command.dart';
import 'package:oh_my_llm/features/chat/application/composer/composer_collapsed_controller.dart';
import 'package:oh_my_llm/features/chat/application/composer/composer_draft_controller.dart';
import 'package:oh_my_llm/features/chat/application/favorites/chat_favorites_facade.dart';
import 'package:oh_my_llm/features/chat/application/requests/chat_image_input_policy.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_message_tree.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_controller.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_conversation.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_image_attachment.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_message.dart';
import 'package:oh_my_llm/features/chat/presentation/chat_context_dialog.dart';
import 'package:oh_my_llm/features/chat/presentation/chat_image_import_controller.dart';
import 'package:oh_my_llm/features/chat/presentation/chat_message_edit_transaction.dart';
import 'package:oh_my_llm/features/chat/presentation/chat_scroll_controller.dart';
import 'package:oh_my_llm/features/chat/presentation/chat_template_controllers.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/widgets.dart';
import 'package:oh_my_llm/features/settings/application/prompts/preset_prompts_controller.dart';
import 'package:oh_my_llm/features/settings/application/prompts/template_prompts_controller.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/fixed_prompt_sequence.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/preset_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/models/providers/llm_model_config.dart';

/// 聊天页入口，负责把会话状态、输入框和侧栏组合成完整页面。
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, this.initialConversationId});

  /// 路由 query 传入的可选会话 ID；trim 后为空或无效时静默 no-op，
  /// 不显示恢复 UI，也不持久化该 query 参数。
  final String? initialConversationId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

/// 聊天页状态层，处理滚动同步、锚点定位和编辑弹窗等页面级交互。
class _ChatScreenState extends ConsumerState<ChatScreen> {
  late final LongTextEditingController _messageController;
  late final FocusNode _messageFocusNode;
  late final ChatScrollController _scroll;
  Size? _windowSize;
  String? _selectedFixedPromptSequenceId;
  int _selectedFixedPromptStepIndex = 0;

  /// 正在以编程方式把 composer draft 投影到 body/variable controllers，
  /// 期间抑制 listener 回写，避免 build/恢复时把 input 值写回 provider。
  bool _isApplyingComposerDraft = false;

  late final _templates = ChatTemplateControllers(
    ref,
    onChanged: _onTemplateVariableChanged,
    isEditing: () => _edit.messageId != null,
  );
  late final _edit = ChatMessageEditTransaction(ref);
  late final _images = ChatImageImportController(
    ref,
    currentDraft: _currentImageDraft,
    setImages: _setImages,
    refresh: () => setState(() {}),
    focusAfterImport: (clipboard) {
      if (clipboard || !AppBreakpoints.isCompactShell(context)) {
        _messageFocusNode.requestFocus();
      }
    },
  );
  ComposerDraft _currentImageDraft() =>
      _edit.draft ?? _restoreDraftFor(ref.read(activeConversationIdProvider));

  void _setImages(List<ChatImageAttachment> images) {
    final draft = _currentImageDraft().copyWith(images: images);
    if (_edit.messageId != null) {
      setState(() => _edit.draft = draft);
    } else {
      ref
          .read(composerDraftProvider.notifier)
          .replaceDraft(ref.read(activeConversationIdProvider), draft);
    }
  }

  KeyEventResult _handleComposerKey(FocusNode node, KeyEvent event) {
    if (event.logicalKey == LogicalKeyboardKey.keyV &&
        (HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed) &&
        !HardwareKeyboard.instance.isShiftPressed &&
        !(_messageController.value.composing.isValid &&
            !_messageController.value.composing.isCollapsed)) {
      if (event is KeyDownEvent) unawaited(_pasteIntoComposer());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _pasteIntoComposer() async {
    final before = _messageController.value;
    final operation = _images.generation + 1;
    final conversationId = ref.read(activeConversationIdProvider);
    final editId = _edit.messageId;
    if (await _images.importImages(clipboard: true)) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    // 异步读取期间切换会话、编辑或继续输入，不把旧剪贴板结果插入新草稿。
    if (!mounted ||
        operation != _images.generation ||
        ref.read(activeConversationIdProvider) != conversationId ||
        _edit.messageId != editId ||
        _messageController.value != before ||
        data?.text == null) {
      return;
    }
    final selection = before.selection.isValid
        ? before.selection
        : TextSelection.collapsed(offset: before.text.length);
    final text = data!.text!;
    _messageController.value = TextEditingValue(
      text: before.text.replaceRange(selection.start, selection.end, text),
      selection: TextSelection.collapsed(offset: selection.start + text.length),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    if (_windowSize != null && _windowSize != size) {
      _scroll.markWindowResize();
    }
    _windowSize = size;
  }

  @override
  void initState() {
    super.initState();
    _messageController = LongTextEditingController();
    _messageFocusNode = FocusNode(onKeyEvent: _handleComposerKey);
    _scroll = ChatScrollController();
    _scheduleInitialConversationSelection(widget.initialConversationId);
    _scroll.itemPositionsListener.itemPositions.addListener(
      _scroll.handleVisibleItemsChanged,
    );
    _messageController.addListener(_onBodyChanged);
    ref.listenManual(activeBaseConversationProvider, (_, conversation) {
      final activeMessages = conversation.messages;
      final userMessages = activeMessages
          .where((m) => m.role == ChatMessageRole.user)
          .toList(growable: false);
      final pendingScrollId = ref
          .read(chatSessionsProvider)
          .pendingScrollToMessageId;
      // 先读取旧视口是否位于底部，再替换消息元数据；这样 canonical 尾节点
      // 新增时可以一次性定位，而流式正文覆盖因 ID 不变不会追底。
      _scroll.scheduleConversationScroll(
        conversationId: conversation.id,
        lastMessageId: activeMessages.isEmpty ? null : activeMessages.last.id,
        skipJumpToBottom: pendingScrollId != null,
      );
      _scroll.cacheVisibleMessageMetadata(activeMessages, userMessages);
    }, fireImmediately: true);
    ref.listenManual(
      chatSessionsProvider.select((s) => s.pendingScrollToMessageId),
      (_, pendingScrollId) {
        if (pendingScrollId != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) async {
            if (!mounted) return;
            await _scrollToMessage(pendingScrollId);
            if (!mounted) return;
            if (ref.read(chatSessionsProvider).pendingScrollToMessageId ==
                pendingScrollId) {
              ref
                  .read(chatSessionsProvider.notifier)
                  .clearPendingScrollToMessageId();
            }
          });
        }
      },
      fireImmediately: true,
    );
    ref.listenManual(templatePromptsProvider, (_, templates) {
      final draft = _currentImageDraft();
      _templates.sync(
        resolveSelectedTemplatePrompt(
          templates,
          draft.selectedTemplatePromptId,
        ),
        draft: draft,
      );
    });
    ref.listenManual(
      chatWorkspaceComposerReadModelProvider.select(
        (s) => s.selectedTemplatePrompt,
      ),
      (_, template) {
        if (_edit.messageId == null) {
          _templates.sync(template, draft: _currentImageDraft());
        }
      },
      fireImmediately: true,
    );
    // 会话切换时丢弃页面编辑事务（旧会话 session draft 保持原值），再把目标
    // draft 投影到 page controllers。fireImmediately 统一首次挂载与会话切换为
    // 一个路径；controller 赋值需在首帧后（避免帧内副作用），用带 mounted 与
    // conversationId 校验的 post-frame 调度。
    ref.listenManual<String>(activeConversationIdProvider, (prev, next) {
      // 切换即丢弃编辑事务；旧会话的 session draft 从未被编辑写入，保持原值。
      if (prev != null) {
        setState(() {
          _images.invalidate();
          _edit.clear();
        });
      }
      final draft = _restoreDraftFor(next);
      _templates.sync(
        resolveSelectedTemplatePrompt(
          ref.read(templatePromptsProvider),
          draft.selectedTemplatePromptId,
        ),
        draft: draft,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final currentId = ref.read(activeConversationIdProvider);
        if (currentId != next) return; // 会话已再次切换，丢弃
        _applyDraftToControllers(_restoreDraftFor(next));
      });
    }, fireImmediately: true);
  }

  @override
  void didUpdateWidget(ChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 同一路由仅 query 变化时由 GoRouter 原地更新本 widget（不经 initState），
    // 只有 ID 变化才重新调度一次 post-frame 选择。比较用 trim 后的值，
    // 与 _scheduleInitialConversationSelection 的消费语义一致，纯空白变化
    // （如 'conv-a' -> ' conv-a '）不触发冗余重新选中。
    if (oldWidget.initialConversationId?.trim() !=
        widget.initialConversationId?.trim()) {
      _scheduleInitialConversationSelection(widget.initialConversationId);
    }
  }

  @override
  void dispose() {
    _messageController.removeListener(_onBodyChanged);
    _messageFocusNode.dispose();
    _messageController.dispose();
    _templates.dispose();
    _scroll.itemPositionsListener.itemPositions.removeListener(
      _scroll.handleVisibleItemsChanged,
    );
    _scroll.dispose();
    super.dispose();
  }

  /// 路由深链会话选择：仅当 trim 后非空时调度一次 post-frame 选择。
  ///
  /// 回调校验 mounted 后调用既有 [selectConversation]；空白 ID 不调度，
  /// 无效 ID 由 selectConversation 静默 no-op。
  void _scheduleInitialConversationSelection(String? rawId) {
    final id = rawId?.trim() ?? '';
    if (id.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(chatSessionsProvider.notifier).selectConversation(id);
    });
  }

  /// 从 Provider 读回内存草稿（仅恢复用）。
  ComposerDraft _restoreDraftFor(String conversationId) {
    return ref.read(composerDraftProvider.notifier).draftFor(conversationId);
  }

  /// 进入会话时把 [effectiveDraft] 投影到 body/template variable controllers。
  ///
  /// 编程赋值期间用一个 guard 抑制所有 listener 回写 Provider，避免帧内副作用。
  void _applyDraftToControllers(ComposerDraft effectiveDraft) {
    _isApplyingComposerDraft = true;
    _messageController.loadText(effectiveDraft.body);
    _messageController.selection = TextSelection.collapsed(
      offset: _messageController.text.length,
    );
    final template = resolveSelectedTemplatePrompt(
      ref.read(templatePromptsProvider),
      effectiveDraft.selectedTemplatePromptId,
    );
    _templates.sync(template, draft: effectiveDraft);
    _isApplyingComposerDraft = false;
  }

  void _onBodyChanged() {
    if (_isApplyingComposerDraft) return;
    if (_edit.messageId != null) {
      // 编辑中只写页面本地草稿，绝不污染会话级 draft。
      _edit.draft = (_edit.draft ?? ComposerDraft.empty).copyWith(
        body: _messageController.textForSave(),
      );
      return;
    }
    final conversationId = ref.read(activeConversationIdProvider);
    if (conversationId.isEmpty) return;
    ref
        .read(composerDraftProvider.notifier)
        .setBody(conversationId, _messageController.textForSave());
  }

  String? _activeConversationIdOrNull() {
    final id = ref.read(activeConversationIdProvider);
    return id.isEmpty ? null : id;
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  /// 构建聊天页的整体布局与交互入口。
  Widget build(BuildContext context) {
    // 页面只监听 canonical 会话和低频 composer 快照。流式正文由工作区内的
    // 独立 Consumer 消费，避免带动 AppShell、侧栏和输入区重建。
    final conversation = ref.watch(activeBaseConversationProvider);
    final composerReadModel = ref.watch(chatWorkspaceComposerReadModelProvider);
    final activeConversationId = ref.watch(activeConversationIdProvider);
    final draftImages = ref.watch(
      composerDraftProvider.select(
        (state) =>
            state.draftsByConversationId[activeConversationId]?.images ??
            const <ChatImageAttachment>[],
      ),
    );
    final isBusy = composerReadModel.isBusy;
    final selectedModel = composerReadModel.selectedModel;
    final supportsReasoning = composerReadModel.supportsReasoning;
    // 预设 Prompt 只用于动作区/对话框（检查点、发送），不属于 read-model，
    // 仍在页面按 build 快照解析，避免回调触发时使用与 build 时不同的预设。
    final presetPrompts = ref.watch(presetPromptsProvider);
    final selectedPresetPrompt = resolveSelectedPresetPrompt(
      presetPrompts,
      conversation.selectedPresetPromptId,
    );
    // 页面编辑草稿为空时用会话级草稿；编辑中覆盖模板选择由 compose 完成。
    final editingDraft = _edit.draft ?? ComposerDraft.empty;
    final imageInputBlocked = isChatImageInputBlocked(
      supportsImageInput: selectedModel?.supportsImageInput ?? false,
      conversation: conversation,
      draftImages: _edit.draft?.images ?? draftImages,
      editingMessageId: _edit.messageId,
    );
    final composerState = ChatWorkspaceComposerState.compose(
      readModel: composerReadModel,
      editingDraft: editingDraft,
      isEditingMessage: _edit.messageId != null,
      templatePrompts: composerReadModel.templatePrompts,
      images: _edit.draft?.images ?? draftImages,
      isImportingImages: _images.busy,
      imageError: imageInputBlocked
          ? unsupportedChatImageInputMessage
          : _images.errorMessage == unsupportedChatImageInputMessage &&
                (selectedModel?.supportsImageInput ?? false)
          ? null
          : _images.errorMessage,
      imageInputBlocked: imageInputBlocked,
    );
    final workspaceBindings = _buildWorkspaceBindings(
      conversation: conversation,
      composer: composerState,
      selectedPresetPrompt: selectedPresetPrompt,
    );

    return AppShellScaffold(
      currentDestination: AppDestination.chat,
      title: conversation.resolvedTitle,
      // 显式消息编辑事务是页面本地返回目标：系统返回先取消编辑恢复草稿，
      // 而不是把编辑中的会话交还系统退出。普通 composer 草稿不拦返回。
      hasLocalBackTarget: _edit.messageId != null,
      onLocalBack: _cancelEditMode,
      endDrawerOnWide: true,
      endDrawer: ChatWorkspaceSidebar(
        onAfterCreateConversation: _resetAfterConversationCreated,
      ),
      adaptiveActions: _buildActions(
        isBusy: isBusy,
        selectedModel: selectedModel,
        selectedPresetPrompt: selectedPresetPrompt,
        supportsReasoning: supportsReasoning,
        conversation: conversation,
      ),
      body: _buildBody(
        composerState: composerState,
        workspaceBindings: workspaceBindings,
      ),
    );
  }

  /// 窄屏把页面动作收进菜单，侧栏按钮仍由 shell 独占。
  AppAdaptiveActions _buildActions({
    required bool isBusy,
    required LlmModelConfig? selectedModel,
    required PresetPrompt? selectedPresetPrompt,
    required bool supportsReasoning,
    required ChatConversation conversation,
  }) {
    final actions = <({String label, IconData icon, VoidCallback? run})>[
      (
        label: '新建对话',
        icon: Icons.add_comment_outlined,
        run: isBusy ? null : _createConversationAndScroll,
      ),
      (
        label: '查看当前上下文',
        icon: Icons.data_object_rounded,
        run: _showCurrentContext,
      ),
      (
        label: '对话检查点',
        icon: Icons.memory_rounded,
        run: isBusy
            ? null
            : () => _showCheckpointsDialog(
                context,
                selectedModel: selectedModel,
                selectedPresetPrompt: selectedPresetPrompt,
                supportsReasoning: supportsReasoning,
              ),
      ),
      (
        label: '修改对话标题',
        icon: Icons.edit_outlined,
        run: isBusy
            ? null
            : () => _showRenameDialog(context, conversation.resolvedTitle),
      ),
    ];
    Widget menu(Iterable<int> indices) => PopupMenuButton<int>(
      popUpAnimationStyle: AppAnimations.menuStyle(context),
      tooltip: '更多对话操作',
      icon: const Icon(Icons.more_vert),
      onSelected: (index) => actions[index].run?.call(),
      itemBuilder: (_) => [
        for (final index in indices)
          PopupMenuItem(
            value: index,
            enabled: actions[index].run != null,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(actions[index].icon),
                const SizedBox(width: AppSpacing.md),
                Text(actions[index].label),
              ],
            ),
          ),
      ],
    );
    return AppAdaptiveActions(
      compactActions: [
        menu([0, 1, 2, 3]),
      ],
      wideActions: [
        for (final action in actions.take(3))
          IconButton(
            onPressed: action.run,
            tooltip: action.label,
            icon: Icon(action.icon),
          ),
        menu([3]),
      ],
    );
  }

  Future<void> _showCurrentContext() {
    final preview = ref
        .read(chatComposerCommandProvider)
        .preview(
          draft: _currentImageDraft(),
          editingMessageId: _edit.messageId,
          importingImages: _images.busy,
        );
    return showDialog<void>(
      context: context,
      builder: (_) => ChatContextDialog(preview: preview),
    );
  }

  Widget _buildBody({
    required ChatWorkspaceComposerState composerState,
    required ChatWorkspaceBindings workspaceBindings,
  }) {
    final isCompact = AppBreakpoints.isCompactShell(context);
    return Padding(
      padding: EdgeInsets.all(isCompact ? 6 : 12),
      child: ChatWorkspace(
        composerState: composerState,
        bindings: workspaceBindings,
      ),
    );
  }

  /// 把工作区 UI 回调与资源按 [ChatWorkspaceBindings] 三分组归拢。
  ///
  /// bindings 只在 build 时组合、不持久化；每次 build 重建以捕获最新
  /// 编辑态/会话引用。发送、服务商/模型选择、reasoning/auto-retry 等逻辑
  /// 与既往一致，仅按分组放置。
  ChatWorkspaceBindings _buildWorkspaceBindings({
    required ChatConversation conversation,
    required ChatWorkspaceComposerState composer,
    required PresetPrompt? selectedPresetPrompt,
  }) {
    final selectedModel = composer.readModel.selectedModel;
    final supportsReasoning = composer.readModel.supportsReasoning;
    final isBusy = composer.readModel.isBusy;
    final isStreaming = composer.readModel.isStreaming;
    final isAutoRetryWaiting = composer.readModel.isAutoRetryWaiting;

    return ChatWorkspaceBindings(
      messages: ChatWorkspaceMessageBindings(
        onEditMessage: (message) {
          if (message.role == ChatMessageRole.assistant) {
            unawaited(
              context.pushNamed<void>(
                AppRouteName.chatAssistantMessageEditor,
                pathParameters: {
                  AppRouteParameter.conversationId: ref.read(
                    activeConversationIdProvider,
                  ),
                  AppRouteParameter.messageId: message.id,
                },
              ),
            );
          } else {
            _enterEditMode(message);
          }
        },
        onRetryLatestAssistant: () async {
          await ref.read(chatSessionsProvider.notifier).retryLatestAssistant();
        },
        onDeleteMessage: (message) async {
          await _showDeleteMessageDialog(context, message);
        },
        onToggleRequestExclusion: (message) => ref
            .read(chatSessionsProvider.notifier)
            .setMessagesExcluded(
              messageIds: [message.id],
              excluded: !conversation.isMessageExcluded(message.id),
            ),
        onSelectMessageVersion: (parentId, messageId) async {
          await ref
              .read(chatSessionsProvider.notifier)
              .selectMessageVersion(parentId: parentId, messageId: messageId);
        },
        onFavoritePressed: (message) => _showAddToFavoritesDialog(
          context,
          message,
          ref.read(activeChatConversationProvider),
        ),
      ),
      composer: ChatWorkspaceComposerBindings(
        onAddImages: () async {
          await _images.importImages();
        },
        onRemoveImage: (id) => _setImages(
          _currentImageDraft().images.where((image) => image.id != id).toList(),
        ),
        onDismissImageError: () => setState(() => _images.errorMessage = null),
        messageController: _messageController,
        messageFocusNode: _messageFocusNode,
        templateVariableControllers: _templates.controllers,
        onProviderSelected: (providerId) =>
            ref.read(chatComposerCommandProvider).selectProvider(providerId),
        onModelSelected: (modelId) =>
            ref.read(chatComposerCommandProvider).selectModel(modelId),
        onTemplatePromptSelected: (templatePromptId) {
          _handleTemplatePromptSelected(templatePromptId);
        },
        onToggleComposerCollapsed: _toggleComposerCollapsed,
        onReasoningEnabledChanged: supportsReasoning
            ? (value) => ref
                  .read(chatComposerCommandProvider)
                  .setReasoningEnabled(value)
            : null,
        onReasoningEffortChanged: supportsReasoning
            ? (value) => ref
                  .read(chatComposerCommandProvider)
                  .setReasoningEffort(value)
            : null,
        onAutoRetryEnabledChanged: (value) =>
            ref.read(chatComposerCommandProvider).setAutoRetryEnabled(value),
        onTrailingDirectiveEnabledChanged:
            composer.readModel.hasTrailingDirectiveContent
            ? (value) => ref
                  .read(chatComposerCommandProvider)
                  .setTrailingDirectiveEnabled(value)
            : null,
        onOpenFixedPromptSequenceRunner: () async {
          await _showFixedPromptSequenceRunnerDialog(
            context,
            fixedPromptSequences: composer.readModel.fixedPromptSequences,
            selectedModel: selectedModel,
            selectedPresetPrompt: selectedPresetPrompt,
            conversation: conversation,
            supportsReasoning: supportsReasoning,
            isBusy: isBusy,
          );
        },
        onOpenMessageFilter: () async {
          await _showMessageRequestFilterDialog(context);
        },
        onSendPressed: selectedModel == null || isBusy
            ? null
            : () async {
                await _handleSendPressed(composer);
              },
        onStopStreaming: isStreaming || isAutoRetryWaiting
            ? () async {
                await _showStopStreamingDialog(context);
              }
            : null,
        onCancelEdit: _edit.messageId != null ? _cancelEditMode : null,
      ),
      scroll: ChatWorkspaceScrollBindings(
        physics: _scroll.physics,
        activeAnchorMessageIdListenable: _scroll.activeAnchorMessageIdNotifier,
        showScrollToBottomListenable: _scroll.showScrollToBottomNotifier,
        messageItemScrollController: _scroll.itemScrollController,
        messageItemPositionsListener: _scroll.itemPositionsListener,
        onScrollToBottomPressed: () => _scroll.scrollToBottom(
          reduceMotion: MediaQuery.disableAnimationsOf(context),
        ),
        onSelectMessage: _scrollToMessage,
      ),
    );
  }

  Future<void> _scrollToMessage(String id) => _scroll.scrollToMessage(
    id,
    reduceMotion: MediaQuery.disableAnimationsOf(context),
  );

  /// 模板变量输入的统一入口：编辑中写页面本地草稿，否则写会话级 draft。
  void _onTemplateVariableChanged(
    String templateId,
    String variableName,
    LongTextEditingController controller,
  ) {
    if (_isApplyingComposerDraft) return;
    if (_edit.messageId != null) {
      _edit.setVariable(templateId, variableName, controller.textForSave());
      return;
    }
    final cid = _activeConversationIdOrNull();
    if (cid == null) return;
    ref
        .read(composerDraftProvider.notifier)
        .setTemplateVariable(
          cid,
          templateId,
          variableName,
          controller.textForSave(),
        );
  }

  void _handleTemplatePromptSelected(String? templatePromptId) {
    final template = resolveSelectedTemplatePrompt(
      ref.read(templatePromptsProvider),
      templatePromptId,
    );
    if (_edit.messageId != null) {
      // 编辑中只改页面本地草稿，不写会话级 draft。
      setState(() {
        _edit.draft = (_edit.draft ?? ComposerDraft.empty).copyWith(
          selectedTemplatePromptId: templatePromptId,
          clearTemplateSelection: templatePromptId == null,
        );
      });
      _templates.sync(template, draft: _edit.draft ?? ComposerDraft.empty);
      return;
    }
    final conversationId = _activeConversationIdOrNull();
    if (conversationId == null) return;
    ref
        .read(chatComposerCommandProvider)
        .selectTemplate(conversationId, templatePromptId);
    _templates.sync(
      template,
      draft: ref.read(composerDraftProvider.notifier).draftFor(conversationId),
    );
  }

  void _toggleComposerCollapsed() {
    // 编辑中且当前展开时禁止折叠，避免输入区被收起后看不到编辑内容。
    if (_edit.messageId != null && !ref.read(composerCollapsedProvider)) {
      return;
    }
    ref.read(composerCollapsedProvider.notifier).toggle();
  }

  // ── Edit Mode ──────────────────────────────────────────────────────────────

  void _enterEditMode(ChatMessage message) {
    final conversation = ref.read(activeChatConversationProvider);
    final currentDraft = ref
        .read(composerDraftProvider.notifier)
        .draftFor(conversation.id);
    setState(() {
      _images.invalidate();
      _edit.enter(message, currentDraft);
    });
    _applyDraftToControllers(_edit.draft ?? ComposerDraft.empty);
    _messageFocusNode.requestFocus();
  }

  void _cancelEditMode() {
    final preEditDraft = _edit.originalDraft;
    final collapsed = _edit.originalCollapsed;
    setState(() {
      _images.invalidate();
      _edit.clear();
    });
    // 会话级草稿从未被编辑写入，故只把快照投影回 controllers，不执行写回。
    if (preEditDraft != null) {
      _applyDraftToControllers(preEditDraft);
    }
    ref.read(composerCollapsedProvider.notifier).setCollapsed(collapsed);
  }

  /// 发送/提交编辑：构造 intent 委托 command，只有 accepted 才清输入、退编辑并
  /// await completion；rejected 原样保留输入内容与编辑 banner。
  Future<void> _handleSendPressed(ChatWorkspaceComposerState composer) async {
    if (_images.busy ||
        (_messageController.value.composing.isValid &&
            !_messageController.value.composing.isCollapsed)) {
      return;
    }
    final conversation = ref.read(activeChatConversationProvider);
    final editingDraft = _edit.messageId != null
        ? (_edit.draft ?? ComposerDraft.empty)
        : null;
    final body = editingDraft?.body ?? _messageController.textForSave();
    final templatePrompt = editingDraft != null
        ? resolveSelectedTemplatePrompt(
            composer.readModel.templatePrompts,
            editingDraft.selectedTemplatePromptId,
          )
        : composer.selectedTemplatePrompt;
    // 编辑与普通发送共用同一模板拼接边界，避免 send 与 UI 展示分叉。
    final intent = ChatComposerSubmitIntent(
      conversationId: conversation.id,
      body: body,
      images: _currentImageDraft().images,
      templatePrompt: templatePrompt,
      variableValues: editingDraft != null
          ? resolveTemplatePromptValues(templatePrompt, editingDraft)
          : resolveTemplatePromptValues(
              templatePrompt,
              ref
                  .read(composerDraftProvider.notifier)
                  .draftFor(conversation.id),
            ),
      selectedModel: composer.readModel.selectedModel,
      selectedPresetPrompt: resolveSelectedPresetPrompt(
        ref.read(presetPromptsProvider),
        conversation.selectedPresetPromptId,
      ),
      reasoningEnabled: composer.readModel.reasoningEnabled,
      reasoningEffort: composer.readModel.reasoningEffort,
      editingMessageId: _edit.messageId,
    );
    final result = ref.read(chatComposerCommandProvider).dispatch(intent);
    if (result is ChatComposerAccepted) {
      _images.invalidate();
      _messageController.clear();
      if (result.wasEdit) {
        setState(() {
          _edit.clear();
        });
      }
      await result.completion;
    }
  }

  // ── Dialogs & Actions ──────────────────────────────────────────────────────

  /// 弹出固定顺序提示词运行器，并在关闭后同步输入框或直接发送当前步骤。
  Future<void> _showFixedPromptSequenceRunnerDialog(
    BuildContext context, {
    required List<FixedPromptSequence> fixedPromptSequences,
    required LlmModelConfig? selectedModel,
    required PresetPrompt? selectedPresetPrompt,
    required ChatConversation conversation,
    required bool supportsReasoning,
    required bool isBusy,
  }) async {
    final result = await showDialog<FixedPromptSequenceRunnerResult>(
      context: context,
      builder: (context) {
        return FixedPromptSequenceRunnerDialog(
          sequences: fixedPromptSequences,
          initialSelectedSequenceId: _selectedFixedPromptSequenceId,
          initialStepIndex: _selectedFixedPromptStepIndex,
          canSendDirectly: selectedModel != null && !isBusy,
        );
      },
    );

    if (!mounted || result == null) {
      return;
    }

    setState(() {
      _selectedFixedPromptSequenceId = result.selectedSequenceId;
      _selectedFixedPromptStepIndex = result.nextStepIndex;
    });

    switch (result.action) {
      case FixedPromptSequenceRunnerAction.fillComposer:
        _messageController.value = TextEditingValue(
          text: result.content,
          selection: TextSelection.collapsed(offset: result.content.length),
        );
      case FixedPromptSequenceRunnerAction.sendStep:
        // 若普通正文草稿 trim 后恰好等于步骤 content 才清该正文；否则原草稿保留。
        if (_messageController.text.trim() ==
            normalizeEditorLineEndings(result.content).trim()) {
          _messageController.clear();
        }
        await ref
            .read(chatComposerCommandProvider)
            .dispatchDirect(
              ChatDirectSubmitIntent(
                conversationId: ref.read(activeConversationIdProvider),
                content: result.content,
                selectedModel: selectedModel,
                selectedPresetPrompt: selectedPresetPrompt,
                reasoningEnabled:
                    supportsReasoning && conversation.reasoningEnabled,
                reasoningEffort: conversation.reasoningEffort,
              ),
            );
      case FixedPromptSequenceRunnerAction.none:
        return;
    }
  }

  Future<void> _showCheckpointsDialog(
    BuildContext context, {
    required LlmModelConfig? selectedModel,
    required PresetPrompt? selectedPresetPrompt,
    required bool supportsReasoning,
  }) {
    return showDialog<void>(
      context: context,
      builder: (context) {
        return ConversationCheckpointsDialog(
          selectedModel: selectedModel,
          selectedPresetPrompt: selectedPresetPrompt,
          supportsReasoning: supportsReasoning,
        );
      },
    );
  }

  Future<void> _showMessageRequestFilterDialog(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (context) {
        return const MessageRequestFilterDialog();
      },
    );
  }

  /// 弹出添加到收藏夹对话框，并在用户确认后执行收藏。
  Future<void> _showAddToFavoritesDialog(
    BuildContext context,
    ChatMessage assistantMessage,
    ChatConversation conversation,
  ) async {
    final facade = ref.read(chatFavoritesFacadeProvider);
    final prepared = facade.toggleOrPrepare(conversation, assistantMessage);
    if (prepared.removed case final existing?) {
      ref
          .read(notificationBubblesProvider.notifier)
          .show(
            message: '已取消收藏',
            action: NotificationBubbleAction(
              label: '撤销',
              onPressed: () =>
                  ref.read(chatFavoritesFacadeProvider).add(existing.draft),
            ),
          );
      return;
    }

    // 默认归属最近有效收藏夹（失效回退系统"未分类"），不再产生 null sentinel；
    // Add dialog 以该值为初始选择，用户确认后仍可改选。
    final draft = prepared.draft;
    final selectedCollectionId = await showDialog<String>(
      context: context,
      builder: (context) => AddToFavoritesDialog(
        collections: prepared.collections,
        // draft 的 collectionId 即最近有效收藏夹（缺省系统夹），
        // 作为对话框预选项；确认后仍可改选。
        initialCollectionId: draft.collectionId,
        onCreateCollection: (name) =>
            ref.read(chatFavoritesFacadeProvider).createCollection(name),
      ),
    );
    if (!mounted || selectedCollectionId == null) return;
    // 对话框内新建收藏夹也是 mutation，会使 facade 链失效；
    // async gap 后必须重读 facade，不得复用 await 前的实例。
    ref
        .read(chatFavoritesFacadeProvider)
        .add(draft.copyWithCollectionId(selectedCollectionId));
    if (!mounted) return;
    ref
        .read(notificationBubblesProvider.notifier)
        .show(message: '已收藏', type: NotificationBubbleType.success);
  }

  /// 弹出会话重命名对话框并提交新标题。
  Future<void> _showRenameDialog(
    BuildContext context,
    String initialTitle,
  ) async {
    final nextTitle = await showDialog<String>(
      context: context,
      builder: (context) {
        return AppTextInputDialog(
          validator: AppTextInputDialog.requireTitle,
          initialValue: initialTitle,
          title: '修改对话标题',
          decoration: const InputDecoration(labelText: '对话标题'),
        );
      },
    );

    if (!mounted || nextTitle == null || nextTitle.trim().isEmpty) {
      return;
    }

    await ref
        .read(chatSessionsProvider.notifier)
        .renameActiveConversation(nextTitle);
  }

  /// 新建会话后把输入框清空，并把视图滚回底部。
  Future<void> _createConversationAndScroll() async {
    await ref
        .read(chatComposerCommandProvider)
        .createConversationAndResetDraft();
    _resetAfterConversationCreated();
  }

  void _resetAfterConversationCreated() {
    if (!mounted) {
      return;
    }

    _messageController.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_scroll.scrollToBottom(jump: true));
    });
  }

  Future<void> _showStopStreamingDialog(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return const AppConfirmDialog(
          title: '终止本次回答？',
          message: '会保留当前已经生成的内容，并立即停止后续回复。',
          confirmLabel: '终止回答',
          cancelLabel: '继续生成',
        );
      },
    );

    if (!mounted || confirmed != true) {
      return;
    }

    await ref.read(chatSessionsProvider.notifier).stopStreaming();
  }

  Future<void> _showDeleteMessageDialog(
    BuildContext context,
    ChatMessage message,
  ) async {
    final tree = resolveMessageTreeState(
      ref.read(activeChatConversationProvider),
    );
    final parentId = message.effectiveParentId;
    final siblingCount = tree.nodes.where((node) {
      return node.effectiveParentId == parentId;
    }).length;
    final scope = await showDialog<ChatMessageDeletionScope>(
      context: context,
      builder: (context) {
        return DeleteMessageDialog(
          role: message.role,
          siblingCount: siblingCount,
        );
      },
    );

    if (!mounted || scope == null) {
      return;
    }

    await ref
        .read(chatSessionsProvider.notifier)
        .deleteMessage(messageId: message.id, scope: scope);
  }
}
