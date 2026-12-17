import 'package:material_ui/material_ui.dart';

import 'package:oh_my_llm/core/widgets/app_entrance_transition.dart';

/// Chat 与 Agent 共用的轻量返回最新入口。
class AppScrollToLatestButton extends StatelessWidget {
  const AppScrollToLatestButton({
    required this.visible,
    required this.onPressed,
    this.tooltip = '回到最新',
    super.key,
  });
  final bool visible;
  final VoidCallback? onPressed;
  final String tooltip;

  @override
  Widget build(BuildContext context) => AppPresence(
    visible: visible,
    offset: const Offset(0, 8),
    builder: (context) => IconButton.outlined(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: const Icon(Icons.arrow_downward_rounded, size: 18),
      style: IconButton.styleFrom(
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: const CircleBorder(),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
    ),
  );
}
