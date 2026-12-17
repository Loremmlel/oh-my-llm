import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/llm/llm_reasoning_effort.dart';
import 'package:oh_my_llm/core/widgets/llm_usage_widgets.dart';
import 'package:oh_my_llm/features/chat/application/workspace/chat_workspace_view_state.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/composer_helpers.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/controls/auto_retry_toggle.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/controls/thinking_toggle.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/controls/trailing_directive_toggle.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/workspace/chat_workspace_bindings.dart';

class ComposerSettingsSheet extends ConsumerWidget {
  const ComposerSettingsSheet({required this.bindings, super.key});
  final ChatWorkspaceComposerBindings bindings;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(chatWorkspaceComposerReadModelProvider);
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('更多设置', style: theme.textTheme.titleMedium),
              ConversationTokenUsage(summary: model.usageSummary),
              const SizedBox(height: 12),
              // 深度思考、自动重试与末尾指令自适应换行，避免小屏或大字号挤压
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  ThinkingToggle(
                    enabled: model.supportsReasoning,
                    value: model.supportsReasoning && model.reasoningEnabled,
                    onChanged: model.supportsReasoning
                        ? (value) {
                            bindings.onReasoningEnabledChanged?.call(value);
                          }
                        : null,
                  ),
                  AutoRetryToggle(
                    enabled: true,
                    value: model.autoRetryEnabled,
                    onChanged: (value) {
                      bindings.onAutoRetryEnabledChanged?.call(value);
                    },
                  ),
                  TrailingDirectiveToggle(
                    enabled: model.hasTrailingDirectiveContent,
                    value:
                        model.hasTrailingDirectiveContent &&
                        model.trailingDirectiveEnabled,
                    onChanged: model.hasTrailingDirectiveContent
                        ? (value) {
                            bindings.onTrailingDirectiveEnabledChanged?.call(
                              value,
                            );
                          }
                        : null,
                  ),
                ],
              ),
              AnimatedSize(
                duration: AppAnimations.resolve(
                  context,
                  AppAnimations.panelTransition,
                ),
                curve: AppAnimations.emphasizedCurve,
                alignment: Alignment.topCenter,
                child: model.supportsReasoning && model.reasoningEnabled
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(height: 12),
                          Text('思考强度', style: theme.textTheme.labelLarge),
                          const SizedBox(height: 8),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: SegmentedButton<ReasoningEffort>(
                              showSelectedIcon: false,
                              selected: {model.reasoningEffort},
                              onSelectionChanged: (values) {
                                bindings.onReasoningEffortChanged?.call(
                                  values.first,
                                );
                              },
                              segments: [
                                for (final effort in ReasoningEffort.values)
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
                      Navigator.of(context).pop();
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
                    Navigator.of(context).pop();
                    await bindings.onOpenMessageFilter();
                  },
                  leading: const Icon(Icons.filter_alt_outlined),
                  trailing: const Icon(Icons.chevron_right, size: 18),
                  title: Text(messageFilterLabel(model.excludedMessageCount)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
