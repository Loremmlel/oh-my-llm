import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/widgets/app_input_label.dart';

/// 沿用原生文本编辑与表单校验，仅统一外置标签。
class AppTextField extends StatefulWidget {
  const AppTextField({
    this.controller,
    this.focusNode,
    this.decoration = const InputDecoration(),
    this.initialValue,
    this.validator,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.textAlign = TextAlign.start,
    this.textAlignVertical,
    this.autofocus = false,
    this.focusOnLabelTap = true,
    this.readOnly = false,
    this.enabled,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.maxLines = 1,
    this.minLines,
    this.maxLength,
    this.expands = false,
    this.inputFormatters,
    this.onChanged,
    this.onSubmitted,
    this.onTap,
    this.style,
    super.key,
  }) : _form = false;

  const AppTextField.form({
    this.controller,
    this.focusNode,
    this.decoration = const InputDecoration(),
    this.initialValue,
    this.validator,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.textAlign = TextAlign.start,
    this.textAlignVertical,
    this.autofocus = false,
    this.focusOnLabelTap = true,
    this.readOnly = false,
    this.enabled,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.maxLines = 1,
    this.minLines,
    this.maxLength,
    this.expands = false,
    this.inputFormatters,
    this.onChanged,
    this.onSubmitted,
    this.onTap,
    this.style,
    super.key,
  }) : _form = true;

  final bool _form;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final InputDecoration decoration;
  final String? initialValue;
  final FormFieldValidator<String>? validator;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final TextAlign textAlign;
  final TextAlignVertical? textAlignVertical;
  final bool autofocus,
      focusOnLabelTap,
      readOnly,
      autocorrect,
      enableSuggestions,
      expands;
  final bool? enabled;
  final int? maxLines, minLines, maxLength;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged, onSubmitted;
  final VoidCallback? onTap;
  final TextStyle? style;

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  final _focus = FocusNode();

  FocusNode get _effectiveFocusNode => widget.focusNode ?? _focus;

  @override
  void initState() {
    super.initState();
    _effectiveFocusNode.addListener(_handleFocusChange);
  }

  @override
  void didUpdateWidget(covariant AppTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _focus).removeListener(_handleFocusChange);
      _effectiveFocusNode.addListener(_handleFocusChange);
    }
  }

  @override
  void dispose() {
    _effectiveFocusNode.removeListener(_handleFocusChange);
    _focus.dispose();
    super.dispose();
  }

  void _handleFocusChange() {
    if (!_effectiveFocusNode.hasFocus || widget.maxLines == 1) return;
    // 多行输入框在无点击坐标的聚焦路径下（如焦点恢复、键盘切换）可能持有
    // 无效选区（offset: -1），EditableText 默认会把光标落到文末并强制滚到底部；
    // 提前归一化到开头，避免移动端长正文突然跳底，同时不影响点击正文精确落点。
    final controller = widget.controller;
    if (controller != null && !controller.selection.isValid) {
      controller.selection = const TextSelection.collapsed(offset: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final focus = _effectiveFocusNode;
    final decoration = AppInputLabel.fieldDecoration(widget.decoration);
    final field = widget._form
        ? TextFormField(
            controller: widget.controller,
            focusNode: focus,
            decoration: decoration,
            initialValue: widget.initialValue,
            validator: widget.validator,
            keyboardType: widget.keyboardType,
            textInputAction: widget.textInputAction,
            textCapitalization: widget.textCapitalization,
            textAlign: widget.textAlign,
            textAlignVertical: widget.textAlignVertical,
            autofocus: widget.autofocus,
            readOnly: widget.readOnly,
            enabled: widget.enabled,
            autocorrect: widget.autocorrect,
            enableSuggestions: widget.enableSuggestions,
            maxLines: widget.maxLines,
            minLines: widget.minLines,
            maxLength: widget.maxLength,
            expands: widget.expands,
            inputFormatters: widget.inputFormatters,
            onChanged: widget.onChanged,
            onFieldSubmitted: widget.onSubmitted,
            onTap: widget.onTap,
            style: widget.style,
          )
        : TextField(
            controller: widget.controller,
            focusNode: focus,
            decoration: decoration,
            keyboardType: widget.keyboardType,
            textInputAction: widget.textInputAction,
            textCapitalization: widget.textCapitalization,
            textAlign: widget.textAlign,
            textAlignVertical: widget.textAlignVertical,
            autofocus: widget.autofocus,
            readOnly: widget.readOnly,
            enabled: widget.enabled,
            autocorrect: widget.autocorrect,
            enableSuggestions: widget.enableSuggestions,
            maxLines: widget.maxLines,
            minLines: widget.minLines,
            maxLength: widget.maxLength,
            expands: widget.expands,
            inputFormatters: widget.inputFormatters,
            onChanged: widget.onChanged,
            onSubmitted: widget.onSubmitted,
            onTap: widget.onTap,
            style: widget.style,
          );
    return AppInputLabel(
      decoration: widget.decoration,
      expands: widget.expands,
      onLabelTap: widget.enabled == false || !widget.focusOnLabelTap
          ? null
          : focus.requestFocus,
      child: field,
    );
  }
}
