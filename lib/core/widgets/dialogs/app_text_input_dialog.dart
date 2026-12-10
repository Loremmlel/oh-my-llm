import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/widgets/app_text_field.dart';
import 'package:oh_my_llm/core/widgets/dialogs/app_dialog_actions.dart';

class AppTextInputDialog extends StatefulWidget {
  const AppTextInputDialog({
    super.key,
    this.initialValue = '',
    required this.title,
    required this.decoration,
    this.confirmLabel = '保存',
    this.validator,
    this.maxLength,
    this.inputFormatters,
    this.textCapitalization = TextCapitalization.none,
  });
  static String? requireTitle(String value) => value.isEmpty ? '请输入名称' : null;
  final String initialValue, title, confirmLabel;
  final InputDecoration decoration;
  final String? Function(String)? validator;
  final int? maxLength;
  final List<TextInputFormatter>? inputFormatters;
  final TextCapitalization textCapitalization;
  @override
  State<AppTextInputDialog> createState() => _AppTextInputDialogState();
}

class _AppTextInputDialogState extends State<AppTextInputDialog> {
  late final _controller = TextEditingController(text: widget.initialValue);
  String? _error;
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.value;
    if (value.composing.isValid && !value.composing.isCollapsed) return;
    final text = value.text.trim();
    final error = widget.validator?.call(text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) => AppDialogActions(
    onSubmit: _submit,
    child: AlertDialog(
      title: Text(widget.title),
      content: AppTextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        decoration: widget.decoration.copyWith(errorText: _error),
        maxLength: widget.maxLength,
        inputFormatters: widget.inputFormatters,
        textCapitalization: widget.textCapitalization,
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    ),
  );
}
