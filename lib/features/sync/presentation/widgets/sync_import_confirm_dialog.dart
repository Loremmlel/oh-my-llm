import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/dialogs/app_dialog_actions.dart';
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
  Widget build(BuildContext context) {
    final dialog = PopScope<void>(
      canPop: !_isImporting,
      child: _buildAlertDialog(context),
    );
    return AppDialogActions(
      onSubmit: _isImporting || (_containsSensitive && !_sensitiveAcknowledged)
          ? null
          : _handleImport,
      child: dialog,
    );
  }

  Widget _buildAlertDialog(BuildContext context) {
    final hasSensitiveData = _containsSensitive;
    final summaryItems = [
      for (final summary in _summaries)
        TransferSummaryViewItem(
          label: summary.label,
          trailingText: summary.trailingText,
        ),
    ];

    return AlertDialog(
      title: const Text('确认同步配置'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.sourceDeviceName != null) ...[
              Text('来源设备：${widget.sourceDeviceName}'),
              const SizedBox(height: 12),
            ],
            const Text('即将导入本机以下配置：'),
            if (hasSensitiveData) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(AppRadii.sm),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('包含敏感凭据'),
                    const SizedBox(height: 4),
                    const Text('服务商 API Key 或自定义请求头可能包含 token。'),
                    Row(
                      children: [
                        Checkbox(
                          value: _sensitiveAcknowledged,
                          onChanged: _isImporting
                              ? null
                              : (value) => setState(
                                  () => _sensitiveAcknowledged = value ?? false,
                                ),
                        ),
                        const Expanded(child: Text('我确认导入这些敏感内容')),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            TransferSummaryList(items: summaryItems),
            if (summaryItems.isEmpty) const Text('没有可导入的变化'),
            const SizedBox(height: 12),
            Text(
              '与本地内容重复的条目已被过滤，以上均为待导入变化。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isImporting
              ? null
              : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed:
              _isImporting || (hasSensitiveData && !_sensitiveAcknowledged)
              ? null
              : _handleImport,
          child: Text(_isImporting ? '导入中...' : '导入'),
        ),
      ],
    );
  }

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
