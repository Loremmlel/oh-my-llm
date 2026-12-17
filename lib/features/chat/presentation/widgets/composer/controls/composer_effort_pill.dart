import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/llm/llm_reasoning_effort.dart';

import 'package:oh_my_llm/features/chat/presentation/widgets/composer/composer_helpers.dart';

class ComposerEffortPill extends StatelessWidget {
  const ComposerEffortPill({
    required this.theme,
    required this.supportsReasoning,
    required this.reasoningEnabled,
    required this.reasoningEffort,
    required this.onReasoningEffortChanged,
    super.key,
  });

  final ThemeData theme;
  final bool supportsReasoning;
  final bool reasoningEnabled;
  final ReasoningEffort reasoningEffort;
  final ValueChanged<ReasoningEffort>? onReasoningEffortChanged;

  @override
  Widget build(BuildContext context) {
    final isActive = supportsReasoning && reasoningEnabled;
    final labelColor = isActive
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;

    return PopupMenuButton<ReasoningEffort>(
      popUpAnimationStyle: AppAnimations.menuStyle(context),
      enabled: isActive,
      initialValue: reasoningEffort,
      tooltip: '思考强度',
      onSelected: (value) => onReasoningEffortChanged?.call(value),
      itemBuilder: (context) => ReasoningEffort.values
          .map(
            (effort) =>
                PopupMenuItem(value: effort, child: Text(effortLabel(effort))),
          )
          .toList(growable: false),
      child: AnimatedContainer(
        duration: AppAnimations.resolve(context, AppAnimations.quickTransition),
        curve: AppAnimations.standardCurve,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadii.sm),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              effortLabel(reasoningEffort),
              style: theme.textTheme.bodySmall?.copyWith(color: labelColor),
            ),
            const SizedBox(width: 4),
            Icon(Icons.expand_more_rounded, size: 14, color: labelColor),
          ],
        ),
      ),
    );
  }
}
