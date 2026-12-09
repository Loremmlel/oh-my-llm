import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_llm/core/http/sse_event_decoder.dart';
import 'package:oh_my_llm/core/llm/llm_api_protocol.dart';
import 'package:oh_my_llm/core/llm/llm_content.dart';
import 'package:oh_my_llm/core/llm/llm_event.dart';
import 'package:oh_my_llm/core/llm/llm_usage.dart';
import 'package:oh_my_llm/core/llm/protocols/responses/responses_parser.dart';

void main() {
  const protocol = LlmApiProtocol.responses;
  final uri = Uri.parse('https://api.example.com/v1/responses');

  /// 构造解析器（默认每用例一个实例，状态不跨用例共享）。
  ResponsesParser newParser() => ResponsesParser(protocol: protocol, uri: uri);

  /// 从 data 文本构造 SSE 事件（rawData 带 data: 前缀）。
  SseEvent event(String data) => SseEvent(data: data, rawData: 'data: $data');

  test('工具参数按 UTF-8 累计，跨片段字符刚好达到上限后拒绝再追加', () {
    final parser = newParser();
    parser.parse(
      event(
        jsonEncode({
          'type': 'response.output_item.added',
          'output_index': 0,
          'item': {
            'id': 'item',
            'type': 'function_call',
            'arguments': 'a' * (maxLlmToolBytes - 4),
          },
        }),
      ),
    );
    void append(String delta) {
      parser.parse(
        event(
          jsonEncode({
            'type': 'response.function_call_arguments.delta',
            'output_index': 0,
            'item_id': 'item',
            'delta': delta,
          }),
        ),
      );
    }

    append('\uD83D');
    append('\uDE00');
    expect(
      (parser.nativeItems.single['arguments'] as String).endsWith('😀'),
      isTrue,
    );
    expect(() => append('x'), throwsA(isA<LlmException>()));
  });

  // ── 文本四通道 ────────────────────────────────────────────────

  group('文本增量', () {
    test('response.output_text.delta → contentDelta', () {
      final result = newParser().parse(
        event('{"type":"response.output_text.delta","delta":"你好"}'),
      );
      expect(result.recognized, isTrue);
      expect(result.chunk!.contentDelta, '你好');
      expect(result.chunk!.reasoningDelta, isEmpty);
    });

    test('response.reasoning_summary_text.delta → reasoningDelta', () {
      final result = newParser().parse(
        event('{"type":"response.reasoning_summary_text.delta","delta":"摘要"}'),
      );
      expect(result.chunk!.reasoningDelta, '摘要');
      expect(result.chunk!.contentDelta, isEmpty);
    });

    test('response.reasoning_text.delta → reasoningDelta', () {
      final result = newParser().parse(
        event('{"type":"response.reasoning_text.delta","delta":"详细推理"}'),
      );
      expect(result.chunk!.reasoningDelta, '详细推理');
      expect(result.chunk!.contentDelta, isEmpty);
    });

    test('response.refusal.delta → 用户可见 contentDelta', () {
      final result = newParser().parse(
        event('{"type":"response.refusal.delta","delta":"抱歉，我无法回答"}'),
      );
      expect(result.chunk!.contentDelta, '抱歉，我无法回答');
      expect(result.chunk!.reasoningDelta, isEmpty);
    });
  });

  // ── finish reason 归一化 ──────────────────────────────────────

  group('finish reason 归一化', () {
    test('response.completed → finishReason stop', () {
      final result = newParser().parse(event('{"type":"response.completed"}'));
      expect(result.recognized, isTrue);
      expect(result.isDone, isTrue);
      expect(result.chunk!.finishReason, 'stop');
    });

    test('response.incomplete + max_output_tokens → length', () {
      final result = newParser().parse(
        event(
          '{"type":"response.incomplete","response":{"incomplete_details":{"reason":"max_output_tokens"}}}',
        ),
      );
      expect(result.chunk!.finishReason, 'length');
      expect(result.isDone, isTrue);
    });

    test('response.incomplete 其他 reason → 保留原值', () {
      final result = newParser().parse(
        event(
          '{"type":"response.incomplete","response":{"incomplete_details":{"reason":"content_filter"}}}',
        ),
      );
      expect(result.chunk!.finishReason, 'content_filter');
    });
  });

  // ── 错误事件 ──────────────────────────────────────────────────

  group('错误事件', () {
    test('error 事件 → 提取顶层 message/code 抛异常', () {
      expect(
        () => newParser().parse(
          event(
            '{"type":"error","message":"invalid api key","code":"invalid_api_key"}',
          ),
        ),
        throwsA(
          isA<LlmException>()
              .having((e) => e.message, 'message', 'invalid api key')
              .having((e) => e.apiErrorCode, 'apiErrorCode', 'invalid_api_key')
              .having((e) => e.protocol, 'protocol', protocol)
              .having((e) => e.uri, 'uri', uri),
        ),
      );
    });

    test('response.failed → 从 response 提取错误与用量后抛异常', () {
      expect(
        () => newParser().parse(
          event(
            '{"type":"response.failed","response":{'
            '"error":{"code":"server_error","message":"Server had an error"},'
            '"usage":{"input_tokens":100,"output_tokens":8,'
            '"input_tokens_details":{"cached_tokens":40}}}}',
          ),
        ),
        throwsA(
          isA<LlmException>()
              .having((e) => e.message, 'message', 'Server had an error')
              .having((e) => e.apiErrorCode, 'apiErrorCode', 'server_error')
              .having((e) => e.protocol, 'protocol', protocol)
              .having((e) => e.uri, 'uri', uri)
              .having(
                (e) => e.usage,
                'usage',
                const LlmUsage(
                  inputTokens: 100,
                  outputTokens: 8,
                  cachedInputTokens: 40,
                ),
              ),
        ),
      );
    });
  });

  // ── response.done ─────────────────────────────────────────────

  group('response.done', () {
    test('只做完整性检查，不追加其中完整文本', () {
      final parser = newParser();
      parser.parse(
        event('{"type":"response.output_text.delta","delta":"第一段 "}'),
      );
      parser.parse(
        event('{"type":"response.output_text.delta","delta":"第二段"}'),
      );

      final done = parser.parse(
        event(
          '{"type":"response.done","response":{"output":[{"type":"message","content":[{"type":"output_text","text":"第一段 第二段"}]}]}}',
        ),
      );
      expect(done.chunk, isNull);
      expect(done.isDone, isTrue);
      expect(done.recognized, isTrue);
    });
  });

  group('内容项 done 事件', () {
    test('完整文本或推理只做校验，不重复追加增量', () {
      for (final data in [
        '{"type":"response.output_text.done","text":"完整正文"}',
        '{"type":"response.reasoning_summary_text.done","text":"完整推理"}',
        '{"type":"response.refusal.done","refusal":"完整拒绝"}',
        '{"type":"response.content_part.done","part":{"type":"output_text","text":"完整正文"}}',
        '{"type":"response.output_item.done","output_index":0,"item":{"type":"message","id":"m","role":"assistant","content":[]}}',
      ]) {
        final result = newParser().parse(event(data));
        expect(result.chunk, isNull, reason: data);
        expect(result.isDone, isFalse, reason: data);
        expect(result.recognized, isTrue, reason: data);
      }
    });
  });

  // ── usage ─────────────────────────────────────────────────────

  group('usage 提取', () {
    test('response.usage 自然携带时映射为 LlmUsage', () {
      final chunk = newParser()
          .parse(
            event(
              '{"type":"response.completed","response":{"usage":{"input_tokens":10,"output_tokens":20,'
              '"output_tokens_details":{"reasoning_tokens":5},'
              '"input_tokens_details":{"cached_tokens":3,"cache_write_tokens":0}}}}',
            ),
          )
          .chunk;
      expect(
        chunk!.usage,
        const LlmUsage(
          inputTokens: 10,
          outputTokens: 20,
          reasoningTokens: 5,
          cachedInputTokens: 3,
          cacheWriteInputTokens: 0,
        ),
      );
    });
  });

  // ── 格式错误与未知事件 ────────────────────────────────────────

  group('格式错误与未知事件', () {
    test('malformed JSON → 抛 LlmException', () {
      expect(
        () => newParser().parse(event('{not valid json}')),
        throwsA(
          isA<LlmException>()
              .having((e) => e.message, 'message', contains('SSE 数据解析失败'))
              .having((e) => e.protocol, 'protocol', protocol)
              .having((e) => e.uri, 'uri', uri)
              .having(
                (e) => e.responseBody,
                'responseBody',
                '{not valid json}',
              ),
        ),
      );
    });

    test('未知/生命周期事件类型 → 忽略（不产生 chunk）', () {
      for (final type in [
        'response.created',
        'response.in_progress',
        'response.output_item.added',
      ]) {
        final result = newParser().parse(event('{"type":"$type"}'));
        expect(result.chunk, isNull, reason: type);
        expect(result.isDone, isFalse, reason: type);
        expect(result.recognized, isFalse, reason: type);
      }
    });
  });
}
