import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';

import 'package:oh_my_llm/core/widgets/app_input_label.dart';

/// 下拉字段共用内容宽度规则；长选项限宽，并提供完整选中值的提示。
class AppDropdownField<T> extends StatefulWidget {
  const AppDropdownField({
    required this.items,
    required this.onChanged,
    this.initialValue,
    this.decoration = const InputDecoration(),
    this.validator,
    this.borderRadius,
    this.isExpanded = true,
    this.isDense = true,
    this.fillWidth = false,
    super.key,
  });

  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final T? initialValue;
  final InputDecoration decoration;
  final FormFieldValidator<T>? validator;
  final BorderRadius? borderRadius;
  final bool isExpanded;
  final bool isDense;

  /// 侧栏等纵向字段组使用同一列宽；普通短字段仍按内容限宽。
  final bool fillWidth;

  @override
  State<AppDropdownField<T>> createState() => _AppDropdownFieldState<T>();
}

class _AppDropdownFieldState<T> extends State<AppDropdownField<T>> {
  final _textWidths = <String, double>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _textWidths.clear();
  }

  var _fieldKey = GlobalKey<FormFieldState<T>>();
  final _focus = FocusNode();

  @override
  void dispose() {
    // 下拉控件随选中键重建卸载时，不把焦点回弹给先前聚焦的长正文框。
    if (_focus.hasFocus) {
      _focus.unfocus(disposition: UnfocusDisposition.scope);
    }
    _focus.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(AppDropdownField<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items != widget.items) {
      final labels = {
        for (final item in widget.items) _text(item.child),
        widget.decoration.labelText,
        widget.decoration.hintText,
      };
      _textWidths.removeWhere((label, _) => !labels.contains(label));
    }
    final selected = _fieldKey.currentState?.value;
    if (selected != null &&
        !widget.items.any((item) => item.value == selected)) {
      // initialValue 的变化由 Material 同步；仅移除内部已选项时重建字段。
      _fieldKey = GlobalKey<FormFieldState<T>>();
    }
  }

  String? _text(Widget child) => switch (child) {
    Text(:final data) => data,
    Tooltip(:final child?) => _text(child),
    _ => null,
  };

  double _measurePreferredWidth(ThemeData theme) {
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final style = theme.textTheme.titleMedium;
    final padding =
        (widget.decoration.contentPadding ??
                theme.inputDecorationTheme.contentPadding ??
                const EdgeInsets.symmetric(horizontal: AppSpacing.sm))
            .resolve(direction);
    // 箭头、字段内边距和帮助按钮都需要独立空间，不能挤掉选中值。
    final chromeWidth =
        padding.horizontal +
        24 +
        AppSpacing.sm +
        (widget.decoration.suffixIcon == null
            ? 0
            : AppInteractionSizes.minimumHitTarget);
    var preferredWidth = 112.0;
    for (final text in [
      widget.decoration.labelText,
      widget.decoration.hintText,
      for (final item in widget.items) _text(item.child),
    ]) {
      if (text == null) continue;
      final width = _textWidths.putIfAbsent(text, () {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: direction,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        final width = painter.width;
        painter.dispose();
        return width;
      });
      preferredWidth = math.max(preferredWidth, width + chromeWidth);
      if (preferredWidth >= AppContentWidths.shortField) break;
    }
    if (widget.items.any((item) => _text(item.child) == null)) {
      preferredWidth = AppContentWidths.shortField;
    }
    return preferredWidth;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final useFillWidth = widget.fillWidth && constraints.hasBoundedWidth;
        final width = useFillWidth
            ? constraints.maxWidth
            : math.min(
                constraints.maxWidth,
                math.min(
                  AppContentWidths.shortField,
                  _measurePreferredWidth(theme).ceilToDouble(),
                ),
              );
        return Align(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: 1,
          child: SizedBox(
            width: width,
            child: AppInputLabel(
              decoration: widget.decoration,
              onLabelTap: widget.onChanged == null ? null : _focus.requestFocus,
              child: DropdownButtonFormField<T>(
                key: _fieldKey,
                initialValue: widget.initialValue,
                focusNode: _focus,
                elevation: 0,
                dropdownColor: theme.colorScheme.surface,
                icon:
                    widget.decoration.suffixIcon ??
                    const Icon(Icons.expand_more, size: 18),
                decoration: widget.decoration.labelText == null
                    ? widget.decoration
                    : AppInputLabel.fieldDecoration(widget.decoration),
                items: widget.items,
                // 由 FormField 选择提示，避免父级不重建时仍显示旧值。
                selectedItemBuilder: (context) => [
                  for (final item in widget.items)
                    Tooltip(
                      message: _text(item.child) ?? '',
                      excludeFromSemantics: true,
                      child: item.child,
                    ),
                ],
                onChanged: widget.onChanged,
                validator: widget.validator,
                borderRadius:
                    widget.borderRadius ?? BorderRadius.circular(AppRadii.sm),
                isExpanded: widget.isExpanded,
                isDense: widget.isDense,
              ),
            ),
          ),
        );
      },
    );
  }
}
