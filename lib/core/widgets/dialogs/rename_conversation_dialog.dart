import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/widgets/app_text_field.dart';

import 'package:oh_my_llm/core/widgets/dialogs/app_dialog_actions.dart';

/// 重命名会话标题的对话框。
///
/// 供聊天页和历史页共用，避免代码重复。
class RenameConversationDialog extends StatefulWidget {
  const RenameConversationDialog({
    required this.initialTitle,
    this.title = '重命名会话',
    this.labelText = '会话标题',
    super.key,
  });

  /// 当前标题，作为输入框初始值。
  final String initialTitle;

  /// 弹窗标题文案。
  final String title;

  /// 输入框标签文案。
  final String labelText;

  @override
  State<RenameConversationDialog> createState() =>
      _RenameConversationDialogState();
}

/// 重命名对话框的输入与提交状态。
class _RenameConversationDialogState extends State<RenameConversationDialog> {
  late final TextEditingController _titleController;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.initialTitle);
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppDialogActions(
      onSubmit: _submit,
      child: AlertDialog(
        title: Text(widget.title),
        content: AppTextField(
          controller: _titleController,
          decoration: InputDecoration(labelText: widget.labelText),
          autofocus: true,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(onPressed: _submit, child: const Text('保存')),
        ],
      ),
    );
  }

  void _submit() {
    final value = _titleController.value;
    if (value.composing.isValid && !value.composing.isCollapsed) return;
    final nextTitle = value.text.trim();
    if (nextTitle.isNotEmpty) Navigator.of(context).pop(nextTitle);
  }
}
