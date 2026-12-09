import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:oh_my_llm/app/composition/llm_bindings.dart';
import 'package:oh_my_llm/core/llm/llm_api_protocol.dart';
import 'package:oh_my_llm/core/llm/llm_request.dart';
import 'package:oh_my_llm/core/persistence/app_database_provider.dart';
import 'package:oh_my_llm/features/agent/application/agent_workspace_controller.dart';
import 'package:oh_my_llm/features/agent/data/sqlite_agent_store.dart';
import 'package:oh_my_llm/features/settings/application/prompts/preset_prompts_controller.dart';
import 'package:oh_my_llm/features/settings/application/providers/llm_model_configs_controller.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/preset_prompt.dart';

List<Override> createAgentBindings() => [
  agentPresetsProvider.overrideWith(
    (ref) => [
      for (final preset in ref.watch(presetPromptsProvider))
        if (preset.syntax == PresetPromptSyntax.plain)
          (
            name: preset.name,
            content: preset.messages
                .where((m) => m.enabled && m.content.trim().isNotEmpty)
                .map((m) => m.content)
                .join('\n\n'),
          ),
    ],
  ),
  agentClientProvider.overrideWith((ref) => ref.watch(llmClientProvider)),
  agentStoreProvider.overrideWith(
    (ref) => SqliteAgentStore(ref.watch(appDatabaseProvider)),
  ),
  agentModelsProvider.overrideWith(
    (ref) => [
      for (final model in ref.watch(llmModelConfigsProvider))
        AgentModel(
          id: model.id,
          label: '${model.providerName} / ${model.displayName}',
          target: LlmRequestTarget(
            protocol: model.apiProtocol,
            endpoint: model.apiUrl,
            apiKey: model.apiKey,
            model: model.modelName,
          ),
          options: LlmGenerationOptions(
            maxOutputTokens: agentDefaultGenerationOptions.maxOutputTokens,
            responseHeaderTimeout:
                agentDefaultGenerationOptions.responseHeaderTimeout,
            streamIdleTimeout: agentDefaultGenerationOptions.streamIdleTimeout,
            protocolOptions: model.apiProtocol == LlmApiProtocol.anthropic
                ? const MessagesOptions(automaticCacheControl: true)
                : null,
          ),
        ),
    ],
  ),
];
