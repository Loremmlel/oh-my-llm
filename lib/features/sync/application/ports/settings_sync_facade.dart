import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/features/settings/application/transfer/settings_transfer_coordinator.dart';
import 'package:oh_my_llm/features/settings/application/transfer/settings_transfer_coordinator_provider.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_import_batch.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_document.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_preparation.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_types.dart';
import 'package:oh_my_llm/features/sync/domain/models/protocol/sync_types.dart';

/// prepareIncoming 失败时的安全、可展示异常；不携带文档或 participant payload。
class SettingsSyncPreparationException implements Exception {
  const SettingsSyncPreparationException(this.safeMessage);

  final String safeMessage;

  @override
  String toString() => safeMessage;
}

final class SettingsSyncNoNewDataException
    extends SettingsSyncPreparationException {
  const SettingsSyncNoNewDataException() : super('远端配置与本机完全一致，无需导入');
}

/// Sync 对 Settings transfer 的唯一聚合边界。
abstract interface class SettingsSyncFacade {
  List<SettingsTransferGroupDescriptor> get availableGroups;

  SettingsTransferDocument exportGroups(Set<SettingsSyncGroupId> groups);

  SettingsImportBatch prepareIncoming(
    SettingsTransferDocument document, {
    required Set<SettingsSyncGroupId> requestedGroups,
  });
}

final settingsSyncFacadeProvider = Provider<SettingsSyncFacade>(
  (ref) => _SettingsSyncFacade(ref.watch(settingsTransferCoordinatorProvider)),
);

final class _SettingsSyncFacade implements SettingsSyncFacade {
  _SettingsSyncFacade(this.coordinator);
  final SettingsTransferCoordinator coordinator;
  @override
  List<SettingsTransferGroupDescriptor> get availableGroups =>
      coordinator.groups;

  @override
  SettingsTransferDocument exportGroups(Set<SettingsSyncGroupId> groups) {
    final resolved = _resolveGroups(groups);
    final preparation = coordinator.exportGroups(resolved);
    return switch (preparation) {
      SettingsExportNoContent() => SettingsTransferDocument(sections: const {}),
      SettingsExportBatch(:final document) => document,
    };
  }

  @override
  SettingsImportBatch prepareIncoming(
    SettingsTransferDocument document, {
    required Set<SettingsSyncGroupId> requestedGroups,
  }) {
    final allowedGroups = _resolveGroups(requestedGroups);
    final preparation = coordinator.prepareDocument(
      document,
      allowedGroups: allowedGroups,
    );
    return switch (preparation) {
      SettingsImportNoChanges() => throw const SettingsSyncNoNewDataException(),
      SettingsImportReady(:final batch) => batch,
      SettingsImportMalformed() => throw const SettingsSyncPreparationException(
        '导入内容无效',
      ),
      SettingsImportUnsupportedVersion() =>
        throw const SettingsSyncPreparationException('不支持的设置传输版本'),
      SettingsImportUnknownSection() =>
        throw const SettingsSyncPreparationException('同步内容包含未知设置项'),
      SettingsImportSectionOutsideAllowedGroups() =>
        throw const SettingsSyncPreparationException('同步内容包含未请求的配置项'),
      SettingsImportInvalidSectionPayload(:final label) =>
        throw SettingsSyncPreparationException('$label 的导入内容无效'),
    };
  }

  Set<SettingsTransferGroup> _resolveGroups(Set<SettingsSyncGroupId> groupIds) {
    final available = {
      for (final descriptor in coordinator.groups)
        descriptor.wireKey: descriptor.group,
    };
    return {
      for (final id in groupIds)
        available[id.value] ??
            (throw const SettingsSyncPreparationException('同步分组无效')),
    };
  }
}
