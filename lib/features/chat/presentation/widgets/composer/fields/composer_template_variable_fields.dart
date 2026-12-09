import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_text_field.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/fields/number_variable_field.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/fields/select_variable_field.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/template_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/template_prompt_language/template_prompt_evaluator.dart';
import 'package:oh_my_llm/features/settings/domain/template_prompt_language/template_prompt_program.dart';

/// 模板变量字段区：按 [program] 声明顺序渲染活跃变量。
///
/// 只渲染 [activeInputVariableNames] 中的变量（控制变量 + 当前有效分支）；
/// 隐藏分支的控制器由 [ChatScreen] 保留，不在此处删除或重建，切回分支时
/// 草稿值不丢失。值错误按变量名附着到对应字段。
class ComposerTemplateVariableFields extends StatelessWidget {
  const ComposerTemplateVariableFields({
    required this.program,
    required this.activeInputVariableNames,
    required this.templateVariableControllers,
    required this.valueErrorsByVariable,
    super.key,
  });

  final TemplatePromptProgram program;
  final Set<String> activeInputVariableNames;
  final Map<String, TextEditingController> templateVariableControllers;
  final Map<String, TemplatePromptValueError> valueErrorsByVariable;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 6.0;
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final numberColumns =
            ((constraints.maxWidth + gap) / (104 * scale + gap)).floor().clamp(
              1,
              3,
            );
        final textColumns = ((constraints.maxWidth + gap) / (144 * scale + gap))
            .floor()
            .clamp(1, 2);
        final numberWidth = math.min(
          165.0,
          (constraints.maxWidth - gap * (numberColumns - 1)) / numberColumns,
        );
        final itemWidth = math.min(
          280.0,
          (constraints.maxWidth - gap * (textColumns - 1)) / textColumns,
        );

        // 父 Column 按起点对齐，必须占满宽度才能把余量分配到字段之间。
        return SizedBox(
          width: constraints.maxWidth,
          child: Wrap(
            alignment:
                AppBreakpoints.useCompactFormActions(constraints.maxWidth)
                ? WrapAlignment.spaceAround
                : WrapAlignment.start,
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final variable in program.inputVariables)
                if (activeInputVariableNames.contains(variable.name))
                  switch (variable.type) {
                    TemplatePromptVariableType.number => NumberVariableField(
                      width: numberWidth,
                      key: ValueKey('number-variable-${variable.name}'),
                      controller: templateVariableControllers[variable.name]!,
                      labelText: variable.name,
                      errorText: valueErrorsByVariable[variable.name]?.message,
                    ),
                    TemplatePromptVariableType.select => SizedBox(
                      width: itemWidth,
                      child: SelectVariableField(
                        key: ValueKey('select-variable-${variable.name}'),
                        controller: templateVariableControllers[variable.name]!,
                        variable: variable,
                        errorText:
                            valueErrorsByVariable[variable.name]?.message,
                      ),
                    ),
                    TemplatePromptVariableType.text => SizedBox(
                      width: itemWidth,
                      child: AppTextField(
                        key: ValueKey('template-variable-${variable.name}'),
                        controller: templateVariableControllers[variable.name]!,
                        decoration: InputDecoration(
                          labelText: variable.name,
                          hintText: variable.defaultValue.isEmpty
                              ? '未设置默认值'
                              : variable.defaultValue,
                        ),
                      ),
                    ),
                  },
            ],
          ),
        );
      },
    );
  }
}
