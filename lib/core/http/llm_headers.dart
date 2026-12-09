import 'package:oh_my_llm/core/llm/llm_api_protocol.dart';

Map<String, String> llmAuthHeaders(LlmApiProtocol protocol, String apiKey) =>
    switch (protocol) {
      LlmApiProtocol.anthropic => {
        'x-api-key': apiKey,
        'anthropic-version': '2023-06-01',
      },
      LlmApiProtocol.chatCompletions ||
      LlmApiProtocol.responses => {'Authorization': 'Bearer $apiKey'},
    };

Map<String, String> mergeHeadersCaseInsensitive(
  Map<String, String> defaults,
  Map<String, String> overrides,
) {
  final result = <String, String>{...defaults};
  final keyByLowerName = <String, String>{
    for (final key in result.keys) key.toLowerCase(): key,
  };
  for (final entry in overrides.entries) {
    final lowerName = entry.key.toLowerCase();
    final oldKey = keyByLowerName[lowerName];
    if (oldKey != null) result.remove(oldKey);
    result[entry.key] = entry.value;
    keyByLowerName[lowerName] = entry.key;
  }
  return result;
}
