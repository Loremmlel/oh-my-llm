import 'package:oh_my_llm/features/settings/domain/template_prompt_language/template_prompt_program.dart';

// ── 扫描 ────────────────────────────────────────────────────

sealed class TemplateItem {
  const TemplateItem();
}

class TemplateTextItem extends TemplateItem {
  const TemplateTextItem(this.start, this.end);

  final int start;
  final int end;
}

class TemplateTagItem extends TemplateItem {
  const TemplateTagItem({
    required this.start,
    required this.end,
    required this.effectiveStart,
    required this.effectiveEnd,
    required this.content,
    required this.kind,
    this.conditionRaw,
  });

  final int start;
  final int end;
  final int effectiveStart;
  final int effectiveEnd;
  final String content;
  final TemplateTagKind kind;
  final String? conditionRaw;
}

enum TemplateTagKind {
  variable,
  ifOpen,
  elseIf,
  elseTag,
  closeIf,
  unexpectedControl,
}

/// 按源码顺序扫描文本与完整 `{{...}}` 标签。
///
/// 控制标签独占一行时，有效区间扩展为整行（含前导空白与行结束符），
/// 从而把该行从渲染文本中整体裁剪；变量标签永远只移除标签本身。
List<TemplateItem> scanTemplateItems(
  String content,
  List<TemplatePromptDiagnostic> diagnostics,
) {
  final items = <TemplateItem>[];
  var cursor = 0;
  var i = 0;
  while (i < content.length) {
    if (!content.startsWith('{{', i)) {
      i++;
      continue;
    }
    final close = content.indexOf('}}', i + 2);
    if (close == -1) {
      // 未闭合的标签：仅当看起来是控制标签时才报错，其余保持文本行为。
      if (isIncompleteControlTag(content.substring(i + 2))) {
        diagnostics.add(
          templateDiagnostic(
            TemplatePromptErrorCode.unexpectedControlTag,
            templateLocation(content, i),
            '控制标签未闭合，缺少 }}',
          ),
        );
      }
      i += 2;
      continue;
    }
    final inner = content.substring(i + 2, close);
    if (inner.contains('{') || inner.contains('}')) {
      // 内部含花括号的完整标签按普通文本留在原地：第一版没有 {{ 字面量
      // 转义机制，这是与旧解析器一致的有意保留的旧行为。
      i += 2;
      continue;
    }
    final tagEnd = close + 2;
    final classification = _classifyTag(inner.trim());
    var effectiveStart = i;
    var effectiveEnd = tagEnd;
    if (classification.kind != TemplateTagKind.variable) {
      final lineStart = (i > 0 ? content.lastIndexOf('\n', i - 1) : -1) + 1;
      final newline = content.indexOf('\n', tagEnd);
      final lineEnd = newline == -1 ? content.length : newline;
      final leading = content.substring(lineStart, i);
      final trailing = content.substring(tagEnd, lineEnd);
      if (leading.trim().isEmpty && trailing.trim().isEmpty) {
        effectiveStart = lineStart;
        effectiveEnd = newline == -1 ? content.length : newline + 1;
      }
    }
    if (effectiveStart > cursor) {
      items.add(TemplateTextItem(cursor, effectiveStart));
    }
    items.add(
      TemplateTagItem(
        start: i,
        end: tagEnd,
        effectiveStart: effectiveStart,
        effectiveEnd: effectiveEnd,
        content: inner,
        kind: classification.kind,
        conditionRaw: classification.condition,
      ),
    );
    cursor = effectiveEnd;
    i = tagEnd;
  }
  if (cursor < content.length) {
    items.add(TemplateTextItem(cursor, content.length));
  }
  return items;
}

({TemplateTagKind kind, String? condition}) _classifyTag(String trimmed) {
  if (trimmed == 'else') {
    return (kind: TemplateTagKind.elseTag, condition: null);
  }
  if (trimmed.startsWith('else ')) {
    final rest = trimmed.substring(5).trim();
    if (rest.startsWith('if') &&
        (rest.length == 2 || isTemplateWhitespace(rest.codeUnitAt(2)))) {
      return (
        kind: TemplateTagKind.elseIf,
        condition: rest.substring(2).trim(),
      );
    }
    return (kind: TemplateTagKind.unexpectedControl, condition: null);
  }
  if (trimmed.startsWith('#if') &&
      (trimmed.length == 3 || isTemplateWhitespace(trimmed.codeUnitAt(3)))) {
    return (
      kind: TemplateTagKind.ifOpen,
      condition: trimmed.substring(3).trim(),
    );
  }
  if (trimmed.startsWith('/if') &&
      (trimmed.length == 3 || isTemplateWhitespace(trimmed.codeUnitAt(3)))) {
    if (trimmed.length > 3) {
      return (kind: TemplateTagKind.unexpectedControl, condition: null);
    }
    return (kind: TemplateTagKind.closeIf, condition: null);
  }
  if (trimmed.startsWith('#') || trimmed.startsWith('/')) {
    return (kind: TemplateTagKind.unexpectedControl, condition: null);
  }
  return (kind: TemplateTagKind.variable, condition: null);
}

bool isIncompleteControlTag(String tail) {
  if (tail.startsWith('#') || tail.startsWith('/')) {
    return true;
  }
  return tail.startsWith('else') &&
      (tail.length == 4 || isTemplateWhitespace(tail.codeUnitAt(4)));
}

/// 找到与 [nestedIfIndex] 处内层 {{#if}} 配对的 {{/if}}，用于跳过整个内层块。
int findMatchingClose(List<TemplateItem> items, int nestedIfIndex) {
  var depth = 1;
  for (var j = nestedIfIndex + 1; j < items.length; j++) {
    final item = items[j];
    if (item is! TemplateTagItem) {
      continue;
    }
    final trimmed = item.content.trim();
    if (trimmed.startsWith('#if') &&
        (trimmed.length == 3 || isTemplateWhitespace(trimmed.codeUnitAt(3)))) {
      depth++;
    } else if (trimmed.startsWith('/if') &&
        (trimmed.length == 3 || isTemplateWhitespace(trimmed.codeUnitAt(3)))) {
      depth--;
      if (depth == 0) {
        return j;
      }
    }
  }
  return items.length;
}

TemplatePromptDiagnostic templateDiagnostic(
  TemplatePromptErrorCode code,
  TemplatePromptSourceLocation location,
  String message,
) {
  return TemplatePromptDiagnostic(
    code: code,
    location: location,
    message: message,
  );
}

/// 把源码 offset 转换为 1 起的行号与列号。
TemplatePromptSourceLocation templateLocation(String content, int offset) {
  var line = 1;
  var lineStart = 0;
  for (var i = 0; i < offset; i++) {
    if (content.codeUnitAt(i) == 0x0A) {
      line++;
      lineStart = i + 1;
    }
  }
  return TemplatePromptSourceLocation(
    offset: offset,
    line: line,
    column: offset - lineStart + 1,
  );
}

bool isTemplateWhitespace(int codeUnit) =>
    codeUnit == 0x20 ||
    codeUnit == 0x09 ||
    codeUnit == 0x0A ||
    codeUnit == 0x0D;
