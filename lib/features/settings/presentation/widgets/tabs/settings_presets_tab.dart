import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/navigation/app_destination.dart';
import 'package:oh_my_llm/core/widgets/notification_bubble/notification_bubble_context_ext.dart';
import 'package:oh_my_llm/features/settings/application/prompts/preset_prompts_controller.dart';
import 'package:oh_my_llm/features/settings/application/transfer/settings_transfer_coordinator_provider.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/preset_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_preparation.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/prompts/forms/silly_tavern_import_dialog.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/settings_widgets.dart';

class PresetsTab extends ConsumerWidget {
  const PresetsTab({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final presetPrompts = ref.watch(presetPromptsProvider);
    return KeyedSubtree(
      key: const ValueKey('settings_tab_content_presets'),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SettingsSectionCard(
            title: '预设 Prompt',
            titleStyle: Theme.of(context).textTheme.titleLarge,
            description:
                '配置可在聊天页选择的预设 Prompt，支持 system、前置、最新输入前与后置上下文，并记住最近一次使用的选择。',
            action: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () => _openPresetPromptEditor(context),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('新增预设'),
                ),
                OutlinedButton.icon(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const SillyTavernImportDialog(),
                  ),
                  icon: const Icon(Icons.file_download_outlined),
                  label: const Text('导入 SillyTavern'),
                ),
              ],
            ),
            child: PresetPromptsList(
              templates: presetPrompts,
              onCopyToClipboardRequested: (template) {
                return _copyPresetPromptToClipboard(context, ref, template);
              },
              onEditRequested: (template) =>
                  _openPresetPromptEditor(context, initialValue: template),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _copyPresetPromptToClipboard(
  BuildContext context,
  WidgetRef ref,
  PresetPrompt source,
) async {
  final preparation = ref
      .read(settingsTransferCoordinatorProvider)
      .exportPreset(source);
  if (preparation is! SettingsExportBatch) return;
  final exposed = preparation.exposeJson(confirmedSensitive: false);
  if (exposed is! SettingsExportJsonExposed) return;
  await Clipboard.setData(ClipboardData(text: exposed.text));
  if (context.mounted) {
    context.showBubble('已复制预设 Prompt 到剪贴板');
  }
}

Future<void> _openPresetPromptEditor(
  BuildContext context, {
  PresetPrompt? initialValue,
}) {
  return context.pushNamed<void>(
    AppRouteName.presetEditor,
    pathParameters: {'id': initialValue?.id ?? 'new'},
  );
}
