import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/widgets/long_text_editing_controller.dart';
import 'package:oh_my_llm/features/chat/application/composer/composer_draft_controller.dart';
import 'package:oh_my_llm/features/chat/application/composer/template_prompt_compilation_provider.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_controller.dart';
import 'package:oh_my_llm/features/chat/application/workspace/chat_workspace_view_state.dart';
import 'package:oh_my_llm/features/settings/application/prompts/template_prompts_controller.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/template_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/template_prompt_language/template_prompt_evaluator.dart';

class ChatTemplateControllers {
  ChatTemplateControllers(
    this.ref, {
    required this.onChanged,
    required this.isEditing,
  });
  final WidgetRef ref;
  final bool Function() isEditing;
  final void Function(String, String, LongTextEditingController) onChanged;
  bool _updating = false;
  void dispose() {
    for (final controller in controllers.values) {
      controller.dispose();
    }
  }

  final Map<String, LongTextEditingController> controllers = {};

  /// 模板变量字段当前绑定的模板 ID（变量名 -> templateId），用于判断是否需要重绑。
  final Map<String, String> _templateVariableTemplateIds = {};

  /// 模板变量字段当前的 listener（变量名 -> listener），重绑前先解绑旧的。
  final Map<String, VoidCallback> _templateVariableListeners = {};

  void sync(TemplatePrompt? template, {required ComposerDraft draft}) {
    // 经唯一编译缓存边界编译，字段与发送共用同一份程序；编译无效时程序为 null。
    final program = template == null
        ? null
        : ref.read(templatePromptCompilationProvider(template)).program;
    // 控制器按「整个新模板定义」存活：只在整个定义中消失的变量才 dispose。
    // 隐藏分支的变量不删除不重建，否则切回原分支时草稿值会丢失。
    final allNames =
        program?.inputVariables.map((v) => v.name).toSet() ?? const <String>{};
    final removedNames = controllers.keys
        .where((name) => !allNames.contains(name))
        .toList(growable: false);
    for (final name in removedNames) {
      controllers.remove(name)?.dispose();
      _templateVariableListeners.remove(name);
      _templateVariableTemplateIds.remove(name);
    }

    if (program == null) {
      return;
    }

    final conversationId = ref.read(activeConversationIdProvider);
    final templateId = template!.id;
    final staleSelectNames = <String>[];
    for (final variable in program.inputVariables) {
      // 已存在也必须按当前会话 draft 重赋值，不能因 key 存在直接 continue，
      // 否则同名模板变量会跨会话泄漏。
      final savedValue = conversationId.isEmpty
          ? null
          : draft.templateVariableValuesByTemplateId[templateId]?[variable
                .name];
      // 归一化：空输入回落配置默认值；select 值不在选项列表回落默认值。
      // 非法数字文本不静默替换，用户要看到并修复。
      final resolved = normalizeTemplatePromptVariableDraftValue(
        variable,
        savedValue,
      );
      if (variable.isSelect && savedValue != null && resolved != savedValue) {
        staleSelectNames.add(variable.name);
      }
      final existing = controllers[variable.name];
      if (existing == null) {
        final controller = LongTextEditingController(text: resolved);
        _bindTemplateVariableListener(templateId, variable.name, controller);
        controllers[variable.name] = controller;
      } else {
        if (existing.textForSave() != resolved) {
          _updating = true;
          existing.loadText(resolved);
          _updating = false;
        }
        // 同名变量可能来自不同模板：模板切换后必须重绑 listener 捕获当前
        // templateId，否则输入仍写进旧模板名下、发送时被静默替换为默认值。
        _bindTemplateVariableListener(templateId, variable.name, existing);
      }
    }

    // 等本帧的模板切换完成，再核对同一会话中仍然失效的值。
    if (staleSelectNames.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!ref.context.mounted ||
            ref.read(activeConversationIdProvider) != conversationId) {
          return;
        }
        _writeBackStaleSelectValues(templateId, staleSelectNames);
      });
    }
  }

  /// stale select 归一化写回：post-frame 重读当前会话/模板草稿，校验原始值
  /// 与编辑事务仍匹配后才调用 [ComposerDraftController.replaceTemplateVariables]。
  ///
  /// 编辑事务只修改页面草稿。
  void _writeBackStaleSelectValues(
    String templateId,
    List<String> variableNames,
  ) {
    if (isEditing()) {
      return;
    }
    final conversationId = ref.read(activeConversationIdProvider);
    if (conversationId.isEmpty) {
      return;
    }
    final template = resolveSelectedTemplatePrompt(
      ref.read(templatePromptsProvider),
      templateId,
    );
    final program = template == null
        ? null
        : ref.read(templatePromptCompilationProvider(template)).program;
    if (program == null) {
      return;
    }
    final currentDraft = ref
        .read(composerDraftProvider.notifier)
        .draftFor(conversationId);
    if (currentDraft.selectedTemplatePromptId != templateId) return;
    final values = <String, String>{};
    for (final variable in program.inputVariables) {
      if (!variableNames.contains(variable.name)) {
        continue;
      }
      final saved = currentDraft
          .templateVariableValuesByTemplateId[templateId]?[variable.name];
      final resolved = normalizeTemplatePromptVariableDraftValue(
        variable,
        saved,
      );
      // 原值仍存在且仍失效才写回，避免覆盖用户此间的新输入。
      if (saved != null && resolved != saved) {
        values[variable.name] = resolved;
      }
    }
    if (values.isEmpty) {
      return;
    }
    ref
        .read(composerDraftProvider.notifier)
        .replaceTemplateVariables(conversationId, templateId, values);
  }

  /// 绑定/重绑模板变量字段的 listener：同一变量名切到新模板时先解绑旧
  /// listener 再绑定当前 templateId，避免输入写进错误模板名下。
  void _bindTemplateVariableListener(
    String templateId,
    String variableName,
    LongTextEditingController controller,
  ) {
    if (_templateVariableTemplateIds[variableName] == templateId) return;
    final previous = _templateVariableListeners[variableName];
    if (previous != null) {
      controller.removeListener(previous);
    }
    void listener() {
      if (!_updating) onChanged(templateId, variableName, controller);
    }

    controller.addListener(listener);
    _templateVariableListeners[variableName] = listener;
    _templateVariableTemplateIds[variableName] = templateId;
  }
}
