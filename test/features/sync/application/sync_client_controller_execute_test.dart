import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_import_batch.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_types.dart';
import 'package:oh_my_llm/features/sync/application/ports/settings_sync_facade.dart';
import 'package:oh_my_llm/features/sync/application/sync_client_controller.dart';

import 'sync_test_fakes.dart';

/// 测试用子类：覆盖 build() 以注入预置的 prepared import。
class _SeededSyncClientController extends SyncClientController {
  _SeededSyncClientController(this._seed);

  final SyncClientState _seed;

  @override
  SyncClientState build() => _seed;
}

void main() {
  ProviderContainer buildContainer({
    required SyncClientState seed,
    required FakeSettingsSyncFacade facade,
  }) {
    final container = ProviderContainer(
      overrides: [
        settingsSyncFacadeProvider.overrideWithValue(facade),
        syncClientControllerProvider.overrideWith(
          () => _SeededSyncClientController(seed),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('执行会把导入时敏感确认独立转发给 prepared import', () async {
    final prepared = ScriptedSettingsImportBatch(
      containsSensitive: true,
      executeResult: const SettingsImportSensitiveConfirmationRequired(),
    );
    final facade = FakeSettingsSyncFacade()..preparedImport = prepared;
    final container = buildContainer(
      facade: facade,
      seed: SyncClientState(
        phase: SyncPhase.received,
        preparedImport: prepared,
      ),
    );

    final result = await container
        .read(syncClientControllerProvider.notifier)
        .executePreparedImport(confirmedSensitive: false);

    expect(result, isA<SettingsImportSensitiveConfirmationRequired>());
    expect(prepared.requestedSensitiveConfirmation, isFalse);
    expect(
      container.read(syncClientControllerProvider).phase,
      SyncPhase.received,
    );
  });

  test('成功执行后进入 imported', () async {
    final prepared = ScriptedSettingsImportBatch();
    final facade = FakeSettingsSyncFacade()..preparedImport = prepared;
    final container = buildContainer(
      facade: facade,
      seed: SyncClientState(
        phase: SyncPhase.received,
        preparedImport: prepared,
      ),
    );

    final result = await container
        .read(syncClientControllerProvider.notifier)
        .executePreparedImport(confirmedSensitive: true);

    expect(result, isA<SettingsImportSuccess>());
    expect(
      container.read(syncClientControllerProvider).phase,
      SyncPhase.imported,
    );
  });

  test('stale 结果替换 prepared import 并保持 received', () async {
    final refreshed = ScriptedSettingsImportBatch(
      summaryItems: const [
        SettingsTransferSummaryItem(
          key: '刷新项',
          label: '刷新项',
          action: SettingsTransferSummaryAction.replace,
        ),
      ],
    );
    final prepared = ScriptedSettingsImportBatch(
      executeResult: SettingsImportStalePreview(refreshed),
    );
    final facade = FakeSettingsSyncFacade()..preparedImport = prepared;
    final container = buildContainer(
      facade: facade,
      seed: SyncClientState(
        phase: SyncPhase.received,
        preparedImport: prepared,
      ),
    );

    final result = await container
        .read(syncClientControllerProvider.notifier)
        .executePreparedImport(confirmedSensitive: true);

    expect(result, isA<SettingsImportStalePreview>());
    expect(
      container.read(syncClientControllerProvider).preparedImport,
      same(refreshed),
    );
    expect(
      container.read(syncClientControllerProvider).phase,
      SyncPhase.received,
    );
  });

  test('partial failure 返回安全结果并保留 prepared import 供界面处理', () async {
    final prepared = ScriptedSettingsImportBatch(
      executeResult: const SettingsImportPartialFailure(
        completed: [
          SettingsTransferSummaryItem(
            key: '已完成',
            label: '已完成',
            action: SettingsTransferSummaryAction.replace,
          ),
        ],
        failedLabel: '失败项',
        notAttempted: [
          SettingsTransferSummaryItem(
            key: '未执行',
            label: '未执行',
            action: SettingsTransferSummaryAction.add,
            count: 1,
          ),
        ],
        safeReason: '写入未完成，请检查本地存储后重试',
      ),
    );
    final facade = FakeSettingsSyncFacade()..preparedImport = prepared;
    final container = buildContainer(
      facade: facade,
      seed: SyncClientState(
        phase: SyncPhase.received,
        preparedImport: prepared,
      ),
    );

    final result = await container
        .read(syncClientControllerProvider.notifier)
        .executePreparedImport(confirmedSensitive: true);

    expect(result, isA<SettingsImportPartialFailure>());
    expect(
      container.read(syncClientControllerProvider).phase,
      SyncPhase.received,
    );
    expect(
      container.read(syncClientControllerProvider).preparedImport,
      same(prepared),
    );
  });
}
