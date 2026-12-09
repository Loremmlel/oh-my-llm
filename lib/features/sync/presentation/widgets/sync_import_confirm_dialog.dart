import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/widgets/dialogs/app_import_confirm_dialog.dart';
import 'package:oh_my_llm/core/widgets/transfer_summary_list.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_import_batch.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_types.dart';
import 'package:oh_my_llm/features/sync/application/sync_client_controller.dart';

/// 同步导入确认对话框。
class SyncImportConfirmDialog extends ConsumerStatefulWidget {
  const SyncImportConfirmDialog({
    required this.preparedImport,
    this.sourceDeviceName,
    super.key,
  });

  final SettingsImportBatch preparedImport;
  final String? sourceDeviceName;

  @override
  ConsumerState<SyncImportConfirmDialog> createState() =>
      _SyncImportConfirmDialogState();
}

class _SyncImportConfirmDialogState
    extends ConsumerState<SyncImportConfirmDialog> {
  bool _isImporting = false;
  bool _sensitiveAcknowledged = false;
  String? _errorMessage;
  late SettingsImportBatch _preparedImport = widget.preparedImport;

  List<SettingsTransferSummaryItem> get _summaries =>
      _preparedImport.summaryItems;

  bool get _containsSensitive => _preparedImport.containsSensitive;

  @override
  Widget build(BuildContext context) => AppImportConfirmDialog(
    title: '确认同步配置',
    introduction: [
      if (widget.sourceDeviceName != null) ...[
        Text('来源设备：${widget.sourceDeviceName}'),
        const SizedBox(height: 12),
      ],
      const Text('即将导入本机以下配置：'),
    ],
    summaries: [
      for (final item in _summaries)
        TransferSummaryViewItem(
          label: item.label,
          trailingText: item.trailingText,
        ),
    ],
    summaryNote: '与本地内容重复的条目已被过滤，以上均为待导入变化。',
    busy: _isImporting,
    sensitive: _containsSensitive,
    acknowledged: _sensitiveAcknowledged,
    onAcknowledged: (v) => setState(() => _sensitiveAcknowledged = v),
    onSubmit: _handleImport,
    statusMessage: _errorMessage,
    emptyMessage: '没有可导入的变化',
  );

  Future<void> _handleImport() async {
    if (_isImporting || (_containsSensitive && !_sensitiveAcknowledged)) return;
    setState(() {
      _isImporting = true;
      _errorMessage = null;
    });

    try {
      final result = await ref
          .read(syncClientControllerProvider.notifier)
          .executePreparedImport(confirmedSensitive: _sensitiveAcknowledged);
      if (!mounted) return;
      switch (result) {
        case SettingsImportSuccess():
          Navigator.of(context).pop(true);
        case SettingsImportSensitiveConfirmationRequired():
          setState(() {
            _isImporting = false;
            _sensitiveAcknowledged = false;
            _errorMessage = '请确认导入敏感内容后重试';
          });
        case SettingsImportStalePreview(:final refreshedBatch):
          setState(() {
            _isImporting = false;
            _preparedImport = refreshedBatch;
            _sensitiveAcknowledged = false;
            _errorMessage = '本地设置已变化，请重新确认';
          });
        case SettingsImportFailure(:final safeReason):
          setState(() {
            _isImporting = false;
            _errorMessage = safeReason;
          });
        case SettingsImportPartialFailure(
          :final failedLabel,
          :final safeReason,
        ):
          setState(() {
            _isImporting = false;
            _errorMessage = '部分配置已导入：$failedLabel。$safeReason';
          });
        case SettingsImportAlreadyConsumed():
          setState(() {
            _isImporting = false;
            _errorMessage = '导入批次已处理，请重新同步';
          });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isImporting = false;
        _errorMessage = '导入未完成，请重试';
      });
    }
  }
}
