import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_types.dart';

/// 已校验、等待确认执行的导入。执行时重新核对预览和敏感项授权。
abstract interface class SettingsImportBatch {
  List<SettingsTransferSummaryItem> get summaryItems;
  bool get containsSensitive;
  Future<SettingsImportExecutionResult> execute({
    required bool confirmedSensitive,
  });
}

sealed class SettingsImportExecutionResult {
  const SettingsImportExecutionResult();
}

final class SettingsImportSuccess extends SettingsImportExecutionResult {
  const SettingsImportSuccess();
}

final class SettingsImportSensitiveConfirmationRequired
    extends SettingsImportExecutionResult {
  const SettingsImportSensitiveConfirmationRequired();
}

final class SettingsImportStalePreview extends SettingsImportExecutionResult {
  const SettingsImportStalePreview(this.refreshedBatch);

  final SettingsImportBatch refreshedBatch;
}

final class SettingsImportFailure extends SettingsImportExecutionResult {
  const SettingsImportFailure({
    required this.failedLabel,
    required this.safeReason,
  });

  final String failedLabel;
  final String safeReason;
}

final class SettingsImportPartialFailure extends SettingsImportExecutionResult {
  const SettingsImportPartialFailure({
    required this.completed,
    required this.failedLabel,
    required this.notAttempted,
    required this.safeReason,
  });

  final List<SettingsTransferSummaryItem> completed;
  final String failedLabel;
  final List<SettingsTransferSummaryItem> notAttempted;
  final String safeReason;
}

final class SettingsImportAlreadyConsumed
    extends SettingsImportExecutionResult {
  const SettingsImportAlreadyConsumed();
}
