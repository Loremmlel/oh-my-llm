import 'package:oh_my_llm/core/llm/llm_api_protocol.dart';
import 'package:oh_my_llm/core/llm/llm_request.dart';
import 'package:oh_my_llm/core/llm/protocols/llm_input_encoder.dart';
import 'package:oh_my_llm/core/llm/protocols/responses/responses_parser.dart';
import 'package:oh_my_llm/core/llm/protocols/streaming_protocol_client.dart';

class ResponsesClient extends StreamingProtocolClient {
  ResponsesClient({required super.transport})
    : super(protocol: LlmApiProtocol.responses);
  @override
  ResponsesParser createParser(Uri uri) =>
      ResponsesParser(protocol: protocol, uri: uri);
  @override
  Map<String, Object> buildPayload(LlmRequest request, Uri uri, int attempt) {
    final reasoning = <String, Object>{
      if (request.options.reasoningEffort case final effort?)
        'effort': effort.apiValue,
      if (request.options.protocolOptions case ResponsesOptions(
        reasoningSummary: ResponsesReasoningSummary.auto,
      ))
        'summary': 'auto',
      if (request.options.protocolOptions case ResponsesOptions(
        reasoningContext: ResponsesReasoningContext.currentTurn,
      ))
        'context': 'current_turn',
    };
    return <String, Object>{
      'model': request.target.model,
      'stream': true,
      // 客户端无状态模式：不落服务端存储，也不发送续接字段。
      'store': false,
      ...encodeLlmInput(request, uri),
      ...encodeLlmTools(request),
      ...encodeLlmOptions(request),
      if (request.hasNativeContext) 'include': ['reasoning.encrypted_content'],
      if (reasoning.isNotEmpty) 'reasoning': reasoning,
    };
  }
}
