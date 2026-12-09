import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_animations.dart';
import 'package:oh_my_llm/core/constants/app_breakpoints.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/llm/llm_reasoning_effort.dart';
import 'package:oh_my_llm/core/widgets/app_entrance_transition.dart';
import 'package:oh_my_llm/core/widgets/llm_usage_widgets.dart';
import 'package:oh_my_llm/features/chat/application/composer/template_prompt_compilation_provider.dart';
import 'package:oh_my_llm/features/chat/application/workspace/chat_workspace_composer_state.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/composer_helpers.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/controls/auto_retry_toggle.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/controls/composer_send_button.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/controls/composer_settings_button.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/controls/thinking_toggle.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/controls/trailing_directive_toggle.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/fields/composer_message_field.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/fields/composer_template_variable_fields.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/layout/composer_desktop_settings_row.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/layout/composer_provider_model_row.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/layout/composer_template_header.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/images/chat_image_strip.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/workspace/chat_workspace_bindings.dart';
import 'package:oh_my_llm/features/settings/domain/template_prompt_language/template_prompt_evaluator.dart';
import 'package:oh_my_llm/features/settings/domain/template_prompt_language/template_prompt_program.dart';

/// 一次模板校验的展示结果：编译/值错误、活跃变量与发送可用性。
class _ComposerTemplateValidation {
  const _ComposerTemplateValidation({
    required this.sendAllowed,
    this.compileErrorText,
    this.program,
    this.activeInputVariableNames = const {},
    this.valueErrorsByVariable = const {},
  });

  final bool sendAllowed;

  /// 编译失败时的首个诊断消息（模板区域 inline 展示）。
  final String? compileErrorText;

  /// 有效编译的程序；编译失败时为 null（不渲染字段）。
  final TemplatePromptProgram? program;
  final Set<String> activeInputVariableNames;
  final Map<String, TemplatePromptValueError> valueErrorsByVariable;
}

/// 聊天工作区中的输入与设置面板。
class ChatComposerCard extends ConsumerWidget {
  const ChatComposerCard({
    required this.state,
    required this.bindings,
    super.key,
  });

  final ChatWorkspaceComposerState state;
  final ChatWorkspaceComposerBindings bindings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final selectedTemplate = state.selectedTemplatePrompt;
    // 选中的模板经唯一编译缓存边界编译一次，值变化只重新求值。
    final compilation = selectedTemplate == null
        ? null
        : ref.watch(templatePromptCompilationProvider(selectedTemplate));
    // 用 AnimatedCrossFade 同步驱动高度过渡与内容淡入淡出，避免
    // AnimatedSize+AnimatedSwitcher 组合时 fade 期间旧 child 仍占满高度、
    // 高度动画延迟到 fade 结束才触发的「dead zone」中间态。
    return AnimatedCrossFade(
      duration: AppAnimations.panelTransition,
      firstChild: _buildCollapsed(context, theme),
      secondChild: _buildExpanded(context, theme, compilation),
      crossFadeState: state.readModel.isComposerCollapsed
          ? CrossFadeState.showFirst
          : CrossFadeState.showSecond,
      firstCurve: Curves.easeOut,
      secondCurve: Curves.easeIn,
      sizeCurve: AppAnimations.emphasizedCurve,
      alignment: Alignment.topCenter,
    );
  }

  /// 折叠态：仅显示一行提示与可点击的向上箭头。
  Widget _buildCollapsed(BuildContext context, ThemeData theme) {
    return Card(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: AppBreakpoints.isCompactShell(context) ? 10 : 14,
          vertical: AppSpacing.xxs,
        ),
        child: Row(
          children: [
            Expanded(child: Text('输入区已隐藏', style: theme.textTheme.bodyMedium)),
            IconButton(
              tooltip: '展开输入区',
              style: IconButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(
                  AppInteractionSizes.minimumHitTarget,
                  AppInteractionSizes.compactVisualControl,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: bindings.onToggleComposerCollapsed,
              icon: const Icon(Icons.keyboard_arrow_up_rounded),
            ),
          ],
        ),
      ),
    );
  }

  /// 展开态：完整的模板/输入框/操作行。
  Widget _buildExpanded(
    BuildContext context,
    ThemeData theme,
    TemplatePromptCompilation? compilation,
  ) {
    // 是否有可用模型决定「去设置新增」还是「请先选择服务商」的提示。
    // 可选模型列表非空即等价于已配置任何模型（模型总被归入某服务商）。
    final selectedTemplate = state.selectedTemplatePrompt;
    return LayoutBuilder(
      builder: (context, constraints) {
        // 根据输入工作区的实际宽度收纳次级操作，不依赖窗口或平台类型。
        final isCompactComposer = AppBreakpoints.useCompactFormActions(
          constraints.maxWidth,
        );

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Card(
              elevation: 1,
              shadowColor: theme.colorScheme.shadow.withValues(alpha: 0.12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadii.dialog),
                side: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xs,
                  AppSpacing.xxs,
                  AppSpacing.xs,
                  AppSpacing.xs,
                ),
                // 变量/正文控制器变化不经过 Riverpod，用 ListenableBuilder 合并监听：
                // 任一变化都重新求值可见分支与值错误，并联动发送可用性。
                child: ListenableBuilder(
                  listenable: Listenable.merge([
                    bindings.messageController,
                    ...bindings.templateVariableControllers.values,
                  ]),
                  builder: (context, _) {
                    final validation = _resolveTemplateValidation(compilation);
                    final effectiveOnSend =
                        validation.sendAllowed &&
                            !state.isImportingImages &&
                            !state.imageInputBlocked
                        ? bindings.onSendPressed
                        : null;

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Align(
                          alignment: Alignment.centerRight,
                          child: IconButton(
                            tooltip: '收起输入区',
                            style: IconButton.styleFrom(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(
                                AppInteractionSizes.minimumHitTarget,
                                AppInteractionSizes.compactVisualControl,
                              ),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: bindings.onToggleComposerCollapsed,
                            icon: const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 20,
                            ),
                          ),
                        ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (state.isEditingMessage)
                                    AppEntranceTransition(
                                      offset: const Offset(0, 4),
                                      child: Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 8,
                                        ),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 8,
                                          ),
                                          decoration: BoxDecoration(
                                            border: Border(
                                              left: BorderSide(
                                                color:
                                                    theme.colorScheme.primary,
                                                width: 2,
                                              ),
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                Icons.edit_rounded,
                                                size: 18,
                                                color: theme
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  '正在编辑消息…',
                                                  style: theme
                                                      .textTheme
                                                      .bodyMedium
                                                      ?.copyWith(
                                                        color: theme
                                                            .colorScheme
                                                            .onSurfaceVariant,
                                                      ),
                                                ),
                                              ),
                                              Tooltip(
                                                message: '取消编辑',
                                                child: InkWell(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        AppRadii.dialog,
                                                      ),
                                                  onTap: bindings.onCancelEdit,
                                                  child: Padding(
                                                    padding:
                                                        const EdgeInsets.all(4),
                                                    child: Icon(
                                                      Icons.close_rounded,
                                                      size: 18,
                                                      color: theme
                                                          .colorScheme
                                                          .onSurfaceVariant,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (selectedTemplate != null) ...[
                                    // program 为 null 也并入诊断分支：不依赖「编译失败必有
                                    // 诊断」的编译器不变量，编译器违约时同样不触碰 program
                                    // 字段，消除空安全 NPE 风险。
                                    if (validation.compileErrorText != null ||
                                        validation.program == null)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 4,
                                        ),
                                        child: Text(
                                          '模板语法无效，请到设置中修正：${validation.compileErrorText}',
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: theme.colorScheme.error,
                                              ),
                                        ),
                                      )
                                    else if (validation
                                        .program!
                                        .inputVariables
                                        .isEmpty)
                                      Text(
                                        '当前模板没有额外变量。',
                                        style: theme.textTheme.bodySmall,
                                      )
                                    else
                                      ComposerTemplateVariableFields(
                                        program: validation.program!,
                                        activeInputVariableNames:
                                            validation.activeInputVariableNames,
                                        templateVariableControllers: bindings
                                            .templateVariableControllers,
                                        valueErrorsByVariable:
                                            validation.valueErrorsByVariable,
                                      ),
                                    if (!selectedTemplate
                                        .containsBodyVariable) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        '正文会在发送时插入模板提示词上方。',
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ],
                                  ],
                                  if (state.images.isNotEmpty ||
                                      state.isImportingImages)
                                    AppEntranceTransition(
                                      offset: const Offset(0, 4),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (state.images.isNotEmpty) ...[
                                            ChatImageStrip(
                                              images: state.images,
                                              onRemove: bindings.onRemoveImage,
                                            ),
                                            const SizedBox(height: 8),
                                          ],
                                          Row(
                                            children: [
                                              if (state.isImportingImages)
                                                Expanded(
                                                  child: Semantics(
                                                    liveRegion: true,
                                                    child: const Text(
                                                      '正在处理图片…',
                                                    ),
                                                  ),
                                                )
                                              else if (state.images.isNotEmpty)
                                                Expanded(
                                                  child: Text(
                                                    '${state.images.length}/8 张图片 · 点击预览',
                                                    style: theme
                                                        .textTheme
                                                        .bodySmall,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  if (state.imageError != null)
                                    AppEntranceTransition(
                                      offset: const Offset(0, 4),
                                      child: Row(
                                        children: [
                                          const Icon(Icons.error_outline),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Semantics(
                                              liveRegion: true,
                                              child: Text(
                                                state.imageError!,
                                                style: TextStyle(
                                                  color:
                                                      theme.colorScheme.error,
                                                ),
                                              ),
                                            ),
                                          ),
                                          if (!state.imageInputBlocked)
                                            IconButton(
                                              tooltip: '关闭图片提示',
                                              onPressed:
                                                  bindings.onDismissImageError,
                                              icon: const Icon(Icons.close),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ComposerMessageField(
                                    messageController:
                                        bindings.messageController,
                                    messageFocusNode: bindings.messageFocusNode,
                                    selectedTemplatePrompt: selectedTemplate,
                                    onSendPressed: effectiveOnSend,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        _buildToolbar(
                          context,
                          theme,
                          isCompactComposer,
                          effectiveOnSend,
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
            if (!isCompactComposer)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                child: ComposerDesktopSettingsRow(
                  state: state.readModel,
                  bindings: bindings,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildToolbar(
    BuildContext context,
    ThemeData theme,
    bool compact,
    Future<void> Function()? onSend,
  ) {
    final template = ComposerTemplateHeader(
      selectedTemplatePrompt: state.selectedTemplatePrompt,
      templatePrompts: state.readModel.templatePrompts,
      onTemplatePromptSelected: bindings.onTemplatePromptSelected,
    );
    final addImage = IconButton(
      tooltip: '添加图片',
      onPressed: state.isImportingImages ? null : bindings.onAddImages,
      icon: const Icon(Icons.add),
    );
    final send = ComposerSendButton(
      theme: theme,
      isBusy: state.readModel.isBusy,
      isStreaming: state.readModel.isStreaming,
      isAutoRetryWaiting: state.readModel.isAutoRetryWaiting,
      hasModels: state.readModel.modelConfigs.isNotEmpty,
      onSendPressed: onSend,
      onStopStreaming: bindings.onStopStreaming,
    );
    final selectors = ComposerProviderModelRow(
      templateField: compact ? null : template,
      hasModels: state.readModel.modelConfigs.isNotEmpty,
      modelProviders: state.readModel.modelProviders,
      modelConfigs: state.readModel.modelConfigs,
      selectedProviderId: state.readModel.selectedProviderId,
      selectedModel: state.readModel.selectedModel,
      onProviderSelected: bindings.onProviderSelected,
      onModelSelected: bindings.onModelSelected,
    );
    final toolbar = compact
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              selectors,
              Row(
                children: [
                  addImage,
                  Expanded(child: template),
                  ComposerSettingsButton(
                    state: state.readModel,
                    onOpenSettings: () =>
                        _showCompactSecondarySettingsSheet(context, theme),
                  ),
                  const SizedBox(width: AppSpacing.xxs),
                  send,
                ],
              ),
            ],
          )
        : Row(
            children: [
              addImage,
              Expanded(child: selectors),
              const SizedBox(width: AppSpacing.sm),
              send,
            ],
          );
    // 发送配置属于工具栏，不沿用设置页的浮动标签与表单边框。
    return Theme(
      data: theme.copyWith(
        textTheme: theme.textTheme.copyWith(
          titleMedium: theme.textTheme.bodyMedium,
        ),
        inputDecorationTheme: const InputDecorationThemeData(
          filled: false,
          floatingLabelBehavior: FloatingLabelBehavior.never,
          contentPadding: EdgeInsets.symmetric(
            horizontal: AppSpacing.xs,
            vertical: AppSpacing.sm,
          ),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
        ),
      ),
      child: toolbar,
    );
  }

  /// 由当前编译结果与控制器值求一次校验快照。
  ///
  /// 求值只用于字段可见性/校验，不产生预览字符串；发送边界仍由
  /// 发送 command 权威校验。
  _ComposerTemplateValidation _resolveTemplateValidation(
    TemplatePromptCompilation? compilation,
  ) {
    if (compilation == null) {
      return const _ComposerTemplateValidation(sendAllowed: true);
    }
    final program = compilation.program;
    if (!compilation.isValid || program == null) {
      final message = compilation.diagnostics.isEmpty
          ? null
          : compilation.diagnostics.first.message;
      return _ComposerTemplateValidation(
        sendAllowed: false,
        compileErrorText: message,
      );
    }
    final rawValues = {
      for (final variable in program.inputVariables)
        variable.name:
            bindings.templateVariableControllers[variable.name]?.text ?? '',
    };
    final evaluation = evaluateTemplatePrompt(
      program: program,
      body: bindings.messageController.text,
      variableValues: rawValues,
    );
    return _ComposerTemplateValidation(
      sendAllowed: evaluation.isValid,
      program: program,
      activeInputVariableNames: evaluation.activeInputVariableNames.toSet(),
      valueErrorsByVariable: {
        for (final error in evaluation.valueErrors) error.variableName: error,
      },
    );
  }

  Future<void> _showCompactSecondarySettingsSheet(
    BuildContext context,
    ThemeData theme,
  ) {
    var localReasoningEnabled =
        state.readModel.supportsReasoning && state.readModel.reasoningEnabled;
    var localEffort = state.readModel.reasoningEffort;
    var localAutoRetryEnabled = state.readModel.autoRetryEnabled;
    var localTrailingDirectiveEnabled =
        state.readModel.hasTrailingDirectiveContent &&
        state.readModel.trailingDirectiveEnabled;

    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (bottomSheetContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('更多设置', style: theme.textTheme.titleMedium),
                      ConversationTokenUsage(
                        summary: state.readModel.usageSummary,
                      ),
                      const SizedBox(height: 12),
                      // 深度思考、自动重试与末尾指令自适应换行，避免小屏或大字号挤压
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          ThinkingToggle(
                            enabled: state.readModel.supportsReasoning,
                            value: localReasoningEnabled,
                            onChanged: state.readModel.supportsReasoning
                                ? (value) {
                                    setModalState(() {
                                      localReasoningEnabled = value;
                                    });
                                    bindings.onReasoningEnabledChanged?.call(
                                      value,
                                    );
                                  }
                                : null,
                          ),
                          AutoRetryToggle(
                            enabled: true,
                            value: localAutoRetryEnabled,
                            onChanged: (value) {
                              setModalState(() {
                                localAutoRetryEnabled = value;
                              });
                              bindings.onAutoRetryEnabledChanged?.call(value);
                            },
                          ),
                          TrailingDirectiveToggle(
                            enabled:
                                state.readModel.hasTrailingDirectiveContent,
                            value: localTrailingDirectiveEnabled,
                            onChanged:
                                state.readModel.hasTrailingDirectiveContent
                                ? (value) {
                                    setModalState(() {
                                      localTrailingDirectiveEnabled = value;
                                    });
                                    bindings.onTrailingDirectiveEnabledChanged
                                        ?.call(value);
                                  }
                                : null,
                          ),
                        ],
                      ),
                      AnimatedSize(
                        duration: AppAnimations.quickTransition,
                        curve: AppAnimations.standardCurve,
                        alignment: Alignment.topCenter,
                        child:
                            state.readModel.supportsReasoning &&
                                localReasoningEnabled
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const SizedBox(height: 12),
                                  Text(
                                    '思考强度',
                                    style: theme.textTheme.labelLarge,
                                  ),
                                  const SizedBox(height: 8),
                                  SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: SegmentedButton<ReasoningEffort>(
                                      showSelectedIcon: false,
                                      selected: {localEffort},
                                      onSelectionChanged: (values) {
                                        setModalState(
                                          () => localEffort = values.first,
                                        );
                                        bindings.onReasoningEffortChanged?.call(
                                          values.first,
                                        );
                                      },
                                      segments: [
                                        for (final effort
                                            in ReasoningEffort.values)
                                          ButtonSegment<ReasoningEffort>(
                                            value: effort,
                                            label: Text(effortLabel(effort)),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              )
                            : const SizedBox.shrink(),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: Tooltip(
                          message: '固定顺序提示词',
                          child: ListTile(
                            // 流式中仍可打开：仅对话框内「发送当前步骤」按 !isBusy 锁定。
                            onTap: () async {
                              Navigator.of(bottomSheetContext).pop();
                              await bindings.onOpenFixedPromptSequenceRunner();
                            },
                            leading: const Icon(Icons.playlist_play_rounded),
                            title: const Text('固定顺序提示词'),
                            trailing: const Icon(Icons.chevron_right, size: 18),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: ListTile(
                          key: const ValueKey('chat-message-filter-button'),
                          // 上下文过滤只影响下次发送，流式中无需锁定。
                          onTap: () async {
                            Navigator.of(bottomSheetContext).pop();
                            await bindings.onOpenMessageFilter();
                          },
                          leading: const Icon(Icons.filter_alt_outlined),
                          trailing: const Icon(Icons.chevron_right, size: 18),
                          title: Text(
                            messageFilterLabel(
                              state.readModel.excludedMessageCount,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
