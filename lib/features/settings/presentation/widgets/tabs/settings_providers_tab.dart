import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/utils/app_utils.dart';
import 'package:oh_my_llm/core/widgets/notification_bubble/notification_bubble_context_ext.dart';
import 'package:oh_my_llm/features/settings/application/providers/llm_model_configs_controller.dart';
import 'package:oh_my_llm/features/settings/application/providers/model_catalog_workflow.dart';
import 'package:oh_my_llm/features/settings/domain/models/providers/llm_provider_config.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/settings_widgets.dart';

class ProvidersTab extends ConsumerWidget {
  const ProvidersTab({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final modelProviders = ref.watch(llmProviderConfigsProvider);
    return KeyedSubtree(
      key: const ValueKey('settings_tab_content_providers'),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppContentWidths.wide,
              ),
              child: ModelConfigsList(
                providers: modelProviders,
                onBatchAddModelsRequested: (provider) => _showModelConfigDialog(
                  context,
                  ref,
                  provider: provider,
                  initialBatchMode: true,
                ),
                onEditProviderRequested: (provider) => showModelProviderDialog(
                  context,
                  ref,
                  initialValue: provider,
                ),
                onAddModelRequested: (provider) =>
                    _showModelConfigDialog(context, ref, provider: provider),
                onEditModelRequested: (provider, model) =>
                    _showModelConfigDialog(
                      context,
                      ref,
                      provider: provider,
                      initialValue: model,
                    ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> showModelProviderDialog(
  BuildContext context,
  WidgetRef ref, {
  LlmProviderConfig? initialValue,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return ModelProviderFormDialog(
        initialValue: initialValue,
        onSubmit: (formData) async {
          await _saveSettingsItem(
            context,
            isEditing: initialValue != null,
            createdMessage: '服务商已保存',
            updatedMessage: '服务商已更新',
            onSave: () {
              final provider = LlmProviderConfig(
                id: initialValue?.id ?? generateEntityId(),
                name: formData.name,
                apiUrl: formData.apiUrl,
                apiKey: formData.apiKey,
                apiProtocol: formData.apiProtocol,
                models: initialValue?.models ?? const [],
              );

              return ref
                  .read(llmProviderConfigsProvider.notifier)
                  .upsertProvider(provider);
            },
          );
        },
      );
    },
  );
}

Future<void> _showModelConfigDialog(
  BuildContext context,
  WidgetRef ref, {
  required LlmProviderConfig provider,
  LlmProviderModelConfig? initialValue,
  bool initialBatchMode = false,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return ModelConfigFormDialog(
        provider: provider,
        initialBatchMode: initialBatchMode,
        initialValue: initialValue,
        fetchModels: ref.read(modelCatalogWorkflowProvider).fetch,
        onSubmit: (formData) async {
          await _saveSettingsItem(
            context,
            isEditing: initialValue != null,
            createdMessage: '模型已保存',
            updatedMessage: '模型已更新',
            onSave: () {
              final model = LlmProviderModelConfig(
                id: initialValue?.id ?? generateEntityId(),
                displayName: formData.displayName,
                modelName: formData.modelName,
                supportsReasoning: formData.supportsReasoning,
                supportsImageInput: formData.supportsImageInput,
              );

              return ref
                  .read(llmProviderConfigsProvider.notifier)
                  .upsertModel(providerId: provider.id, model: model);
            },
          );
        },
        onBatchAdd: (items) async {
          final models = items
              .map(
                (item) => LlmProviderModelConfig(
                  id: generateEntityId(),
                  displayName: item.displayName,
                  modelName: item.modelName,
                  supportsReasoning: item.supportsReasoning,
                  supportsImageInput: item.supportsImageInput,
                ),
              )
              .toList();

          final addedCount = await ref
              .read(llmProviderConfigsProvider.notifier)
              .upsertModels(providerId: provider.id, models: models);

          if (context.mounted) {
            context.showBubble('已添加 $addedCount 个模型');
          }
        },
      );
    },
  );
}

Future<void> _saveSettingsItem(
  BuildContext context, {
  required bool isEditing,
  required String createdMessage,
  required String updatedMessage,
  required Future<void> Function() onSave,
}) async {
  await onSave();
  if (context.mounted) {
    context.showBubble(isEditing ? updatedMessage : createdMessage);
  }
}
