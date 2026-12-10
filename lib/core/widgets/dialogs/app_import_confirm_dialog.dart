import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_inline_notice.dart';
import 'package:oh_my_llm/core/widgets/dialogs/app_dialog_actions.dart';
import 'package:oh_my_llm/core/widgets/transfer_summary_list.dart';

class AppImportConfirmDialog extends StatelessWidget {
  const AppImportConfirmDialog({
    required this.title,
    required this.introduction,
    required this.summaries,
    required this.summaryNote,
    required this.busy,
    required this.sensitive,
    required this.acknowledged,
    required this.onAcknowledged,
    required this.onSubmit,
    this.emptyMessage,
    this.statusMessage,
    this.details = const [],
    super.key,
  });
  final String title, summaryNote;
  final List<Widget> introduction;
  final String? emptyMessage, statusMessage;
  final List<String> details;
  final List<TransferSummaryViewItem> summaries;
  final bool busy, sensitive, acknowledged;
  final ValueChanged<bool> onAcknowledged;
  final VoidCallback onSubmit;
  @override
  Widget build(BuildContext context) {
    final submit = busy || (sensitive && !acknowledged) ? null : onSubmit;
    return AppDialogActions(
      onSubmit: submit,
      child: PopScope<void>(
        canPop: !busy,
        child: AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ...introduction,
                if (sensitive) ...[
                  const SizedBox(height: 12),
                  _buildSensitiveWarning(context),
                ],
                const SizedBox(height: 12),
                TransferSummaryList(items: summaries),
                if (summaries.isEmpty && emptyMessage != null)
                  Text(emptyMessage!),
                const SizedBox(height: 12),
                Text(summaryNote, style: Theme.of(context).textTheme.bodySmall),
                if (statusMessage != null) ...[
                  const SizedBox(height: 12),
                  AppInlineNotice.error(message: statusMessage!),
                  for (final detail in details)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(detail),
                    ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: submit,
              child: Text(busy ? '导入中...' : '导入'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSensitiveWarning(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(AppRadii.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('包含敏感凭据'),
          const SizedBox(height: 4),
          const Text('服务商 API Key 或自定义 Header 值可能包含 token。'),
          Row(
            children: [
              Checkbox(
                value: acknowledged,
                onChanged: busy
                    ? null
                    : (value) => onAcknowledged(value ?? false),
              ),
              const Expanded(child: Text('我确认导入这些敏感内容')),
            ],
          ),
        ],
      ),
    );
  }
}
