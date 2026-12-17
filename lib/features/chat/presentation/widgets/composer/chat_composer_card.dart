import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_entrance_transition.dart';
import 'package:oh_my_llm/core/widgets/app_inline_notice.dart';
import 'package:oh_my_llm/features/chat/application/composer/template_prompt_compilation_provider.dart';
import 'package:oh_my_llm/features/chat/application/workspace/chat_workspace_composer_state.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/composer_settings_sheet.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/controls/composer_send_button.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/controls/composer_settings_button.dart';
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
class _ComposerTemplateValidation extends Equatable {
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

  @override
  List<Object?> get props => [
    sendAllowed,
    compileErrorText,
    program,
    activeInputVariableNames,
    valueErrorsByVariable,
  ];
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
    final compilation =
        selectedTemplate == null || state.readModel.isComposerCollapsed
        ? null
        : ref.watch(templatePromptCompilationProvider(selectedTemplate));
    return AnimatedSize(
      duration: AppAnimations.resolve(context, AppAnimations.panelTransition),
      curve: AppAnimations.emphasizedCurve,
      alignment: Alignment.topCenter,
      child: state.readModel.isComposerCollapsed
          ? _buildCollapsed(context, theme)
          : _ExpandedComposer(state, bindings, compilation),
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
}

class _ExpandedComposer extends StatefulWidget {
  const _ExpandedComposer(this.state, this.bindings, this.compilation);
  final ChatWorkspaceComposerState state;
  final ChatWorkspaceComposerBindings bindings;
  final TemplatePromptCompilation? compilation;
  @override
  State<_ExpandedComposer> createState() => _ExpandedComposerState();
}

class _ExpandedComposerState extends State<_ExpandedComposer> {
  late final ValueNotifier<_ComposerTemplateValidation> _validation;
  Listenable? _inputs;
  ChatWorkspaceComposerState get state => widget.state;
  ChatWorkspaceComposerBindings get bindings => widget.bindings;
  @override
  void initState() {
    super.initState();
    _validation = ValueNotifier(_resolveTemplateValidation(widget.compilation));
    _listenToTemplate();
  }

  void _listenToTemplate() {
    if (widget.compilation == null) {
      _inputs = null;
      return;
    }
    _inputs = Listenable.merge([
      bindings.messageController,
      ...bindings.templateVariableControllers.values,
    ])..addListener(_validate);
  }

  void _validate() {
    _validation.value = _resolveTemplateValidation(widget.compilation);
  }

  @override
  void didUpdateWidget(_ExpandedComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.compilation == null && widget.compilation == null) return;
    _inputs?.removeListener(_validate);
    _listenToTemplate();
    _validate();
  }

  @override
  void dispose() {
    _inputs?.removeListener(_validate);
    _validation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
                child: Column(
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
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        border: Border(
                                          left: BorderSide(
                                            color: theme.colorScheme.primary,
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
                                              style: theme.textTheme.bodyMedium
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
                                                padding: const EdgeInsets.all(
                                                  4,
                                                ),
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
                                ValueListenableBuilder(
                                  valueListenable: _validation,
                                  builder: (context, validation, _) {
                                    // program 为 null 也并入诊断分支：不依赖「编译失败必有
                                    // 诊断」的编译器不变量，编译器违约时同样不触碰 program
                                    // 字段，消除空安全 NPE 风险。
                                    if (validation.compileErrorText != null ||
                                        validation.program == null) {
                                      return Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 4,
                                        ),
                                        child: AppInlineNotice.error(
                                          message:
                                              '模板语法无效，请到设置中修正：${validation.compileErrorText}',
                                        ),
                                      );
                                    }
                                    if (validation
                                        .program!
                                        .inputVariables
                                        .isEmpty) {
                                      return Text(
                                        '当前模板没有额外变量。',
                                        style: theme.textTheme.bodySmall,
                                      );
                                    }
                                    return ComposerTemplateVariableFields(
                                      program: validation.program!,
                                      activeInputVariableNames:
                                          validation.activeInputVariableNames,
                                      templateVariableControllers:
                                          bindings.templateVariableControllers,
                                      valueErrorsByVariable:
                                          validation.valueErrorsByVariable,
                                    );
                                  },
                                ),
                                if (!selectedTemplate.containsBodyVariable) ...[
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
                                                child: const Text('正在处理图片…'),
                                              ),
                                            )
                                          else if (state.images.isNotEmpty)
                                            Expanded(
                                              child: Text(
                                                '${state.images.length}/8 张图片 · 点击预览',
                                                style:
                                                    theme.textTheme.bodySmall,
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
                                  child: Semantics(
                                    liveRegion: true,
                                    child: AppInlineNotice.error(
                                      message: state.imageError!,
                                      trailing: state.imageInputBlocked
                                          ? null
                                          : IconButton(
                                              tooltip: '关闭图片提示',
                                              onPressed:
                                                  bindings.onDismissImageError,
                                              icon: const Icon(Icons.close),
                                            ),
                                    ),
                                  ),
                                ),
                              ComposerMessageField(
                                messageController: bindings.messageController,
                                messageFocusNode: bindings.messageFocusNode,
                                selectedTemplatePrompt: selectedTemplate,
                                onSendPressed: () async {
                                  if (_canSend) {
                                    await bindings.onSendPressed?.call();
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _buildToolbar(context, theme, isCompactComposer),
                  ],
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

  bool get _canSend =>
      !state.isImportingImages &&
      !state.imageInputBlocked &&
      _validation.value.sendAllowed;

  Widget _buildToolbar(BuildContext context, ThemeData theme, bool compact) {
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
    Widget sendButton() => ComposerSendButton(
      theme: theme,
      isBusy: state.readModel.isBusy,
      isStreaming: state.readModel.isStreaming,
      isAutoRetryWaiting: state.readModel.isAutoRetryWaiting,
      hasModels: state.readModel.modelConfigs.isNotEmpty,
      onSendPressed: _canSend ? bindings.onSendPressed : null,
      onStopStreaming: bindings.onStopStreaming,
    );
    final send = ValueListenableBuilder(
      valueListenable: _validation,
      builder: (_, _, _) => sendButton(),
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
                    onOpenSettings: () => showModalBottomSheet<void>(
                      context: context,
                      showDragHandle: true,
                      isScrollControlled: true,
                      useSafeArea: true,
                      builder: (_) => ComposerSettingsSheet(bindings: bindings),
                    ),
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
}
