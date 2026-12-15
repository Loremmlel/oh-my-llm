import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_dropdown_field.dart';
import 'package:oh_my_llm/core/widgets/app_help_button.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_conversation.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/prompts/preset_prompt_message_card.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/prompts/world_book_selector.dart';
import 'package:oh_my_llm/features/settings/application/prompts/preset_prompts_controller.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/preset_prompt.dart';

/// 聊天抽屉内的预设 Prompt 配置。
///
/// 顶部紧凑固定世界书、预设选择与预设选项，下方独立滚动列出该预设内所有消息的开关。
/// 宽窄屏共用此组件，选择与消息开关即时生效。
class PresetPromptPanel extends ConsumerStatefulWidget {
  const PresetPromptPanel({
    required this.selectedPresetPromptId,
    required this.onPresetPromptSelected,
    super.key,
  });

  /// 当前选中的预设 ID，null 表示"不使用预设"。
  final String? selectedPresetPromptId;

  /// 切换预设的回调。
  final ValueChanged<String?> onPresetPromptSelected;

  @override
  ConsumerState<PresetPromptPanel> createState() => _PresetPromptPanelState();
}

class _PresetPromptPanelState extends ConsumerState<PresetPromptPanel> {
  static const _combinedHelpMessage =
      '【世界书】\n'
      '${WorldBookSelector.helpText}\n\n'
      '【单条 System】\n'
      '连续的前置 System 合为一条；其余 System 按 User 发送。\n\n'
      '【头部随机字符】\n'
      '每次发送时生成 10–50 个可打印 ASCII 字符，作为预设第 0 条前置 System 消息；'
      '参与单条 System 等预设规则。同一次发送的自动重试沿用相同内容。开关随当前预设保存。';

  bool _saving = false;
  String? _error;

  @override
  void didUpdateWidget(covariant PresetPromptPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedPresetPromptId != widget.selectedPresetPromptId) {
      _error = null;
    }
  }

  Future<void> _save(Future<void> Function() action) async {
    if (_saving) return;
    final selectedPresetPromptId = widget.selectedPresetPromptId;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted && widget.selectedPresetPromptId == selectedPresetPromptId) {
        setState(() => _error = '预设设置保存失败，请重试');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedPresetPromptId = widget.selectedPresetPromptId;
    final presetPrompts = ref.watch(presetPromptsProvider);
    final theme = Theme.of(context);
    final isDrawer = Scaffold.of(context).hasEndDrawer;

    final resolvedValue = selectedPresetPromptId ?? noPresetPromptSelectedId;

    // 查找当前选中的预设
    final selectedPreset = selectedPresetPromptId != null
        ? presetPrompts.where((p) => p.id == selectedPresetPromptId).firstOrNull
        : null;

    return LayoutBuilder(
      builder: (context, panelConstraints) {
        final header = Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.sm,
            AppSpacing.xxs,
            AppSpacing.sm,
            0,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(1);
              final labelStyle = theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              );
              final labelFontSize = labelStyle?.fontSize ?? 12;
              final labelWidth =
                  math.max(44.0, labelFontSize * 3.5) * textScale;
              final stackLabel =
                  constraints.maxWidth < 220 ||
                  textScale > 1.5 ||
                  (!isDrawer && labelWidth > constraints.maxWidth / 4);

              final presetDropdown = Semantics(
                label: '预设 Prompt',
                child: AppDropdownField<String>(
                  key: ValueKey(resolvedValue),
                  initialValue: resolvedValue,
                  fillWidth: true,
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: isDrawer ? AppSpacing.xs : AppSpacing.sm,
                    ),
                  ),
                  // 紧凑下拉按主题标题字号计算高度，常驻侧栏给用户放大的正文留足空间。
                  isDense: isDrawer,
                  isExpanded: true,
                  items: [
                    DropdownMenuItem<String>(
                      value: noPresetPromptSelectedId,
                      child: Text(
                        '不使用预设 Prompt',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    for (final preset in presetPrompts)
                      DropdownMenuItem<String>(
                        value: preset.id,
                        child: Text(
                          preset.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                  ],
                  onChanged: (value) {
                    final mapped = value == noPresetPromptSelectedId
                        ? null
                        : value;
                    widget.onPresetPromptSelected(mapped);
                  },
                ),
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _LabeledControlRow(
                    label: '世界书',
                    labelStyle: labelStyle,
                    labelWidth: labelWidth,
                    stacked: stackLabel,
                    child: const WorldBookSelector(),
                  ),
                  SizedBox(height: isDrawer ? 6 : AppSpacing.xs),
                  _LabeledControlRow(
                    label: '预设',
                    labelStyle: labelStyle,
                    labelWidth: labelWidth,
                    stacked: stackLabel,
                    child: presetDropdown,
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: selectedPreset == null
                            ? const SizedBox.shrink()
                            : Wrap(
                                spacing: AppSpacing.sm,
                                runSpacing: 0,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  _CompactPresetCheckbox(
                                    label: '单条 System',
                                    value: selectedPreset.singleSystemPrompt,
                                    onChanged: _saving
                                        ? null
                                        : (enabled) => _save(
                                            () => ref
                                                .read(
                                                  presetPromptsProvider
                                                      .notifier,
                                                )
                                                .setSingleSystemPrompt(
                                                  selectedPreset.id,
                                                  enabled,
                                                ),
                                          ),
                                  ),
                                  _CompactPresetCheckbox(
                                    label: '头部随机字符',
                                    value: selectedPreset.randomHeader,
                                    onChanged: _saving
                                        ? null
                                        : (enabled) => _save(
                                            () => ref
                                                .read(
                                                  presetPromptsProvider
                                                      .notifier,
                                                )
                                                .setRandomHeader(
                                                  selectedPreset.id,
                                                  enabled,
                                                ),
                                          ),
                                  ),
                                ],
                              ),
                      ),
                      const AppHelpButton(
                        title: '世界书与预设',
                        message: _combinedHelpMessage,
                      ),
                    ],
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          _error!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        );

        // 常规视口保持顶部固定不滚动，极矮面板限制头部上限防溢出。
        final guardShortPanel =
            panelConstraints.hasBoundedHeight &&
            panelConstraints.maxHeight < 280;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (guardShortPanel)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: panelConstraints.maxHeight * 0.72,
                ),
                child: SingleChildScrollView(child: header),
              )
            else
              header,
            const Divider(height: 1),
            // ── 消息列表 / 空状态 ──────────────
            Expanded(child: _buildMessageList(theme, selectedPreset)),
          ],
        );
      },
    );
  }

  Widget _buildMessageList(ThemeData theme, PresetPrompt? selectedPreset) {
    if (selectedPreset == null) {
      return Center(
        child: Text(
          '未选择预设',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    if (selectedPreset.messages.isEmpty) {
      return Center(
        child: Text(
          '此预设没有消息',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return ListView.builder(
      key: PageStorageKey('chat-drawer-preset-${selectedPreset.id}'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      itemCount: selectedPreset.messages.length,
      itemBuilder: (context, index) {
        final message = selectedPreset.messages[index];
        return PresetPromptMessageCard(
          presetId: selectedPreset.id,
          message: message,
        );
      },
    );
  }
}

/// 侧栏选择器共用的等宽标签行：宽够时左标签右控件对齐，极端窄屏或大字号退回上下排布。
class _LabeledControlRow extends StatelessWidget {
  const _LabeledControlRow({
    required this.label,
    required this.labelStyle,
    required this.labelWidth,
    required this.stacked,
    required this.child,
  });

  final String label;
  final TextStyle? labelStyle;
  final double labelWidth;
  final bool stacked;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: labelStyle),
          const SizedBox(height: AppSpacing.xxs),
          child,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: labelWidth,
          child: Text(
            label,
            style: labelStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(child: child),
      ],
    );
  }
}

/// 紧凑复选框行：文字与方框共用点击切换，语义只由复选框播报一次。
class _CompactPresetCheckbox extends StatelessWidget {
  const _CompactPresetCheckbox({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadii.sm),
      onTap: onChanged == null ? null : () => onChanged!(!value),
      canRequestFocus: false,
      excludeFromSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: AppInteractionSizes.standardVisualControl,
        ),
        child: Padding(
          padding: const EdgeInsets.only(right: AppSpacing.xxs),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Checkbox(
                semanticLabel: label,
                value: value,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: onChanged == null
                    ? null
                    : (enabled) => onChanged!(enabled!),
              ),
              const SizedBox(width: 2),
              ExcludeSemantics(
                child: Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: onChanged == null
                        ? theme.disabledColor
                        : theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
