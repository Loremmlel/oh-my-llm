import 'package:oh_my_llm/core/http/llm_http_stream_transport.dart';
import 'package:oh_my_llm/core/llm/llm_api_protocol.dart';
import 'package:oh_my_llm/core/llm/llm_request.dart';
import 'package:oh_my_llm/core/llm/protocols/chat_completions/chat_completions_parser.dart';
import 'package:oh_my_llm/core/llm/protocols/llm_input_encoder.dart';
import 'package:oh_my_llm/core/llm/protocols/streaming_protocol_client.dart';

class ChatCompletionsClient extends StreamingProtocolClient {
  ChatCompletionsClient({required super.transport})
    : super(protocol: LlmApiProtocol.chatCompletions);
  @override
  ChatCompletionsParser createParser(Uri uri) =>
      ChatCompletionsParser(protocol: protocol, uri: uri);
  @override
  Map<String, Object> buildPayload(LlmRequest request, Uri uri, int attempt) {
    return <String, Object>{
      'model': request.target.model,
      'stream': true,
      if (attempt == 1) 'stream_options': {'include_usage': true},
      ...encodeLlmInput(request, uri),
      ...encodeLlmTools(request),
      ...encodeLlmOptions(request),
      // 只在模型支持 reasoning 且当前会话启用时发送，其余情况省略。
      if (request.options.reasoningEffort case final effort?)
        'reasoning_effort': effort.apiValue,
    };
  }

  @override
  bool retryWithoutUsage(LlmHttpTransportException error) {
    final body = error.responseBody?.toLowerCase() ?? '';
    return (error.statusCode == 400 || error.statusCode == 422) &&
        (body.contains('stream_options') || body.contains('include_usage'));
  }
}
