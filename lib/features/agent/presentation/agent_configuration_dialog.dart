import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_breakpoints.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/theme/app_ui_colors.dart';
import 'package:oh_my_llm/core/widgets/app_dropdown_field.dart';
import 'package:oh_my_llm/core/widgets/app_field_group.dart';
import 'package:oh_my_llm/core/widgets/app_help_button.dart';
import 'package:oh_my_llm/core/widgets/app_text_field.dart';
import 'package:oh_my_llm/core/widgets/dialogs/app_confirm_dialog.dart';
import 'package:oh_my_llm/core/widgets/dialogs/app_dialog_actions.dart';
import 'package:oh_my_llm/core/widgets/long_text_editing_controller.dart';
import 'package:oh_my_llm/features/agent/application/agent_context.dart';
import 'package:oh_my_llm/features/agent/application/agent_harness.dart';
import 'package:oh_my_llm/features/agent/application/agent_workspace_controller.dart';
import 'package:oh_my_llm/features/agent/domain/agent_models.dart';
import 'package:oh_my_llm/features/agent/presentation/agent_transcript.dart';

Future<void> showAgentConfiguration(BuildContext context) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => const _ConfigurationDialog(),
);

class _ConfigurationDialog extends ConsumerStatefulWidget {
  const _ConfigurationDialog();
  @override
  ConsumerState<_ConfigurationDialog> createState() =>
      _ConfigurationDialogState();
}

class _ConfigurationDialogState extends ConsumerState<_ConfigurationDialog> {
  final _name = TextEditingController();
  final _preset = LongTextEditingController();
  final _instructions = {
    for (final role in AgentRole.values) role: LongTextEditingController(),
  };
  final _roleModels = <AgentRole, String?>{};
  final _presetRoles = <AgentRole>{};
  late AgentConfiguration _saved;
  AgentRole _role = AgentRole.coordinator;
  String? _modelId;
  bool _allowClose = false;

  @override
  void initState() {
    super.initState();
    _load(
      resolveAgentConfiguration(
        ref.read(agentWorkspaceProvider).workspace!.configuration,
      ),
    );
  }

  void _load(AgentConfiguration configuration) {
    _saved = configuration;
    _name.text = configuration.name;
    _preset.loadText(configuration.preset);
    _modelId = configuration.modelId;
    _presetRoles
      ..clear()
      ..addAll(configuration.presetRoles);
    for (final role in AgentRole.values) {
      _instructions[role]!.loadText(configuration.settings(role).instructions);
      _roleModels[role] = configuration.settings(role).modelId;
    }
  }

  AgentConfiguration get _value => AgentConfiguration(
    name: _name.text.trim(),
    modelId: _modelId,
    preset: _preset.textForSave(),
    presetRoles: _presetRoles,
    roles: {
      for (final role in AgentRole.values)
        role: AgentRoleSettings(
          modelId: role == AgentRole.coordinator ? null : _roleModels[role],
          instructions: _instructions[role]!.textForSave(),
        ),
    },
  );
  bool get _dirty => _value != _saved;

  void _togglePresetRole(AgentRole role) => setState(() {
    if (!_presetRoles.remove(role)) _presetRoles.add(role);
  });

  Future<bool> _discard() async =>
      !_dirty ||
      await showDialog<bool>(
            context: context,
            builder: (_) => const AppConfirmDialog(
              title: '放弃未保存的配置？',
              message: '已保存的方案和当前作品不受影响。',
              confirmLabel: '放弃修改',
            ),
          ) ==
          true;

  Future<void> _close() async {
    if (!await _discard() || !mounted) return;
    setState(() => _allowClose = true);
    Navigator.pop(context);
  }

  AgentConfiguration? _save() {
    final saved = ref
        .read(agentWorkspaceProvider.notifier)
        .saveConfiguration(_value);
    if (saved != null) setState(() => _load(saved));
    return saved;
  }

  void _apply() {
    if (ref.read(agentWorkspaceProvider).busy) return;
    final saved = _save();
    if (saved == null) return;
    ref.read(agentWorkspaceProvider.notifier).applyConfiguration(saved);
    if (ref.read(agentWorkspaceProvider).error.isEmpty) {
      setState(() => _allowClose = true);
      Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _preset.dispose();
    for (final controller in _instructions.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(agentWorkspaceProvider);
    final controller = ref.read(agentWorkspaceProvider.notifier);
    final models = ref.watch(agentModelsProvider);
    final presets = ref.watch(agentPresetsProvider);
    final configurations = controller.configurations;
    final selectedModel = _role == AgentRole.coordinator
        ? _modelId
        : _roleModels[_role];
    final validModel = models.any((m) => m.id == selectedModel);
    final roleEditor = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppFieldGroup(
          fieldWidth: 440,
          children: [
            AppDropdownField<String>(
              key: ValueKey('model/${_role.name}/$selectedModel'),
              initialValue: validModel
                  ? selectedModel
                  : (_role == AgentRole.coordinator ? null : ''),
              isExpanded: true,
              borderRadius: BorderRadius.circular(AppRadii.sm),
              decoration: InputDecoration(
                labelText: _role == AgentRole.coordinator
                    ? '主模型（需支持工具调用）'
                    : '此职责的模型',
                helperText: selectedModel != null && !validModel
                    ? '已选模型不可用，请重新选择。'
                    : null,
              ),
              items: [
                if (_role != AgentRole.coordinator)
                  const DropdownMenuItem(value: '', child: Text('继承主模型')),
                for (final m in models)
                  DropdownMenuItem(
                    value: m.id,
                    child: Text(m.label, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: state.busy
                  ? null
                  : (id) => setState(() {
                      if (_role == AgentRole.coordinator) {
                        _modelId = id;
                      } else {
                        _roleModels[_role] = id == '' ? null : id;
                      }
                    }),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        if (models.isEmpty) const Text('请先在设置中添加支持工具调用的模型。'),
        AppTextField(
          key: ValueKey(_role),
          controller: _instructions[_role],
          readOnly: state.busy,
          minLines: 5,
          maxLines: 12,
          decoration: const InputDecoration(
            labelText: '角色提示词',
            hintText: '留空使用默认提示词',
            alignLabelWithHint: true,
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: state.busy
                ? null
                : () => setState(
                    () => _instructions[_role]!.text = agentInstructions(_role),
                  ),
            child: const Text('恢复此职责的默认提示词'),
          ),
        ),
      ],
    );
    final dialog = PopScope<void>(
      canPop: _allowClose,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_close());
      },
      child: AlertDialog(
        title: const AppHelpTitle(
          title: '模型与规则',
          message:
              '角色提示词留空时采用此职责的默认提示词。更改方案名称后保存，可另存一套方案。\n\n'
              '追加现有预设仅复制已启用文本；共享预设在本作品前置注入，只有选中的职责使用。工具权限由应用执行，修改提示词不会扩大权限。\n\n'
              '切换模型、端点或协议时，仅转换文本和应用函数工具往返；不兼容的推理、签名、加密内容及厂商内置工具字段将丢弃，不保证模型专属能力延续。\n\n'
              '应用配置从下一次调用起生效，保留历史、正文和剧情状态。',
        ),
        content: SizedBox(
          width: AppContentWidths.form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '当前作品：${state.workspace!.title} · ${state.workspace!.configuration.name}',
                ),
                const SizedBox(height: AppSpacing.sm),
                AppFieldGroup(
                  children: [
                    if (configurations.isNotEmpty)
                      AppDropdownField<String>(
                        key: ValueKey('configuration/${_saved.name}'),
                        decoration: const InputDecoration(labelText: '载入已保存方案'),
                        isExpanded: true,
                        borderRadius: BorderRadius.circular(AppRadii.sm),
                        items: [
                          for (final c in configurations)
                            DropdownMenuItem(
                              value: c.name,
                              child: Text(
                                c.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: state.busy
                            ? null
                            : (name) async {
                                if (name == null ||
                                    !await _discard() ||
                                    !mounted) {
                                  return;
                                }
                                setState(
                                  () => _load(
                                    configurations.firstWhere(
                                      (c) => c.name == name,
                                    ),
                                  ),
                                );
                              },
                      ),
                    AppTextField(
                      controller: _name,
                      readOnly: state.busy,
                      decoration: const InputDecoration(labelText: '方案名称'),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth >=
                        AppBreakpoints.contentMasterDetail) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 160,
                            // 选中背景与墨水跟随内容滚动，不能绘制到弹窗标题后面。
                            child: Material(
                              color: Colors.transparent,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    '配置职责',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelLarge,
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  for (final role in AgentRole.values)
                                    ListTile(
                                      title: Text(agentRoleLabel(role)),
                                      selected: _role == role,
                                      selectedTileColor: Theme.of(context)
                                          .uiColors
                                          .selection,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(
                                          AppRadii.sm,
                                        ),
                                      ),
                                      onTap: () => setState(() => _role = role),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(child: roleEditor),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppDropdownField<AgentRole>(
                          initialValue: _role,
                          isExpanded: true,
                          borderRadius: BorderRadius.circular(AppRadii.sm),
                          decoration: const InputDecoration(labelText: '配置职责'),
                          items: [
                            for (final r in AgentRole.values)
                              DropdownMenuItem(
                                value: r,
                                child: Text(agentRoleLabel(r)),
                              ),
                          ],
                          onChanged: (r) {
                            if (r != null) setState(() => _role = r);
                          },
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        roleEditor,
                      ],
                    );
                  },
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
                  child: Divider(height: 1),
                ),
                if (presets.isNotEmpty) ...[
                  AppFieldGroup(
                    children: [
                      AppDropdownField<int>(
                        decoration: const InputDecoration(
                          labelText: '追加现有预设文本',
                        ),
                        isExpanded: true,
                        items: [
                          for (var i = 0; i < presets.length; i++)
                            DropdownMenuItem(
                              value: i,
                              child: Text(
                                presets[i].name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: state.busy
                            ? null
                            : (index) {
                                if (index != null) {
                                  setState(
                                    () => _preset.text = [
                                      _preset.text,
                                      presets[index].content,
                                    ].where((s) => s.isNotEmpty).join('\n\n'),
                                  );
                                }
                              },
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                const Text('切换模型会丢弃不兼容的原生推理与厂商字段。'),
                const SizedBox(height: AppSpacing.sm),
                AppTextField(
                  controller: _preset,
                  readOnly: state.busy,
                  minLines: 3,
                  maxLines: 8,
                  decoration: const InputDecoration(labelText: '共享预设与文风'),
                ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final role in AgentRole.values)
                      InkWell(
                        onTap: state.busy
                            ? null
                            : () => _togglePresetRole(role),
                        canRequestFocus: false,
                        excludeFromSemantics: true,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Checkbox(
                              semanticLabel: agentRoleLabel(role),
                              value: _presetRoles.contains(role),
                              onChanged: state.busy
                                  ? null
                                  : (_) => _togglePresetRole(role),
                            ),
                            ExcludeSemantics(child: Text(agentRoleLabel(role))),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(state.busy ? '运行中可以查看配置，结束后可编辑。' : '同名方案将覆盖；应用配置从下次调用生效。'),
                if (state.error.isNotEmpty)
                  Text(
                    state.error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: _close, child: const Text('关闭')),
          OutlinedButton(
            onPressed: state.busy ? null : _save,
            child: const Text('保存方案'),
          ),
          FilledButton(
            onPressed: state.busy ? null : _apply,
            child: Text('应用配置'),
          ),
        ],
      ),
    );
    return AppDialogActions(
      onCancel: _close,
      onSubmit: state.busy ? null : _apply,
      child: dialog,
    );
  }
}
