import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/features/chat/application/composer/composer_collapsed_controller.dart';
import 'package:oh_my_llm/features/chat/application/composer/composer_draft_controller.dart';
import 'package:oh_my_llm/features/chat/application/composer/template_prompt_compilation_provider.dart';
import 'package:oh_my_llm/features/chat/application/workspace/chat_workspace_view_state.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_message.dart';
import 'package:oh_my_llm/features/settings/application/prompts/template_prompts_controller.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/template_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/template_prompt_language/template_prompt_evaluator.dart';

class ChatMessageEditTransaction {
  ChatMessageEditTransaction(this.ref);
  final WidgetRef ref;
  String? messageId;

  /// 会话级草稿在进入编辑前的快照，取消编辑时投影回 controllers 恢复。
  /// 编辑事务为页面瞬态：取消/切换/销毁即丢弃，从不写回会话级草稿。
  ComposerDraft? originalDraft;

  /// 进入编辑前的折叠状态，取消编辑时恢复（绝不放进会话级 ComposerDraft）。
  bool originalCollapsed = false;

  /// 页面本地编辑草稿：编辑期间 body/模板/变量的唯一来源，独立于会话级 draft。
  ComposerDraft? draft;

  /// 编辑中更新页面本地草稿的模板变量值（controller listener 的编辑分支）。
  void setVariable(String templateId, String variableName, String value) {
    final current = draft ?? ComposerDraft.empty;
    final currentById = Map<String, Map<String, String>>.from(
      current.templateVariableValuesByTemplateId,
    );
    final templateVars = Map<String, String>.from(
      currentById[templateId] ?? const <String, String>{},
    );
    templateVars[variableName] = value;
    currentById[templateId] = Map<String, String>.unmodifiable(templateVars);
    draft = current.copyWith(templateVariableValuesByTemplateId: currentById);
  }

  void enter(ChatMessage message, ComposerDraft currentDraft) {
    originalDraft = currentDraft;
    originalCollapsed = ref.read(composerCollapsedProvider);
    messageId = message.id;
    draft = _buildEditingDraft(message, currentDraft);
  }

  void clear() {
    messageId = null;
    draft = null;
    originalDraft = null;
    originalCollapsed = false;
  }

  /// 从目标 user message 的 segments/模板构造页面本地编辑草稿。
  ComposerDraft _buildEditingDraft(
    ChatMessage message,
    ComposerDraft currentDraft,
  ) {
    final segments = message.userMessageSegments;
    final bodyText = segments.isNotEmpty
        ? segments
              .where((s) => s.kind == UserMessageSegmentKind.body)
              .map((s) => s.text)
              .join()
        : message.content;
    final templateVariables = <String, Map<String, String>>{};
    final templateId = message.templatePromptId;
    if (templateId != null && message.templateVariableValues.isNotEmpty) {
      // 编辑恢复时按当前模板定义归一化：select 值已不在选项列表则回落配置
      // 默认值，使编辑草稿与提交都使用当前默认，而不是保留已失效的历史值。
      final template = resolveSelectedTemplatePrompt(
        ref.read(templatePromptsProvider),
        templateId,
      );
      final program = template == null
          ? null
          : ref.read(templatePromptCompilationProvider(template)).program;
      final variablesByName = <String, TemplatePromptVariable>{
        if (program != null)
          for (final variable in program.inputVariables)
            variable.name: variable,
      };
      templateVariables[templateId] = Map.unmodifiable({
        for (final entry in message.templateVariableValues.entries)
          entry.key: (() {
            final variable = variablesByName[entry.key];
            if (variable == null) {
              return entry.value;
            }
            return normalizeTemplatePromptVariableDraftValue(
              variable,
              entry.value,
            );
          })(),
      });
    }
    return ComposerDraft(
      body: bodyText,
      images: message.images,
      selectedTemplatePromptId: templateId,
      templateVariableValuesByTemplateId: templateVariables,
    );
  }
}
