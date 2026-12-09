import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/widgets/app_text_field.dart';
import 'package:oh_my_llm/features/settings/application/providers/model_catalog_workflow.dart';
import 'package:oh_my_llm/features/settings/domain/models/providers/llm_provider_config.dart';
import 'package:oh_my_llm/features/settings/domain/models/providers/model_catalog_entry.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/providers/forms/model_fetch_section.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/shared/settings_form_dialog_scaffold.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/shared/settings_form_dialog_state_mixin.dart';

/// 服务商下模型表单的提交数据。
class ModelConfigFormData {
  const ModelConfigFormData({
    required this.displayName,
    required this.modelName,
    required this.supportsReasoning,
    this.supportsImageInput = false,
  });

  final String displayName;
  final String modelName;
  final bool supportsReasoning;
  final bool supportsImageInput;
}

/// 批量添加模型的单项数据。
class ModelBatchFormData {
  const ModelBatchFormData({
    required this.displayName,
    required this.modelName,
    required this.supportsReasoning,
    this.supportsImageInput = false,
  });

  final String displayName;
  final String modelName;
  final bool supportsReasoning;
  final bool supportsImageInput;
}

enum _FormMode { manual, fetch }

/// 新增或编辑服务商下模型的对话框。
class ModelConfigFormDialog extends StatefulWidget {
  const ModelConfigFormDialog({
    required this.provider,
    required this.onSubmit,
    required this.onBatchAdd,
    required this.fetchModels,
    this.initialValue,
    this.initialBatchMode = false,
    super.key,
  });

  final LlmProviderConfig provider;

  final Future<void> Function(ModelConfigFormData formData) onSubmit;

  final Future<void> Function(List<ModelBatchFormData> items) onBatchAdd;

  final Future<List<ModelCatalogEntry>> Function(ModelCatalogRequest request)
  fetchModels;

  final LlmProviderModelConfig? initialValue;
  final bool initialBatchMode;

  @override
  State<ModelConfigFormDialog> createState() => _ModelConfigFormDialogState();
}

class _ModelConfigFormDialogState extends State<ModelConfigFormDialog>
    with SettingsFormDialogStateMixin {
  late final TextEditingController _displayNameController;
  late final TextEditingController _modelNameController;
  late bool _supportsReasoning;
  late bool _supportsImageInput;
  _FormMode _mode = _FormMode.manual;

  final GlobalKey<ModelFetchSectionState> _fetchSectionKey =
      GlobalKey<ModelFetchSectionState>();

  @override
  void initState() {
    super.initState();
    _mode = widget.initialBatchMode ? _FormMode.fetch : _FormMode.manual;
    _displayNameController = initController(
      widget.initialValue?.displayName ?? '',
    );
    _modelNameController = initController(widget.initialValue?.modelName ?? '');
    _supportsReasoning = widget.initialValue?.supportsReasoning ?? false;
    _supportsImageInput = widget.initialValue?.supportsImageInput ?? false;
  }

  @override
  void dispose() {
    disposeAllControllers();
    super.dispose();
  }

  bool get _isEditing => widget.initialValue != null;

  bool get _isBatchSubmitReady {
    final section = _fetchSectionKey.currentState;
    if (section == null) return false;
    final selected = section.selectedEntries;
    if (selected.isEmpty) return false;
    return selected.every((e) => e.displayName.trim().isNotEmpty);
  }

  @override
  Widget build(BuildContext context) {
    return SettingsFormDialogScaffold(
      title: _isEditing ? '编辑模型' : '新增模型',
      helpText: '深度思考能力决定聊天页是否展示思考选项。\n\n仅在模型支持图像输入时开启图像能力；关闭后无法发送含图片的上下文。',
      formKey: formKey,
      isSaving: isSaving,
      onSubmit: _handleSubmit,
      width: 520,
      submitLabel: _mode == _FormMode.fetch ? '添加所选模型' : '保存',
      submitEnabled: _mode != _FormMode.fetch || _isBatchSubmitReady,
      shouldScrollContent: (_) => false,
      child: CustomScrollView(
        primary: false,
        shrinkWrap: true,
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!_isEditing) _buildModeSwitch(),
                Visibility(
                  visible: _isEditing || _mode == _FormMode.manual,
                  maintainState: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: _buildManualForm(),
                  ),
                ),
              ],
            ),
          ),
          if (!_isEditing)
            ModelFetchSection(
              key: _fetchSectionKey,
              visible: _mode == _FormMode.fetch,
              provider: widget.provider,
              fetchModels: widget.fetchModels,
              onSelectionChanged: () => setState(() {}),
            ),
        ],
      ),
    );
  }

  Widget _buildModeSwitch() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: SegmentedButton<_FormMode>(
        showSelectedIcon: false,
        key: const ValueKey('model-config-mode-switch'),
        segments: const [
          ButtonSegment(
            value: _FormMode.manual,
            label: Text('手动输入'),
            icon: Icon(Icons.edit_outlined),
          ),
          ButtonSegment(
            value: _FormMode.fetch,
            label: Text('从 API 拉取'),
            icon: Icon(Icons.download_rounded),
          ),
        ],
        selected: {_mode},
        onSelectionChanged: (selection) {
          setState(() {
            _mode = selection.first;
          });
        },
      ),
    );
  }

  List<Widget> _buildManualForm() {
    return [
      AppTextField.form(
        key: const ValueKey('model-config-display-name-field'),
        controller: _displayNameController,
        decoration: const InputDecoration(
          labelText: '显示名称',
          hintText: '例如：DeepSeek V4 Flash',
        ),
        validator: validateRequired,
      ),
      const SizedBox(height: 12),
      AppTextField.form(
        key: const ValueKey('model-config-api-name-field'),
        controller: _modelNameController,
        decoration: const InputDecoration(
          labelText: 'API 模型名称',
          hintText: '例如：deepseek-v4-flash',
        ),
        validator: validateRequired,
      ),
      const SizedBox(height: 12),
      SwitchListTile.adaptive(
        key: const ValueKey('model-config-supports-reasoning-field'),
        contentPadding: EdgeInsets.zero,
        value: _supportsReasoning,
        title: const Text('支持深度思考'),
        onChanged: (value) {
          setState(() {
            _supportsReasoning = value;
          });
        },
      ),
      SwitchListTile.adaptive(
        key: const ValueKey('model-config-supports-image-field'),
        contentPadding: EdgeInsets.zero,
        value: _supportsImageInput,
        title: const Text('多模态 · 图像'),
        onChanged: (value) => setState(() => _supportsImageInput = value),
      ),
    ];
  }

  Future<void> _handleSubmit() async {
    if (_mode == _FormMode.manual) {
      if (!validateForm()) {
        return;
      }
      await submitAndClose(() {
        return widget.onSubmit(
          ModelConfigFormData(
            displayName: _displayNameController.text.trim(),
            modelName: _modelNameController.text.trim(),
            supportsReasoning: _supportsReasoning,
            supportsImageInput: _supportsImageInput,
          ),
        );
      });
      return;
    }

    // 拉取模式
    final section = _fetchSectionKey.currentState;
    if (section == null) return;

    final selectedEntries = section.selectedEntries;
    if (selectedEntries.isEmpty ||
        selectedEntries.any((e) => e.displayName.trim().isEmpty)) {
      return;
    }

    final items = selectedEntries
        .map(
          (e) => ModelBatchFormData(
            displayName: e.displayName.trim(),
            modelName: e.remoteModel.id,
            supportsReasoning: e.supportsReasoning,
            supportsImageInput: e.supportsImageInput,
          ),
        )
        .toList();

    await submitAndClose(() {
      return widget.onBatchAdd(items);
    });
  }
}
