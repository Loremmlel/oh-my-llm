import 'package:oh_my_llm/features/settings/domain/models/prompts/template_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/template_prompt_language/template_prompt_program.dart';
import 'package:oh_my_llm/features/settings/domain/template_prompt_language/template_prompt_scanner.dart';

final _integerPattern = RegExp(r'^-?[0-9]+$');
// ── 变量声明 ────────────────────────────────────────────────

class ParsedVariable {
  const ParsedVariable({
    required this.name,
    required this.type,
    required this.hasType,
    required this.options,
  });

  final String name;
  final TemplatePromptVariableType type;

  /// 是否携带可识别的类型标记（number / select）。
  ///
  /// 未知类型标记回退为文本但不算类型声明，因此后续出现真正的类型声明时
  /// 仍可统一解析，不会被这次回退提前锁定。
  final bool hasType;
  final List<String> options;

  bool get isBody => name == templatePromptBodyVariableName;
}

class VariableOccurrence {
  const VariableOccurrence({
    required this.name,
    this.type,
    this.options,
    required this.offset,
  });

  final String name;
  final TemplatePromptVariableType? type;
  final List<String>? options;
  final int offset;
}

ParsedVariable? parseVariableTag(
  String trimmed,
  int offset,
  String content,
  List<TemplatePromptDiagnostic> diagnostics,
) {
  final colon = trimmed.indexOf(':');
  if (colon == -1) {
    if (trimmed.isEmpty) {
      diagnostics.add(
        templateDiagnostic(
          TemplatePromptErrorCode.invalidPlaceholder,
          templateLocation(content, offset),
          '占位符内容为空',
        ),
      );
      return null;
    }
    if (trimmed.contains('|')) {
      diagnostics.add(
        templateDiagnostic(
          TemplatePromptErrorCode.invalidPlaceholder,
          templateLocation(content, offset),
          '非 select 变量的占位符不能包含 |',
        ),
      );
      return null;
    }
    return ParsedVariable(
      name: trimmed,
      type: TemplatePromptVariableType.text,
      hasType: false,
      options: const [],
    );
  }
  final name = trimmed.substring(0, colon).trim();
  if (name.isEmpty) {
    diagnostics.add(
      templateDiagnostic(
        TemplatePromptErrorCode.invalidPlaceholder,
        templateLocation(content, offset),
        '变量名不能为空',
      ),
    );
    return null;
  }
  final segments = trimmed.substring(colon + 1).split('|');
  final typeToken = segments.first.trim();
  final options = segments
      .skip(1)
      .map((segment) => segment.trim())
      .toList(growable: false);
  switch (typeToken) {
    case 'number':
      if (options.isNotEmpty) {
        diagnostics.add(
          templateDiagnostic(
            TemplatePromptErrorCode.invalidPlaceholder,
            templateLocation(content, offset),
            '数字变量不允许携带选项',
          ),
        );
        return null;
      }
      return ParsedVariable(
        name: name,
        type: TemplatePromptVariableType.number,
        hasType: true,
        options: const [],
      );
    case 'select':
      if (options.length < 2) {
        diagnostics.add(
          templateDiagnostic(
            TemplatePromptErrorCode.invalidSelectOptions,
            templateLocation(content, offset),
            '单选变量至少需要两个选项',
          ),
        );
        return null;
      }
      if (options.any((option) => option.isEmpty)) {
        diagnostics.add(
          templateDiagnostic(
            TemplatePromptErrorCode.invalidSelectOptions,
            templateLocation(content, offset),
            '单选选项不能为空',
          ),
        );
        return null;
      }
      if (options.toSet().length != options.length) {
        diagnostics.add(
          templateDiagnostic(
            TemplatePromptErrorCode.invalidSelectOptions,
            templateLocation(content, offset),
            '单选选项不能重复',
          ),
        );
        return null;
      }
      return ParsedVariable(
        name: name,
        type: TemplatePromptVariableType.select,
        hasType: true,
        options: List.unmodifiable(options),
      );
    default:
      // 未知类型回退为文本，与旧解析器一致，选项一并忽略。
      return ParsedVariable(
        name: name,
        type: TemplatePromptVariableType.text,
        hasType: false,
        options: const [],
      );
  }
}

List<TemplatePromptVariable> resolveDeclarations(
  List<VariableOccurrence> occurrences,
  String content,
  List<TemplatePromptDiagnostic> diagnostics,
) {
  final namesInOrder = <String>[];
  final typedByName = <String, VariableOccurrence>{};
  for (final occurrence in occurrences) {
    if (!namesInOrder.contains(occurrence.name)) {
      namesInOrder.add(occurrence.name);
    }
    final type = occurrence.type;
    if (type == null) {
      continue;
    }
    final existing = typedByName[occurrence.name];
    if (existing == null) {
      typedByName[occurrence.name] = occurrence;
      continue;
    }
    final conflict =
        existing.type != type ||
        (type == TemplatePromptVariableType.select &&
            !stringListEquals(existing.options!, occurrence.options!));
    if (conflict) {
      diagnostics.add(
        templateDiagnostic(
          TemplatePromptErrorCode.conflictingVariableDeclaration,
          templateLocation(content, occurrence.offset),
          '变量「${occurrence.name}」的多次类型声明不一致',
        ),
      );
    }
  }
  return [
    for (final name in namesInOrder)
      () {
        final typed = typedByName[name];
        if (typed == null) {
          return TemplatePromptVariable(name: name);
        }
        return TemplatePromptVariable(
          name: name,
          defaultValue: switch (typed.type!) {
            TemplatePromptVariableType.number => '1',
            TemplatePromptVariableType.select => typed.options!.first,
            TemplatePromptVariableType.text => '',
          },
          type: typed.type!,
          options: typed.options ?? const [],
        );
      }(),
  ];
}

// ── 条件解析与校验 ──────────────────────────────────────────

class ParsedCondition {
  const ParsedCondition({
    required this.variable,
    required this.operator,
    required this.literal,
    required this.offset,
  });

  final String? variable;
  final String? operator;
  final Object? literal;
  final int offset;
}

/// 解析条件并返回分支使用的条件对象；语法错误时返回占位条件并记录诊断，
/// 占位条件只会出现在被判定为无效、随后丢弃的程序中。
TemplatePromptCondition parseCondition(
  String raw,
  int offset,
  String content,
  List<TemplatePromptDiagnostic> diagnostics,
  List<ParsedCondition> conditions,
) {
  final trimmed = raw.trim();
  var end = 0;
  while (end < trimmed.length &&
      !isTemplateWhitespace(trimmed.codeUnitAt(end))) {
    end++;
  }
  final name = trimmed.substring(0, end);
  final rest = trimmed.substring(end).trimLeft();
  String? operator;
  for (final candidate in const ['>=', '<=', '==', '!=', '>', '<']) {
    if (rest.startsWith(candidate)) {
      operator = candidate;
      break;
    }
  }
  if (name.isEmpty || operator == null) {
    diagnostics.add(
      templateDiagnostic(
        TemplatePromptErrorCode.invalidConditionSyntax,
        templateLocation(content, offset),
        '条件表达式格式错误，应为「变量 运算符 字面量」',
      ),
    );
    conditions.add(
      ParsedCondition(
        variable: null,
        operator: null,
        literal: null,
        offset: offset,
      ),
    );
    return _placeholderCondition();
  }
  final literal = _parseConditionLiteral(
    rest.substring(operator.length).trim(),
    offset,
    content,
    diagnostics,
  );
  if (literal == null) {
    conditions.add(
      ParsedCondition(
        variable: null,
        operator: null,
        literal: null,
        offset: offset,
      ),
    );
    return _placeholderCondition();
  }
  conditions.add(
    ParsedCondition(
      variable: name,
      operator: operator,
      literal: literal,
      offset: offset,
    ),
  );
  return TemplatePromptCondition(
    variableName: name,
    operator: _operatorFromString(operator)!,
    literal: literal is int
        ? TemplatePromptIntegerLiteral(literal)
        : TemplatePromptStringLiteral(literal as String),
  );
}

TemplatePromptCondition _placeholderCondition() =>
    const TemplatePromptCondition(
      variableName: '',
      operator: TemplatePromptComparisonOperator.equal,
      literal: TemplatePromptStringLiteral(''),
    );

Object? _parseConditionLiteral(
  String raw,
  int offset,
  String content,
  List<TemplatePromptDiagnostic> diagnostics,
) {
  if (raw.startsWith('"')) {
    final buffer = StringBuffer();
    var i = 1;
    while (i < raw.length) {
      final char = raw[i];
      if (char == '\\') {
        if (i + 1 >= raw.length) {
          diagnostics.add(
            templateDiagnostic(
              TemplatePromptErrorCode.invalidConditionLiteral,
              templateLocation(content, offset),
              '字符串字面量以未转义的反斜杠结尾',
            ),
          );
          return null;
        }
        final next = raw[i + 1];
        if (next == '"') {
          buffer.write('"');
          i += 2;
        } else if (next == '\\') {
          buffer.write('\\');
          i += 2;
        } else {
          diagnostics.add(
            templateDiagnostic(
              TemplatePromptErrorCode.invalidConditionLiteral,
              templateLocation(content, offset),
              '字符串字面量不支持转义 \\$next',
            ),
          );
          return null;
        }
      } else if (char == '"') {
        if (i != raw.length - 1) {
          diagnostics.add(
            templateDiagnostic(
              TemplatePromptErrorCode.invalidConditionSyntax,
              templateLocation(content, offset),
              '字符串字面量后存在多余内容',
            ),
          );
          return null;
        }
        return buffer.toString();
      } else {
        buffer.write(char);
        i++;
      }
    }
    diagnostics.add(
      templateDiagnostic(
        TemplatePromptErrorCode.invalidConditionLiteral,
        templateLocation(content, offset),
        '字符串字面量缺少结束引号',
      ),
    );
    return null;
  }
  if (_integerPattern.hasMatch(raw)) {
    return int.parse(raw);
  }
  diagnostics.add(
    templateDiagnostic(
      TemplatePromptErrorCode.invalidConditionLiteral,
      templateLocation(content, offset),
      '比较值必须是双引号字符串或整数',
    ),
  );
  return null;
}

void validateCondition(
  ParsedCondition condition,
  Map<String, TemplatePromptVariable> declarationsByName,
  String content,
  List<TemplatePromptDiagnostic> diagnostics,
) {
  final variable = condition.variable;
  final operator = condition.operator;
  final literal = condition.literal;
  if (variable == null || operator == null || literal == null) {
    return;
  }
  // 正文值在求值时不会进入 effectiveValues（inputVariables 排除正文），
  // 放行会让「{{#if 正文 == ""}}」恒真、其他比较恒假，静默生成错误提示词，
  // 因此编译期直接拒绝，复用条件语法错误码。
  if (variable == templatePromptBodyVariableName) {
    diagnostics.add(
      templateDiagnostic(
        TemplatePromptErrorCode.invalidConditionSyntax,
        templateLocation(content, condition.offset),
        '{{正文}} 不能作为条件变量，请使用其他变量',
      ),
    );
    return;
  }
  final declaration = declarationsByName[variable];
  if (declaration == null) {
    diagnostics.add(
      templateDiagnostic(
        TemplatePromptErrorCode.undefinedConditionVariable,
        templateLocation(content, condition.offset),
        '条件引用了未声明的变量「$variable」',
      ),
    );
    return;
  }
  final allowedOperators = switch (declaration.type) {
    TemplatePromptVariableType.text => const ['==', '!='],
    TemplatePromptVariableType.select => const ['==', '!='],
    TemplatePromptVariableType.number => const [
      '==',
      '!=',
      '>',
      '>=',
      '<',
      '<=',
    ],
  };
  if (!allowedOperators.contains(operator)) {
    diagnostics.add(
      templateDiagnostic(
        TemplatePromptErrorCode.invalidConditionOperator,
        templateLocation(content, condition.offset),
        '变量「$variable」不支持运算符 $operator',
      ),
    );
    return;
  }
  switch (declaration.type) {
    case TemplatePromptVariableType.text:
      if (literal is! String) {
        diagnostics.add(
          templateDiagnostic(
            TemplatePromptErrorCode.invalidConditionLiteral,
            templateLocation(content, condition.offset),
            '文本变量只能与双引号字符串比较',
          ),
        );
      }
    case TemplatePromptVariableType.select:
      if (literal is! String || !declaration.options.contains(literal)) {
        diagnostics.add(
          templateDiagnostic(
            TemplatePromptErrorCode.invalidConditionLiteral,
            templateLocation(content, condition.offset),
            '比较值必须是声明选项之一',
          ),
        );
      }
    case TemplatePromptVariableType.number:
      if (literal is! int) {
        diagnostics.add(
          templateDiagnostic(
            TemplatePromptErrorCode.invalidConditionLiteral,
            templateLocation(content, condition.offset),
            '数字变量只能与整数比较',
          ),
        );
      }
  }
}

TemplatePromptComparisonOperator? _operatorFromString(String operator) =>
    switch (operator) {
      '==' => TemplatePromptComparisonOperator.equal,
      '!=' => TemplatePromptComparisonOperator.notEqual,
      '>' => TemplatePromptComparisonOperator.greater,
      '>=' => TemplatePromptComparisonOperator.greaterOrEqual,
      '<' => TemplatePromptComparisonOperator.less,
      '<=' => TemplatePromptComparisonOperator.lessOrEqual,
      _ => null,
    };

bool stringListEquals(List<String> first, List<String> second) {
  if (first.length != second.length) {
    return false;
  }
  for (var i = 0; i < first.length; i++) {
    if (first[i] != second[i]) {
      return false;
    }
  }
  return true;
}
