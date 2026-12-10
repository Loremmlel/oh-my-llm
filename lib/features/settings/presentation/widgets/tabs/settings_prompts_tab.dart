import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/navigation/app_destination.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_entrance_transition.dart';
import 'package:oh_my_llm/features/settings/application/prompts/fixed_prompt_sequences_controller.dart';
import 'package:oh_my_llm/features/settings/application/prompts/memory_prompts_controller.dart';
import 'package:oh_my_llm/features/settings/application/prompts/template_prompts_controller.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/fixed_prompt_sequence.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/memory_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/template_prompt.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/settings_widgets.dart';

class PromptsTab extends ConsumerWidget {
  const PromptsTab(this.category, {super.key});
  final int? category;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fixedPromptSequences = ref.watch(fixedPromptSequencesProvider);
    final memoryPrompts = ref.watch(memoryPromptsProvider);
    final templatePrompts = ref.watch(templatePromptsProvider);
    return KeyedSubtree(
      key: const ValueKey('settings_tab_content_prompts'),
      child: AppSurfaceReveal(
        surfaceColor: Theme.of(context).scaffoldBackgroundColor,
        revealKey: category ?? 'all',
        slideOffsetY: 4,
        child: ListView(
          key: PageStorageKey('settings-prompts-${category ?? 'all'}'),
          padding: const EdgeInsets.all(16),
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppContentWidths.wide,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (category == null) ...[
                      Text(
                        '提示词总览',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        '3 个分类 · ${memoryPrompts.length + templatePrompts.length + fixedPromptSequences.length} 项',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      const Divider(height: 1),
                      const SizedBox(height: AppSpacing.lg),
                    ],
                    if (category == null || category == 0)
                      SettingsSectionCard(
                        title: '记忆总结提示词',
                        useSideHeader: category == null,
                        titleStyle: category == null
                            ? null
                            : Theme.of(context).textTheme.titleLarge,
                        status: Text(
                          '${memoryPrompts.length} 项 · 检查点总结',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        description: '配置聊天页创建检查点时可选择的总结提示词，用于适配不同场景下的记忆沉淀方式。',
                        action: FilledButton.icon(
                          onPressed: () => _openMemoryPromptEditor(context),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('新增记忆提示词'),
                        ),
                        child: MemoryPromptsList(
                          onDelete: ref
                              .read(memoryPromptsProvider.notifier)
                              .deleteById,
                          memoryPrompts: memoryPrompts,
                          onEditRequested: (memoryPrompt) =>
                              _openMemoryPromptEditor(
                                context,
                                initialValue: memoryPrompt,
                              ),
                        ),
                      ),
                    if (category == null) ...[
                      const SizedBox(height: AppSpacing.lg),
                      const Divider(height: 1),
                      const SizedBox(height: AppSpacing.lg),
                    ],
                    if (category == null || category == 1)
                      SettingsSectionCard(
                        title: '模板提示词',
                        useSideHeader: category == null,
                        titleStyle: category == null
                            ? null
                            : Theme.of(context).textTheme.titleLarge,
                        status: Text(
                          '${templatePrompts.length} 项 · 输入与变量',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        description:
                            '配置可在聊天页临时应用的变量模板。使用 {{变量名}} 声明注入位，{{正文}} 对应主输入框。',
                        action: FilledButton.icon(
                          onPressed: () => _openTemplatePromptEditor(context),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('新增模板提示词'),
                        ),
                        child: TemplatePromptsList(
                          onDelete: ref
                              .read(templatePromptsProvider.notifier)
                              .deleteById,
                          templatePrompts: templatePrompts,
                          onEditRequested: (templatePrompt) =>
                              _openTemplatePromptEditor(
                                context,
                                initialValue: templatePrompt,
                              ),
                        ),
                      ),
                    if (category == null) ...[
                      const SizedBox(height: AppSpacing.lg),
                      const Divider(height: 1),
                      const SizedBox(height: AppSpacing.lg),
                    ],
                    if (category == null || category == 2)
                      SettingsSectionCard(
                        title: '固定顺序提示词',
                        useSideHeader: category == null,
                        titleStyle: category == null
                            ? null
                            : Theme.of(context).textTheme.titleLarge,
                        status: Text(
                          '${fixedPromptSequences.length} 项 · 分步发送',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        description: '配置可逐步发送的用户提示词序列，适合做模型对比测试，不会自动整组连发。',
                        action: FilledButton.icon(
                          onPressed: () =>
                              _openFixedPromptSequenceEditor(context),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('新增序列'),
                        ),
                        child: FixedPromptSequencesList(
                          onDelete: ref
                              .read(fixedPromptSequencesProvider.notifier)
                              .deleteById,
                          sequences: fixedPromptSequences,
                          onEditRequested: (sequence) =>
                              _openFixedPromptSequenceEditor(
                                context,
                                initialValue: sequence,
                              ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _openMemoryPromptEditor(
  BuildContext context, {
  MemoryPrompt? initialValue,
}) {
  return context.pushNamed<void>(
    AppRouteName.memoryPromptEditor,
    pathParameters: {'id': initialValue?.id ?? 'new'},
  );
}

Future<void> _openTemplatePromptEditor(
  BuildContext context, {
  TemplatePrompt? initialValue,
}) {
  return context.pushNamed<void>(
    AppRouteName.templatePromptEditor,
    pathParameters: {'id': initialValue?.id ?? 'new'},
  );
}

Future<void> _openFixedPromptSequenceEditor(
  BuildContext context, {
  FixedPromptSequence? initialValue,
}) {
  return context.pushNamed<void>(
    AppRouteName.fixedSequenceEditor,
    pathParameters: {'id': initialValue?.id ?? 'new'},
  );
}
