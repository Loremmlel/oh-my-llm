import 'package:oh_my_llm/features/settings/domain/models/prompts/template_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/template_prompt_language/template_prompt_expressions.dart';
import 'package:oh_my_llm/features/settings/domain/template_prompt_language/template_prompt_program.dart';
import 'package:oh_my_llm/features/settings/domain/template_prompt_language/template_prompt_scanner.dart';

// ── 条件块构建 ──────────────────────────────────────────────

class _ConditionalBlockBuilder {
  _ConditionalBlockBuilder({required this.openOffset});

  final int openOffset;
  final List<_ConditionalBranchBuilder> branches = [];
  bool sawElse = false;
  List<TemplatePromptNode>? elseNodes;
}

class _ConditionalBranchBuilder {
  _ConditionalBranchBuilder({required this.condition});

  final TemplatePromptCondition condition;
  final List<TemplatePromptNode> nodes = [];
}

({
  List<TemplatePromptNode> nodes,
  List<VariableOccurrence> occurrences,
  List<ParsedCondition> conditions,
})
parseTemplateBlocks(
  String content,
  List<TemplateItem> items,
  List<TemplatePromptDiagnostic> diagnostics,
) {
  final nodes = <TemplatePromptNode>[];
  final occurrences = <VariableOccurrence>[];
  final conditions = <ParsedCondition>[];
  _ConditionalBlockBuilder? openBlock;

  var i = 0;
  while (i < items.length) {
    final item = items[i];
    if (item is TemplateTextItem) {
      final text = content.substring(item.start, item.end);
      if (openBlock == null) {
        nodes.add(TemplatePromptTextNode(text));
      } else if (openBlock.sawElse) {
        openBlock.elseNodes!.add(TemplatePromptTextNode(text));
      } else {
        openBlock.branches.last.nodes.add(TemplatePromptTextNode(text));
      }
      i++;
      continue;
    }

    final tag = item as TemplateTagItem;
    switch (tag.kind) {
      case TemplateTagKind.variable:
        final parsed = parseVariableTag(
          tag.content.trim(),
          tag.start,
          content,
          diagnostics,
        );
        if (parsed == null) {
          i++;
          continue;
        }
        final node = TemplatePromptVariableNode(parsed.name);
        if (parsed.isBody) {
          if (parsed.type != TemplatePromptVariableType.text) {
            diagnostics.add(
              templateDiagnostic(
                TemplatePromptErrorCode.invalidBodyDeclaration,
                templateLocation(content, tag.start),
                '{{正文}} 不允许携带类型标记',
              ),
            );
          }
          if (openBlock != null) {
            diagnostics.add(
              templateDiagnostic(
                TemplatePromptErrorCode.bodyInsideConditional,
                templateLocation(content, tag.start),
                '{{正文}} 只能出现在条件块之外',
              ),
            );
          }
          if (openBlock == null &&
              parsed.type == TemplatePromptVariableType.text) {
            occurrences.add(
              VariableOccurrence(
                name: parsed.name,
                type: null,
                options: null,
                offset: tag.start,
              ),
            );
            nodes.add(node);
          }
        } else {
          occurrences.add(
            VariableOccurrence(
              name: parsed.name,
              type: parsed.hasType ? parsed.type : null,
              options:
                  parsed.hasType &&
                      parsed.type == TemplatePromptVariableType.select
                  ? parsed.options
                  : null,
              offset: tag.start,
            ),
          );
          if (openBlock == null) {
            nodes.add(node);
          } else if (openBlock.sawElse) {
            openBlock.elseNodes!.add(node);
          } else {
            openBlock.branches.last.nodes.add(node);
          }
        }
        i++;
        continue;
      case TemplateTagKind.ifOpen:
        if (openBlock != null) {
          diagnostics.add(
            templateDiagnostic(
              TemplatePromptErrorCode.nestedIf,
              templateLocation(content, tag.start),
              '条件块内不允许嵌套 {{#if}}',
            ),
          );
          // 跳过整个内层条件块，避免其内部标签干扰外层结构。
          i = findMatchingClose(items, i) + 1;
        } else {
          openBlock = _ConditionalBlockBuilder(openOffset: tag.start);
          openBlock.branches.add(
            _ConditionalBranchBuilder(
              condition: parseCondition(
                tag.conditionRaw!,
                tag.start,
                content,
                diagnostics,
                conditions,
              ),
            ),
          );
          i++;
        }
        continue;
      case TemplateTagKind.elseIf:
        if (openBlock == null) {
          diagnostics.add(
            templateDiagnostic(
              TemplatePromptErrorCode.unexpectedControlTag,
              templateLocation(content, tag.start),
              '{{else if}} 缺少对应的 {{#if}}',
            ),
          );
        } else if (openBlock.sawElse) {
          diagnostics.add(
            templateDiagnostic(
              TemplatePromptErrorCode.elseIfAfterElse,
              templateLocation(content, tag.start),
              '{{else}} 之后不能再出现 {{else if}}',
            ),
          );
        } else {
          openBlock.branches.add(
            _ConditionalBranchBuilder(
              condition: parseCondition(
                tag.conditionRaw!,
                tag.start,
                content,
                diagnostics,
                conditions,
              ),
            ),
          );
        }
        i++;
        continue;
      case TemplateTagKind.elseTag:
        if (openBlock == null) {
          diagnostics.add(
            templateDiagnostic(
              TemplatePromptErrorCode.unexpectedControlTag,
              templateLocation(content, tag.start),
              '{{else}} 缺少对应的 {{#if}}',
            ),
          );
        } else if (openBlock.sawElse) {
          diagnostics.add(
            templateDiagnostic(
              TemplatePromptErrorCode.duplicateElse,
              templateLocation(content, tag.start),
              '条件块只能有一个 {{else}}',
            ),
          );
        } else {
          openBlock.sawElse = true;
          openBlock.elseNodes = <TemplatePromptNode>[];
        }
        i++;
        continue;
      case TemplateTagKind.closeIf:
        if (openBlock == null) {
          diagnostics.add(
            templateDiagnostic(
              TemplatePromptErrorCode.unexpectedControlTag,
              templateLocation(content, tag.start),
              '{{/if}} 缺少对应的 {{#if}}',
            ),
          );
        } else {
          nodes.add(
            TemplatePromptIfNode(
              branches: [
                for (final branch in openBlock.branches)
                  TemplatePromptConditionalBranch(
                    condition: branch.condition,
                    nodes: branch.nodes,
                  ),
              ],
              elseNodes: openBlock.sawElse ? openBlock.elseNodes : null,
            ),
          );
          openBlock = null;
        }
        i++;
        continue;
      case TemplateTagKind.unexpectedControl:
        diagnostics.add(
          templateDiagnostic(
            TemplatePromptErrorCode.unexpectedControlTag,
            templateLocation(content, tag.start),
            '无法识别的控制标签 {{${tag.content.trim()}}}',
          ),
        );
        i++;
        continue;
    }
  }

  if (openBlock != null) {
    diagnostics.add(
      templateDiagnostic(
        TemplatePromptErrorCode.unclosedIf,
        templateLocation(content, openBlock.openOffset),
        '缺少与 {{#if}} 对应的 {{/if}}',
      ),
    );
  }

  return (nodes: nodes, occurrences: occurrences, conditions: conditions);
}
