import 'package:oh_my_llm/core/llm/llm_api_protocol.dart';
import 'package:oh_my_llm/core/llm/llm_endpoint_resolver.dart';
import 'package:oh_my_llm/features/settings/domain/models/providers/llm_provider_config.dart';

/// 纯函数：按导入优先级合并服务商及其模型。
List<LlmProviderConfig> mergeImportedLlmProviders({
  required List<LlmProviderConfig> local,
  required List<LlmProviderConfig> incoming,
}) {
  final updated = [...local];

  for (final incomingProvider in incoming) {
    var existingIndex = updated.indexWhere(
      (provider) => provider.id == incomingProvider.id,
    );

    if (existingIndex != -1) {
      final existingProvider = updated[existingIndex];
      updated[existingIndex] = incomingProvider.copyWith(
        models: _mergeModels(existingProvider.models, incomingProvider.models),
      );
      continue;
    }

    final incomingKey = buildLlmProviderEquivalenceKey(incomingProvider);
    existingIndex = updated.indexWhere(
      (provider) => buildLlmProviderEquivalenceKey(provider) == incomingKey,
    );
    if (existingIndex == -1) {
      updated.add(incomingProvider);
      continue;
    }

    final existingProvider = updated[existingIndex];
    updated[existingIndex] = existingProvider.copyWith(
      models: _mergeModels(existingProvider.models, incomingProvider.models),
    );
  }

  return sortProviderConfigs(updated);
}

List<LlmProviderModelConfig> _mergeModels(
  List<LlmProviderModelConfig> local,
  List<LlmProviderModelConfig> incoming,
) {
  final merged = [...local];
  final modelNames = local.map((model) => model.modelName).toSet();
  for (final model in incoming) {
    if (modelNames.add(model.modelName)) {
      merged.add(model);
    }
  }
  return merged;
}

typedef LlmProviderEquivalenceKey = ({
  LlmApiProtocol apiProtocol,
  String apiRoot,
  String apiKey,
});

/// 构建导入合并使用的服务商等价键。
///
/// 无效历史 URL 保留 trim 后原值，避免导入流程崩溃或把不同坏配置误合并。
LlmProviderEquivalenceKey buildLlmProviderEquivalenceKey(
  LlmProviderConfig provider, {
  LlmEndpointResolver resolver = const LlmEndpointResolver(),
}) {
  String apiRoot;
  try {
    apiRoot = resolver.resolveApiRoot(provider.apiUrl).toString();
  } on LlmEndpointResolverException {
    apiRoot = provider.apiUrl.trim();
  }
  return (
    apiProtocol: provider.apiProtocol,
    apiRoot: apiRoot,
    apiKey: provider.apiKey,
  );
}
