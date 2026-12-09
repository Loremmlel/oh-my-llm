import 'package:oh_my_llm/core/llm/llm_content.dart';
import 'package:oh_my_llm/core/llm/llm_event.dart';
import 'package:oh_my_llm/core/llm/llm_request.dart';
import 'package:oh_my_llm/core/llm/llm_usage.dart';

/// 发起网络请求前创建独占累积器，增量显示与完整结果共享计时和折叠。
class LlmResponseAccumulator {
  LlmResponseAccumulator({this.elapsed});

  final _clock = Stopwatch()..start();
  final Duration Function()? elapsed;
  Duration? _firstOutputAt;
  Duration get _now => elapsed?.call() ?? _clock.elapsed;
  final _content = StringBuffer();
  final _reasoning = StringBuffer();
  String get content => _content.toString();
  String get reasoningContent => _reasoning.toString();
  String? _finishReason;
  LlmUsage? _usage;

  void add(LlmTextDelta event) {
    if (!event.isEmpty) _firstOutputAt ??= _now;
    _content.write(event.contentDelta);
    _reasoning.write(event.reasoningDelta);
    _finishReason = event.finishReason ?? _finishReason;
    if (event.usage case final update?) {
      _usage = _usage?.merge(update) ?? update;
    }
  }

  LlmResult finish({
    String? diagnosticBody,
    String? completedText,
    LlmRequest? request,
    Uri? endpoint,
    List<Map<String, Object?>>? nativeItems,
    List<LlmToolCall> toolCalls = const [],
    LlmStopKind? stopKind,
    String? rawFinishReason,
    String? requestId,
  }) {
    final names =
        request?.tools.map((tool) => tool.name).toSet() ?? const <String>{};
    final ids = <String>{};
    if (toolCalls.length > maxLlmToolCalls) {
      throw const LlmException('工具调用数量超过限制');
    }
    for (final call in toolCalls) {
      if (!ids.add(call.callId) || !names.contains(call.name)) {
        throw const LlmException('工具调用名称未知或 ID 重复');
      }
    }
    if (toolCalls.isNotEmpty &&
        request != null &&
        (request.toolChoice is LlmToolNone ||
            (request.parallelToolCalls == false && toolCalls.length > 1) ||
            (switch (request.toolChoice) {
              LlmToolNamed(:final name) => toolCalls.any(
                (call) => call.name != name,
              ),
              _ => false,
            }))) {
      throw const LlmException('返回的工具调用违反请求选择约束');
    }
    final usage = _usage ?? (_firstOutputAt == null ? null : const LlmUsage());
    return LlmResult(
      requestId: requestId,
      content: completedText ?? content,
      reasoningContent: reasoningContent,
      finishReason: rawFinishReason ?? _finishReason,
      usage: usage?.merge(
        LlmUsage(outputDuration: _now, timeToFirstToken: _firstOutputAt),
      ),
      diagnosticBody: _content.isEmpty && _reasoning.isEmpty
          ? diagnosticBody
          : null,
      assistantTurn: request == null || endpoint == null || nativeItems == null
          ? null
          : LlmAssistantTurn(
              replay: LlmReplayEnvelope(
                protocol: request.target.protocol,
                endpoint: endpoint,
                model: request.target.model,
                items: nativeItems,
              ),
              text: completedText ?? content,
              reasoning: reasoningContent,
              toolCalls: toolCalls,
            ),
      stopKind:
          stopKind ??
          switch (_finishReason) {
            'stop' => LlmStopKind.completed,
            'length' => LlmStopKind.incomplete,
            'refusal' || 'content_filter' => LlmStopKind.refused,
            _ => LlmStopKind.unknown,
          },
    );
  }
}
