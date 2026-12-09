import 'package:oh_my_llm/core/llm/llm_api_protocol.dart';
import 'package:oh_my_llm/core/llm/llm_event.dart';
import 'package:oh_my_llm/core/llm/llm_reasoning_effort.dart';
import 'package:oh_my_llm/core/llm/llm_request.dart';
import 'package:oh_my_llm/core/llm/protocols/anthropic/anthropic_parser.dart';
import 'package:oh_my_llm/core/llm/protocols/llm_input_encoder.dart';
import 'package:oh_my_llm/core/llm/protocols/streaming_protocol_client.dart';

class AnthropicMessagesClient extends StreamingProtocolClient {
  AnthropicMessagesClient({required super.transport})
    : super(protocol: LlmApiProtocol.anthropic);
  @override
  AnthropicParser createParser(Uri uri) =>
      AnthropicParser(protocol: protocol, uri: uri);
  @override
  Map<String, Object> buildPayload(LlmRequest request, Uri uri, int attempt) {
    if (request.options.maxOutputTokens == null) {
      throw const LlmException(
        'Messages 必须指定 maxOutputTokens',
        kind: LlmFailureKind.invalidRequest,
      );
    }
    return <String, Object>{
      'model': request.target.model,
      'stream': true,
      'max_tokens': request.options.maxOutputTokens!,

      ...encodeLlmInput(request, uri),
      ...encodeLlmTools(request),
      ...encodeLlmOptions(request),
      // 只在模型支持 reasoning 且当前会话启用时发送，其余情况省略。
      if (request.options.reasoningEffort case final effort?) ...{
        'thinking': {'type': 'adaptive', 'display': 'summarized'},
        'output_config': {'effort': _anthropicEffort(effort)},
      },
    };
  }

  /// 应用层 reasoning effort 到 Anthropic 值的映射。
  ///
  /// xhigh 与 max 同为 max（协议侧最高档），low/medium/high 原样透传。
  static String _anthropicEffort(ReasoningEffort effort) {
    return switch (effort) {
      ReasoningEffort.low => 'low',
      ReasoningEffort.medium => 'medium',
      ReasoningEffort.high => 'high',
      ReasoningEffort.xhigh || ReasoningEffort.max => 'max',
    };
  }
}
