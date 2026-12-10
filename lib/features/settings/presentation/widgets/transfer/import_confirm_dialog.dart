import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/widgets/dialogs/app_import_confirm_dialog.dart';
import 'package:oh_my_llm/core/widgets/transfer_summary_list.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_import_batch.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_types.dart';

/// 配置导入确认对话框。
///
/// 对话框只消费 coordinator 已准备好的 batch，不重新读取剪贴板或解析配置，
/// 以保证用户确认的摘要与实际执行内容一致。
class ImportConfirmDialog extends StatefulWidget {
  const ImportConfirmDialog({required this.batch, super.key});

  final SettingsImportBatch batch;

  @override
  State<ImportConfirmDialog> createState() => _ImportConfirmDialogState();
}

class _ImportConfirmDialogState extends State<ImportConfirmDialog> {
  late SettingsImportBatch _batch;
  bool _isImporting = false;
  bool _sensitiveAcknowledged = false;
  String? _statusMessage;
  List<String> _statusDetails = const [];

  @override
  void initState() {
    super.initState();
    _batch = widget.batch;
  }

  @override
  Widget build(BuildContext context) => AppImportConfirmDialog(
    title: '检测到配置导入数据',
    introduction: [const Text('剪贴板中包含本应用的配置数据，是否导入？')],
    summaries: [
      for (final item in _batch.summaryItems)
        TransferSummaryViewItem(
          label: item.label,
          trailingText: item.trailingText,
        ),
    ],
    summaryNote: '以下为待导入的配置摘要，导入后不影响未列出的本地配置。',
    busy: _isImporting,
    sensitive: _batch.containsSensitive,
    acknowledged: _sensitiveAcknowledged,
    onAcknowledged: (v) => setState(() => _sensitiveAcknowledged = v),
    onSubmit: _handleImport,
    statusMessage: _statusMessage,
    details: _statusDetails,
  );

  Future<void> _handleImport() async {
    if (_isImporting || (_batch.containsSensitive && !_sensitiveAcknowledged)) {
      return;
    }
    setState(() {
      _isImporting = true;
      _statusMessage = null;
      _statusDetails = const [];
    });

    try {
      final result = await _batch.execute(
        confirmedSensitive: _sensitiveAcknowledged,
      );
      if (!mounted) return;

      if (result is SettingsImportSuccess) {
        Navigator.of(context).pop(true);
        return;
      }
      if (result is SettingsImportStalePreview) {
        setState(() {
          _batch = result.refreshedBatch;
          _isImporting = false;
          _sensitiveAcknowledged = false;
          _statusMessage = '本地设置已变化，请重新确认';
          _statusDetails = const [];
        });
        return;
      }
      if (result is SettingsImportPartialFailure) {
        setState(() {
          _isImporting = false;
          _statusMessage = '部分配置已导入';
          _statusDetails = [
            if (result.completed.isNotEmpty) '已完成：${_labels(result.completed)}',
            '失败：${result.failedLabel}',
            if (result.notAttempted.isNotEmpty)
              '未执行：${_labels(result.notAttempted)}',
            result.safeReason,
          ];
        });
        return;
      }
      if (result is SettingsImportFailure) {
        setState(() {
          _isImporting = false;
          _statusMessage = result.safeReason;
          _statusDetails = const [];
        });
        return;
      }
      if (result is SettingsImportSensitiveConfirmationRequired) {
        setState(() {
          _isImporting = false;
          _sensitiveAcknowledged = false;
          _statusMessage = '导入敏感内容前需要确认';
          _statusDetails = const [];
        });
        return;
      }
      if (result is SettingsImportAlreadyConsumed) {
        setState(() {
          _isImporting = false;
          _statusMessage = '导入未完成，请重新准备';
          _statusDetails = const [];
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isImporting = false;
        _statusMessage = '导入未完成，请重试';
        _statusDetails = const [];
      });
    }
  }

  String _labels(Iterable<SettingsTransferSummaryItem> items) =>
      items.map((item) => item.label).join('、');
}
