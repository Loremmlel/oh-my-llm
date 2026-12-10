import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';

import 'package:oh_my_llm/core/theme/app_ui_colors.dart';

enum _NoticeKind { error, warning, info, success }

/// 轻量原位反馈，文字与图标共同表达状态，不覆盖整块阅读画布。
class AppInlineNotice extends StatelessWidget {
  const AppInlineNotice.error({required this.message, this.trailing, super.key})
    : _kind = _NoticeKind.error;
  const AppInlineNotice.warning({
    required this.message,
    this.trailing,
    super.key,
  }) : _kind = _NoticeKind.warning;
  const AppInlineNotice.info({required this.message, this.trailing, super.key})
    : _kind = _NoticeKind.info;
  const AppInlineNotice.success({
    required this.message,
    this.trailing,
    super.key,
  }) : _kind = _NoticeKind.success;
  final String message;
  final Widget? trailing;
  final _NoticeKind _kind;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (color, icon) = switch (_kind) {
      _NoticeKind.error => (theme.colorScheme.error, Icons.error_outline),
      _NoticeKind.warning => (
        theme.uiColors.warning,
        Icons.warning_amber_rounded,
      ),
      _NoticeKind.info => (theme.colorScheme.primary, Icons.info_outline),
      _NoticeKind.success => (
        theme.colorScheme.primary,
        Icons.check_circle_outline,
      ),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: color, width: 2)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: SelectableText(
                message,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurface,
                  height: 1.5,
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}
