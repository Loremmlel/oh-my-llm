import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_llm/features/settings/application/transfer/settings_transfer_coordinator.dart';
import 'package:oh_my_llm/features/settings/application/transfer/settings_transfer_section.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_import_batch.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_document.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_preparation.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_types.dart';

void main() {
  test('未知或未请求的 section 在解码和写入前被拒绝', () {
    final setting = _FakeIntSetting(key: 'knownValue');
    final coordinator = _coordinator([setting.section]);

    expect(
      coordinator.prepareDocument(_document({'unknownValue': 1})),
      isA<SettingsImportUnknownSection>(),
    );
    expect(
      coordinator.prepareDocument(
        _document({'knownValue': 2}),
        allowedGroups: {SettingsTransferGroup.providers},
      ),
      isA<SettingsImportSectionOutsideAllowedGroups>(),
    );
    expect(setting.decodeCount, 0);
    expect(setting.writeCount, 0);
  });

  group('SettingsImportBatch 执行', () {
    test('本地替换值变化但最终 fingerprint 相同时继续执行', () async {
      final setting = _FakeIntSetting(key: 'replaceValue');
      final ready = _coordinator([
        setting.section,
      ]).prepareDocument(_document({'replaceValue': 3})) as SettingsImportReady;
      setting.value = 2;

      expect(
        await ready.batch.execute(confirmedSensitive: true),
        isA<SettingsImportSuccess>(),
      );
      expect(setting.value, 3);
      expect(setting.writeCount, 1);
    });

    test('两个独立批次同时执行时 writer 临界区不重叠', () async {
      final firstEntered = Completer<void>();
      final releaseFirst = Completer<void>();
      final secondEntered = Completer<void>();
      var activeWriters = 0;
      var maximumActiveWriters = 0;
      var writeCall = 0;
      final setting = _FakeIntSetting(key: 'serializedValue');
      setting.writeAction = (value) async {
        writeCall += 1;
        activeWriters += 1;
        maximumActiveWriters = activeWriters > maximumActiveWriters
            ? activeWriters
            : maximumActiveWriters;
        if (writeCall == 1) {
          firstEntered.complete();
          await releaseFirst.future;
        } else {
          secondEntered.complete();
        }
        setting.value = value;
        activeWriters -= 1;
      };
      final coordinator = _coordinator([setting.section]);
      final first = coordinator.prepareDocument(
        _document({'serializedValue': 2}),
      ) as SettingsImportReady;
      final second = coordinator.prepareDocument(
        _document({'serializedValue': 3}),
      ) as SettingsImportReady;

      final firstExecution = first.batch.execute(confirmedSensitive: true);
      await firstEntered.future;
      final secondExecution = second.batch.execute(confirmedSensitive: true);
      expect(secondEntered.isCompleted, isFalse);
      releaseFirst.complete();
      await firstExecution;
      await secondExecution;

      expect(secondEntered.isCompleted, isTrue);
      expect(maximumActiveWriters, 1);
      expect(setting.value, 3);
    });

    test('第一项失败返回 failure 且不执行后续项', () async {
      final failed = _FakeIntSetting(
        key: 'failedValue',
        writeAction: (_) async => throw StateError('secret-write-detail'),
      );
      final notAttempted = _FakeIntSetting(key: 'notAttemptedValue', order: 1);
      final ready =
          _coordinator([notAttempted.section, failed.section]).prepareDocument(
            _document({'notAttemptedValue': 2, 'failedValue': 2}),
          ) as SettingsImportReady;

      final failure = await ready.batch.execute(
        confirmedSensitive: true,
      ) as SettingsImportFailure;

      expect(failure.failedLabel, failed.label);
      expect(failure.safeReason, '写入未完成，请检查本地存储后重试');
      expect(failure.safeReason, isNot(contains('secret-write-detail')));
      expect(failed.writeCount, 1);
      expect(notAttempted.writeCount, 0);
    });

    test('中途失败返回部分成功、失败项和未执行项摘要', () async {
      final completed = _FakeIntSetting(key: 'completedValue');
      final failed = _FakeIntSetting(
        key: 'failedValue',
        order: 1,
        writeAction: (_) async => throw StateError('secret-write-detail'),
      );
      final notAttempted = _FakeIntSetting(key: 'notAttemptedValue', order: 2);
      final coordinator = _coordinator([
        notAttempted.section,
        failed.section,
        completed.section,
      ]);
      final document = _document({
        'notAttemptedValue': 2,
        'failedValue': 2,
        'completedValue': 2,
      });
      final ready =
          coordinator.prepareDocument(document) as SettingsImportReady;

      final partial = await ready.batch.execute(
        confirmedSensitive: true,
      ) as SettingsImportPartialFailure;

      expect(partial.completed.map((item) => item.key), ['completedValue']);
      expect(partial.failedLabel, failed.label);
      expect(partial.notAttempted.map((item) => item.key), [
        'notAttemptedValue',
      ]);
      expect(notAttempted.writeCount, 0);

      failed.writeAction = null;
      final retry =
          coordinator.prepareDocument(document) as SettingsImportReady;
      expect(retry.batch.summaryItems.map((item) => item.key), [
        'failedValue',
        'notAttemptedValue',
      ]);
      expect(
        await retry.batch.execute(confirmedSensitive: true),
        isA<SettingsImportSuccess>(),
      );
      expect(completed.writeCount, 1);
      expect(failed.writeCount, 2);
      expect(notAttempted.writeCount, 1);
      expect(failed.value, 2);
    });
  });
}

SettingsTransferCoordinator _coordinator(
  Iterable<SettingsTransferSection> sections,
) => SettingsTransferCoordinator(sections: sections);

SettingsTransferDocument _document(Map<String, int> sections) =>
    SettingsTransferDocument(
      sections: sections.map((key, value) => MapEntry(key, {'value': value})),
    );

final class _FakeIntSetting {
  _FakeIntSetting({required String key, int order = 0, this.writeAction}) {
    section = SettingsTransferSection.replacing<int>(
      key: key,
      group: SettingsTransferGroup.other,
      label: label,
      order: order,
      sensitivity: SettingsTransferSensitivity.standard,
      readLocal: () => value,
      write: (next) async {
        writeCount++;
        final action = writeAction;
        if (action != null) {
          await action(next);
        } else {
          value = next;
        }
      },
      encode: (next) => {'value': next},
      decode: (payload) {
        decodeCount++;
        return payload['value'] as int;
      },
    );
  }

  late final SettingsTransferSection section;
  int value = 1;
  final String label = '整数设置';
  int decodeCount = 0;
  int writeCount = 0;
  Future<void> Function(int value)? writeAction;
}
