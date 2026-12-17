import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/theme/app_ui_colors.dart';

class AppSelectableSurface extends StatelessWidget {
  const AppSelectableSurface({
    required this.selected,
    required this.child,
    this.border,
    this.borderRadius,
    super.key,
  });
  final bool selected;
  final Widget child;
  final BoxBorder? border;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).uiColors.selection;
    return AnimatedContainer(
      duration: AppAnimations.resolve(context, AppAnimations.quickTransition),
      curve: AppAnimations.standardCurve,
      decoration: BoxDecoration(
        color: selected ? color : color.withValues(alpha: 0),
        border: border,
        borderRadius: borderRadius,
      ),
      clipBehavior: borderRadius == null ? Clip.none : Clip.antiAlias,
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}
