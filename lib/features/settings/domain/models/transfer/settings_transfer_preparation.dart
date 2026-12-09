import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_import_batch.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_document.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_document_codec.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_types.dart';

/// 导出准备的 sealed 结果。
sealed class SettingsExportPreparation {
  const SettingsExportPreparation();
}

/// 当前选择的分组没有任何可导出的 section 内容。
final class SettingsExportNoContent extends SettingsExportPreparation {
  const SettingsExportNoContent();
}

/// 已完成导出编码、但尚未把文本交给外部系统的批次。
final class SettingsExportBatch extends SettingsExportPreparation {
  SettingsExportBatch({
    required this.document,
    required Iterable<SettingsTransferSummaryItem> summaryItems,
    required this.containsSensitive,
  }) : summaryItems = List<SettingsTransferSummaryItem>.unmodifiable(
         summaryItems,
       );

  final SettingsTransferDocument document;
  final List<SettingsTransferSummaryItem> summaryItems;
  final bool containsSensitive;

  /// 只有确认敏感内容后，才允许把完整文档序列化为可外传文本。
  SettingsExportExposureResult exposeJson({required bool confirmedSensitive}) {
    if (containsSensitive && !confirmedSensitive) {
      return const SettingsExportSensitiveConfirmationRequired();
    }
    return SettingsExportJsonExposed(
      SettingsTransferDocumentCodec.encodeJson(document),
    );
  }
}

/// 导出文本暴露给外部 adapter 前的确认结果。
sealed class SettingsExportExposureResult {
  const SettingsExportExposureResult();
}

final class SettingsExportSensitiveConfirmationRequired
    extends SettingsExportExposureResult {
  const SettingsExportSensitiveConfirmationRequired();
}

final class SettingsExportJsonExposed extends SettingsExportExposureResult {
  const SettingsExportJsonExposed(this.text);

  final String text;
}

/// 导入准备的 sealed 结果。
sealed class SettingsImportPreparation {
  const SettingsImportPreparation();
}

final class SettingsImportMalformed extends SettingsImportPreparation {
  const SettingsImportMalformed();

  String get label => '导入内容无效';
}

final class SettingsImportUnsupportedVersion extends SettingsImportPreparation {
  const SettingsImportUnsupportedVersion([this.version]);

  final int? version;

  String get label => '不支持的设置传输版本';
}

final class SettingsImportUnknownSection extends SettingsImportPreparation {
  const SettingsImportUnknownSection(this.sectionKey);

  final String sectionKey;

  String get label => '未知设置项';
}

final class SettingsImportSectionOutsideAllowedGroups
    extends SettingsImportPreparation {
  const SettingsImportSectionOutsideAllowedGroups({
    required this.sectionKey,
    required this.label,
  });

  final String sectionKey;
  final String label;
}

final class SettingsImportInvalidSectionPayload
    extends SettingsImportPreparation {
  const SettingsImportInvalidSectionPayload({
    required this.sectionKey,
    required this.label,
  });

  final String sectionKey;
  final String label;
}

final class SettingsImportNoChanges extends SettingsImportPreparation {
  const SettingsImportNoChanges();

  String get label => '没有可导入的变化';
}

final class SettingsImportReady extends SettingsImportPreparation {
  const SettingsImportReady(this.batch);

  final SettingsImportBatch batch;
}
