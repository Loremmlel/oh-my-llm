import 'dart:convert';

import 'package:oh_my_llm/core/http/sse_event_decoder.dart';
import 'package:oh_my_llm/core/llm/llm_api_protocol.dart';
import 'package:oh_my_llm/core/llm/llm_content.dart';
import 'package:oh_my_llm/core/llm/llm_event.dart';
import 'package:oh_my_llm/core/llm/protocols/llm_response_accumulator.dart';

typedef LlmParseResult = ({LlmTextDelta? chunk, bool isDone, bool recognized});

Object? decodeSseJson(String data, LlmApiProtocol protocol, Uri uri) {
  try {
    return jsonDecode(data);
  } on FormatException {
    throw LlmException(
      'SSE 数据解析失败：${data.length > 100 ? '${data.substring(0, 100)}…' : data}',
      protocol: protocol,
      uri: uri,
      responseBody: data,
    );
  }
}

int? nonNegativeIntOrNull(Object? value) =>
    value is int && value >= 0 ? value : null;

abstract class StreamingProtocolParser {
  final _deltas = <LlmToolArgumentsDelta>[];
  void addToolDelta(LlmToolArgumentsDelta delta) => _deltas.add(delta);
  List<LlmToolArgumentsDelta> takeToolDeltas() {
    if (_deltas.isEmpty) return const [];
    final result = _deltas.toList();
    _deltas.clear();
    return result;
  }

  LlmParseResult parse(SseEvent event);
  List<LlmToolCall> finishToolCalls();
  List<Map<String, Object?>>? replayItems(
    LlmResponseAccumulator accumulated,
    List<LlmToolCall> calls,
  );
  LlmStopKind? get stopKind => null;
  String? get rawFinishReason => null;
  String? get completedText => null;
  void validateEvent(SseEvent event, {required bool toolsDeclared}) {}
}
