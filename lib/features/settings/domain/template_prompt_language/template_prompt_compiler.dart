import 'package:oh_my_llm/features/settings/domain/models/prompts/template_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/template_prompt_language/template_prompt_conditions.dart';
import 'package:oh_my_llm/features/settings/domain/template_prompt_language/template_prompt_expressions.dart';
import 'package:oh_my_llm/features/settings/domain/template_prompt_language/template_prompt_program.dart';
import 'package:oh_my_llm/features/settings/domain/template_prompt_language/template_prompt_scanner.dart';

/// 编译模板正文，生成不可变程序与诊断。
///
/// 扫描与校验分两趟进行：先按源码顺序扫描标签并构建兄弟级条件块，
/// 再统一解析变量声明并校验条件，因此条件可以引用其后才声明的变量。
TemplatePromptCompilation compileTemplatePromptContent(String content) {
  final diagnostics = <TemplatePromptDiagnostic>[];
  final items = scanTemplateItems(content, diagnostics);

  final (:nodes, :occurrences, :conditions) = parseTemplateBlocks(
    content,
    items,
    diagnostics,
  );
  final declarations = resolveDeclarations(occurrences, content, diagnostics);
  final declarationsByName = <String, TemplatePromptVariable>{
    for (final declaration in declarations) declaration.name: declaration,
  };
  for (final condition in conditions) {
    validateCondition(condition, declarationsByName, content, diagnostics);
  }

  if (diagnostics.isNotEmpty) {
    return TemplatePromptCompilation(program: null, diagnostics: diagnostics);
  }

  return TemplatePromptCompilation(
    program: TemplatePromptProgram(
      nodes: nodes,
      declarations: declarations,
      conditionVariableNames: {
        for (final condition in conditions)
          if (condition.variable != null) condition.variable!,
      },
      containsBodyVariable: declarations.any((variable) => variable.isBody),
    ),
  );
}

/// 编译模板定义：内容编译失败时透传内容诊断，否则校验已保存变量与
/// 正文声明的形状一致性，并让程序声明携带校验后的持久化默认值。
TemplatePromptCompilation compileTemplatePromptDefinition(
  TemplatePrompt templatePrompt,
) {
  final contentResult = compileTemplatePromptContent(templatePrompt.content);
  final program = contentResult.program;
  if (program == null) {
    return contentResult;
  }

  final persisted = templatePrompt.variables;
  final compiled = program.declarations;
  if (persisted.length != compiled.length) {
    return _inconsistentStoredVariables('已保存的变量数量与模板正文声明不一致');
  }
  for (var i = 0; i < compiled.length; i++) {
    final declaration = compiled[i];
    final saved = persisted[i];
    if (saved.name != declaration.name) {
      return _inconsistentStoredVariables(
        '已保存的变量「${saved.name}」与模板正文声明的「${declaration.name}」不一致',
      );
    }
    if (saved.type != declaration.type) {
      return _inconsistentStoredVariables('已保存的变量「${saved.name}」类型与模板正文声明不一致');
    }
    if (saved.type == TemplatePromptVariableType.select &&
        !stringListEquals(saved.options, declaration.options)) {
      return _inconsistentStoredVariables('已保存的变量「${saved.name}」选项与模板正文声明不一致');
    }
    switch (declaration.type) {
      case TemplatePromptVariableType.number:
        if (int.tryParse(saved.defaultValue) == null) {
          return _inconsistentStoredVariables('数字变量「${saved.name}」的默认值不是合法整数');
        }
      case TemplatePromptVariableType.select:
        if (!declaration.options.contains(saved.defaultValue)) {
          return _inconsistentStoredVariables('单选变量「${saved.name}」的默认值不在选项列表中');
        }
      case TemplatePromptVariableType.text:
        break;
    }
  }

  return TemplatePromptCompilation(
    program: TemplatePromptProgram(
      nodes: program.nodes,
      declarations: [
        for (var i = 0; i < compiled.length; i++)
          TemplatePromptVariable(
            name: compiled[i].name,
            defaultValue: compiled[i].isBody ? '' : persisted[i].defaultValue,
            type: compiled[i].type,
            options: compiled[i].options,
          ),
      ],
      conditionVariableNames: program.conditionVariableNames,
      containsBodyVariable: program.containsBodyVariable,
    ),
  );
}

/// 依据程序声明协调变量列表：保留有效默认值，新建数字默认 1，
/// 新建单选默认首个选项，单选配置默认值失效时回落到首个选项。
List<TemplatePromptVariable> reconcileCompiledTemplatePromptVariables({
  required TemplatePromptProgram program,
  required List<TemplatePromptVariable> existingVariables,
}) {
  final existingByName = <String, TemplatePromptVariable>{
    for (final variable in existingVariables) variable.name: variable,
  };
  return [
    for (final declaration in program.declarations)
      () {
        if (declaration.isBody) {
          return const TemplatePromptVariable(
            name: templatePromptBodyVariableName,
          );
        }
        final existing = existingByName[declaration.name];
        final defaultValue = switch (declaration.type) {
          TemplatePromptVariableType.number => existing?.defaultValue ?? '1',
          TemplatePromptVariableType.select =>
            existing != null &&
                    declaration.options.contains(existing.defaultValue)
                ? existing.defaultValue
                : declaration.options.first,
          TemplatePromptVariableType.text => existing?.defaultValue ?? '',
        };
        return TemplatePromptVariable(
          name: declaration.name,
          defaultValue: defaultValue,
          type: declaration.type,
          options: declaration.options,
        );
      }(),
  ];
}

TemplatePromptCompilation _inconsistentStoredVariables(String message) {
  return TemplatePromptCompilation(
    program: null,
    diagnostics: [
      TemplatePromptDiagnostic(
        code: TemplatePromptErrorCode.inconsistentStoredVariables,
        location: const TemplatePromptSourceLocation(
          offset: 0,
          line: 1,
          column: 1,
        ),
        message: message,
      ),
    ],
  );
}
