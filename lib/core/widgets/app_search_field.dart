import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_text_field.dart';

class AppSearchField extends StatelessWidget {
  const AppSearchField({
    required this.controller,
    required this.onChanged,
    this.focusNode,
    this.hintText,
    this.labelText,
    this.onCleared,
    super.key,
  });
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? hintText, labelText;
  final ValueChanged<String> onChanged;
  final VoidCallback? onCleared;
  @override
  Widget build(BuildContext context) => AppTextField(
    controller: controller,
    focusNode: focusNode,
    onChanged: onChanged,
    autocorrect: labelText == null,
    enableSuggestions: labelText == null,
    textInputAction: labelText == null
        ? TextInputAction.done
        : TextInputAction.search,
    decoration: InputDecoration(
      hintText: hintText,
      labelText: labelText,
      isDense: hintText == null ? null : true,
      contentPadding: hintText == null
          ? null
          : const EdgeInsets.symmetric(horizontal: 10, vertical: AppSpacing.xs),
      prefixIcon: Icon(
        Icons.search_rounded,
        size: hintText == null ? null : 18,
      ),
      prefixIconConstraints: hintText == null
          ? null
          : const BoxConstraints(minWidth: 36, minHeight: 36),
      suffixIcon: controller == null
          ? null
          : ValueListenableBuilder(
              valueListenable: controller!,
              builder: (context, value, _) => value.text.isEmpty
                  ? const SizedBox.shrink()
                  : IconButton(
                      tooltip: '清除搜索',
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        controller!.clear();
                        if (onCleared != null) {
                          onCleared!();
                        } else {
                          onChanged('');
                        }
                        focusNode?.requestFocus();
                      },
                    ),
            ),
    ),
  );
}
