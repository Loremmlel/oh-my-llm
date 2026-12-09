import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_breakpoints.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_dropdown_field.dart';
import 'package:oh_my_llm/core/widgets/app_help_button.dart';
import 'package:oh_my_llm/core/widgets/app_field_group.dart';
import 'package:oh_my_llm/core/widgets/dialogs/app_dialog_actions.dart';

import 'package:oh_my_llm/features/settings/domain/models/prompts/fixed_prompt_sequence.dart';

/// 固定顺序提示词运行器关闭后要执行的动作。
enum FixedPromptSequenceRunnerAction { none, fillComposer, sendStep }

/// 固定顺序提示词运行器的返回结果。
class FixedPromptSequenceRunnerResult {
  const FixedPromptSequenceRunnerResult({
    required this.action,
    required this.content,
    required this.nextStepIndex,
    this.selectedSequenceId,
  });

  final FixedPromptSequenceRunnerAction action;
  final String? selectedSequenceId;
  final String content;
  final int nextStepIndex;
}

/// 聊天页中的固定顺序提示词运行器弹窗。
class FixedPromptSequenceRunnerDialog extends StatefulWidget {
  const FixedPromptSequenceRunnerDialog({
    required this.sequences,
    required this.initialSelectedSequenceId,
    required this.initialStepIndex,
    required this.canSendDirectly,
    super.key,
  });

  final List<FixedPromptSequence> sequences;
  final String? initialSelectedSequenceId;
  final int initialStepIndex;
  final bool canSendDirectly;

  @override
  State<FixedPromptSequenceRunnerDialog> createState() =>
      _FixedPromptSequenceRunnerDialogState();
}

/// 固定顺序提示词运行器的本地选择状态。
class _FixedPromptSequenceRunnerDialogState
    extends State<FixedPromptSequenceRunnerDialog> {
  late String? _selectedSequenceId;
  late int _stepIndex;

  FixedPromptSequence? get _selectedSequence {
    if (widget.sequences.isEmpty) {
      return null;
    }

    return widget.sequences
            .where((sequence) => sequence.id == _selectedSequenceId)
            .firstOrNull ??
        widget.sequences.first;
  }

  FixedPromptSequenceStep? get _currentStep {
    final sequence = _selectedSequence;
    if (sequence == null || sequence.steps.isEmpty) {
      return null;
    }

    final safeIndex = _normalizeStepIndex(_stepIndex, sequence.steps.length);
    return sequence.steps[safeIndex];
  }

  @override
  void initState() {
    super.initState();
    _selectedSequenceId = widget.initialSelectedSequenceId;
    final initialSequence =
        widget.sequences
            .where(
              (sequence) => sequence.id == widget.initialSelectedSequenceId,
            )
            .firstOrNull ??
        widget.sequences.firstOrNull;
    _stepIndex = _normalizeStepIndex(
      widget.initialStepIndex,
      initialSequence?.steps.length ?? 0,
    );
  }

  /// 构建序列选择、步骤预览和动作按钮。
  ///
  /// 布局策略：将操作按钮内嵌到 content 底部的 [Wrap] 中，让 Flutter 在窄屏上
  /// 自动换行为 2×2 排列，而不是依赖 [AlertDialog.actions] 在溢出时降级为竖排。
  /// content 主体部分通过 [ConstrainedBox] 限高 + [SingleChildScrollView] 可滚动，
  /// 防止步骤内容过长时把操作按钮挤出可视区域。
  @override
  Widget build(BuildContext context) {
    final sequence = _selectedSequence;
    final currentStep = _currentStep;
    final theme = Theme.of(context);
    final screenHeight = MediaQuery.sizeOf(context).height;
    final compactActionStyle = OutlinedButton.styleFrom(
      minimumSize: const Size(0, AppInteractionSizes.standardVisualControl),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    final compactFilledStyle = FilledButton.styleFrom(
      minimumSize: const Size(0, AppInteractionSizes.standardVisualControl),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );

    final dialog = AlertDialog(
      title: const AppHelpTitle(
        title: '固定顺序提示词',
        message: '可以先填入输入框再改，也可以直接发送当前步骤；发送后只会前进到下一步，不会自动连发。',
      ),
      content: SizedBox(
        width: 680,
        child: widget.sequences.isEmpty
            ? const Text('还没有可用的固定顺序提示词，请先去设置页添加。')
            // 用 ConstrainedBox 限定整个内容区最大高度，再用 Column 分配空间：
            // 头部（序列选择、步骤定位）紧凑固定，Flexible 步骤正文独立滚动，
            // Wrap 按钮固定在底部不参与滚动。
            : ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.min(
                    screenHeight * 0.74,
                    math.max(160.0, screenHeight - 200),
                  ),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final compact =
                        constraints.maxWidth < AppBreakpoints.formActions;
                    final selectorHeader = _buildSelectors(
                      context,
                      theme: theme,
                      sequence: sequence,
                      compact: compact,
                    );
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        selectorHeader,
                        if (sequence != null && sequence.steps.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.xs),
                          Text('当前步骤内容', style: theme.textTheme.titleSmall),
                          const SizedBox(height: AppSpacing.xxs),
                          Flexible(
                            child: SingleChildScrollView(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: AppSpacing.xxs,
                                ),
                                child: SelectableText(
                                  currentStep?.content ?? '',
                                ),
                              ),
                            ),
                          ),
                          // 操作按钮固定在内容底部，Wrap 在窄屏上自动换行为 2×2 布局
                          if (currentStep != null) ...[
                            const SizedBox(height: AppSpacing.xs),
                            Wrap(
                              spacing: AppSpacing.xs,
                              runSpacing: AppSpacing.xs,
                              children: [
                                OutlinedButton.icon(
                                  style: compactActionStyle,
                                  onPressed: _stepIndex > 0
                                      ? () {
                                          setState(() {
                                            _stepIndex -= 1;
                                          });
                                        }
                                      : null,
                                  icon: const Icon(
                                    Icons.arrow_back_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('上一步'),
                                ),
                                OutlinedButton.icon(
                                  style: compactActionStyle,
                                  onPressed:
                                      _stepIndex <
                                          (_selectedSequence?.steps.length ??
                                                  0) -
                                              1
                                      ? () {
                                          setState(() {
                                            _stepIndex += 1;
                                          });
                                        }
                                      : null,
                                  icon: const Icon(
                                    Icons.arrow_forward_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('下一步'),
                                ),
                                OutlinedButton.icon(
                                  style: compactActionStyle,
                                  onPressed: () {
                                    Navigator.of(context).pop(
                                      FixedPromptSequenceRunnerResult(
                                        action: FixedPromptSequenceRunnerAction
                                            .fillComposer,
                                        content: currentStep.content,
                                        nextStepIndex: _stepIndex,
                                        selectedSequenceId:
                                            _selectedSequence?.id,
                                      ),
                                    );
                                  },
                                  icon: const Icon(
                                    Icons.edit_note_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('填入输入框'),
                                ),
                                FilledButton.icon(
                                  style: compactFilledStyle,
                                  onPressed: widget.canSendDirectly
                                      ? () {
                                          Navigator.of(context).pop(
                                            FixedPromptSequenceRunnerResult(
                                              action:
                                                  FixedPromptSequenceRunnerAction
                                                      .sendStep,
                                              content: currentStep.content,
                                              nextStepIndex:
                                                  _resolveNextStepIndex(),
                                              selectedSequenceId:
                                                  _selectedSequence?.id,
                                            ),
                                          );
                                        }
                                      : null,
                                  icon: const Icon(
                                    Icons.send_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('发送当前步骤'),
                                ),
                              ],
                            ),
                          ],
                        ] else ...[
                          const SizedBox(height: AppSpacing.xs),
                          const Text('这个序列还没有步骤，请先去设置页补充内容。'),
                        ],
                      ],
                    );
                  },
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.of(context).pop(
              FixedPromptSequenceRunnerResult(
                action: FixedPromptSequenceRunnerAction.none,
                content: '',
                nextStepIndex: _stepIndex,
                selectedSequenceId: _selectedSequence?.id,
              ),
            );
          },
          child: const Text('关闭'),
        ),
      ],
    );
    return AppDialogActions(child: dialog);
  }

  Widget _buildSelectors(
    BuildContext context, {
    required ThemeData theme,
    required FixedPromptSequence? sequence,
    required bool compact,
  }) {
    final sequenceDropdown = AppDropdownField<String>(
      initialValue: sequence?.id,
      fillWidth: compact,
      isExpanded: true,
      items: widget.sequences
          .map((item) {
            return DropdownMenuItem(
              value: item.id,
              child: Text(item.name, overflow: TextOverflow.ellipsis),
            );
          })
          .toList(growable: false),
      onChanged: (value) {
        setState(() {
          _selectedSequenceId = value;
          _stepIndex = 0;
        });
      },
      decoration: compact
          ? const InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.symmetric(
                horizontal: 10,
                vertical: AppSpacing.xs,
              ),
            )
          : const InputDecoration(labelText: '选择序列'),
    );
    final stepDropdown = sequence != null && sequence.steps.isNotEmpty
        ? AppDropdownField<int>(
            initialValue: _stepIndex,
            fillWidth: compact,
            isExpanded: true,
            items: [
              for (var index = 0; index < sequence.steps.length; index += 1)
                DropdownMenuItem(
                  value: index,
                  child: Text(
                    '${index + 1}. ${_buildStepTitle(sequence.steps[index])}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (value) {
              if (value == null) return;
              setState(() {
                _stepIndex = value;
              });
            },
            decoration: compact
                ? const InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: AppSpacing.xs,
                    ),
                  )
                : const InputDecoration(labelText: '定位'),
          )
        : null;

    if (!compact) {
      return AppFieldGroup(children: [sequenceDropdown, ?stepDropdown]);
    }

    final labelStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget labeledRow(String label, String semanticsLabel, Widget field) => Row(
      children: [
        SizedBox(width: 40, child: Text(label, style: labelStyle)),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Semantics(label: semanticsLabel, child: field),
        ),
      ],
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        labeledRow('序列', '选择序列', sequenceDropdown),
        if (stepDropdown != null) ...[
          const SizedBox(height: 6),
          labeledRow('定位', '定位', stepDropdown),
        ],
      ],
    );
  }

  /// 构建步骤标题，空标题时使用 fallback。
  String _buildStepTitle(FixedPromptSequenceStep? step) {
    if (step == null) return '未命名步骤';
    final title = step.title.trim();
    return title.isNotEmpty ? title : '未命名步骤';
  }

  /// 规范化步骤索引，避免序列切换或步骤变更后越界。
  int _normalizeStepIndex(int rawIndex, int stepCount) {
    if (stepCount <= 0) {
      return 0;
    }

    if (rawIndex < 0) {
      return 0;
    }

    if (rawIndex >= stepCount) {
      return stepCount - 1;
    }

    return rawIndex;
  }

  /// 计算发送当前步骤后应该停留的下一步索引。
  int _resolveNextStepIndex() {
    final stepCount = _selectedSequence?.steps.length ?? 0;
    if (stepCount <= 0) {
      return 0;
    }

    return _stepIndex >= stepCount - 1 ? _stepIndex : _stepIndex + 1;
  }
}
