import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_import_batch.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_types.dart';
import 'package:oh_my_llm/features/sync/application/sync_client_controller.dart';
import 'package:oh_my_llm/features/sync/presentation/widgets/sync_import_confirm_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../features/sync/application/sync_test_fakes.dart';
import '../../../helpers/test_harness.dart';
import 'sync_workspace_screen_test_helpers.dart';

/// 导入动作挂在 [gate] 上的 SyncClientController 替身：
/// 测试先确认 busy 窗口，再通过 gate 结束导入，精确控制 busy 时长。
class _GateSyncClientController extends SyncClientController {
  _GateSyncClientController(this.gate);

  final Completer<SettingsImportExecutionResult> gate;

  @override
  SyncClientState build() => connectedSyncState();

  @override
  Future<SettingsImportExecutionResult> executePreparedImport({
    required bool confirmedSensitive,
  }) => gate.future;
}

class _PreparedSyncClientController extends SyncClientController {
  _PreparedSyncClientController(this.preparedImport);

  final SettingsImportBatch preparedImport;

  @override
  SyncClientState build() => SyncClientState(
    phase: SyncPhase.received,
    preparedImport: preparedImport,
  );
}

void registerSyncScreenImportDialogTests() {
  group('SyncImportConfirmDialog', () {
    late SharedPreferences preferences;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      preferences = await SharedPreferences.getInstance();
    });

    SettingsImportBatch buildTestData() => ScriptedSettingsImportBatch(
      summaryItems: const [
        SettingsTransferSummaryItem(
          key: 'LLM 服务商',
          label: 'LLM 服务商',
          action: SettingsTransferSummaryAction.add,
          count: 1,
        ),
        SettingsTransferSummaryItem(
          key: '记忆总结提示词',
          label: '记忆总结提示词',
          action: SettingsTransferSummaryAction.add,
          count: 1,
        ),
      ],
      containsSensitive: true,
    );

    testWidgets('导入中 Back 不能关闭对话框，失败恢复后可关闭', (tester) async {
      // 导入动作挂在 gate 上：先确认 busy 窗口（导入中 + 取消禁用），
      // 再通过 completeError 让导入失败恢复 busy 状态，精确控制时长。
      final gate = Completer<SettingsImportExecutionResult>();
      await pumpTestApp(
        tester,
        preferences: preferences,
        extraOverrides: [
          syncClientControllerProvider.overrideWith(
            () => _GateSyncClientController(gate),
          ),
        ],
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => SyncImportConfirmDialog(
                preparedImport: buildTestData(),
                sourceDeviceName: 'TestPC',
              ),
            ),
            child: const Text('打开对话框'),
          ),
        ),
      );
      await tester.tap(find.text('打开对话框'));
      await tester.pumpAndSettle();

      // 测试数据含服务商 API Key，先勾选敏感凭据确认，导入按钮才可用。
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tester.tap(find.text('导入'));
      // _isImporting 置 true 是同步状态，单帧渲染即可
      await tester.pump();

      expect(find.text('导入中...'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pump();
      expect(find.text('确认同步配置'), findsOneWidget);

      // busy 期间 system Back 不能关闭对话框（PopScope canPop=false）。
      await tester.binding.handlePopRoute();
      // 等退场动画收敛：若路由真的在退场，动画结束后对话框必然消失，
      // 单帧 pump 只会停在退场中途、树里仍有对话框，无法区分二者。
      await tester.pumpAndSettle();
      expect(find.text('确认同步配置'), findsOneWidget);

      // 导入失败后 busy 恢复为 false，Back 可以关闭。
      gate.completeError(StateError('写入失败'));
      // completeError 的错误沿 await 链以微任务传播，需收敛帧后恢复态才可见。
      await tester.pumpAndSettle();
      expect(find.text('导入未完成，请重试'), findsOneWidget);
      expect(find.text('导入中...'), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('确认同步配置'), findsNothing);
    });

    testWidgets('预处理导入对话框把敏感确认传给控制器', (tester) async {
      final prepared = ScriptedSettingsImportBatch(
        summaryItems: const [
          SettingsTransferSummaryItem(
            key: '测试设置',
            label: '测试设置',
            action: SettingsTransferSummaryAction.replace,
          ),
        ],
        containsSensitive: true,
      );

      await pumpTestApp(
        tester,
        preferences: preferences,
        extraOverrides: [
          syncClientControllerProvider.overrideWith(
            () => _PreparedSyncClientController(prepared),
          ),
        ],
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => SyncImportConfirmDialog(
                preparedImport: prepared,
                sourceDeviceName: 'TestPC',
              ),
            ),
            child: const Text('打开对话框'),
          ),
        ),
      );
      await tester.tap(find.text('打开对话框'));
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(prepared.requestedSensitiveConfirmation, isNull);
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(prepared.requestedSensitiveConfirmation, isTrue);
      expect(find.text('确认同步配置'), findsNothing);
    });

    testWidgets('短屏同步导入摘要可触摸滚动且取消始终可达', (tester) async {
      final prepared = ScriptedSettingsImportBatch(
        summaryItems: const [
          SettingsTransferSummaryItem(
            key: 'LLM 服务商',
            label: 'LLM 服务商',
            action: SettingsTransferSummaryAction.add,
            count: 1,
          ),
          SettingsTransferSummaryItem(
            key: '模板提示词',
            label: '模板提示词',
            action: SettingsTransferSummaryAction.add,
            count: 1,
          ),
          SettingsTransferSummaryItem(
            key: '预设提示词',
            label: '预设提示词',
            action: SettingsTransferSummaryAction.add,
            count: 1,
          ),
          SettingsTransferSummaryItem(
            key: '记忆总结提示词',
            label: '记忆总结提示词',
            action: SettingsTransferSummaryAction.add,
            count: 1,
          ),
          SettingsTransferSummaryItem(
            key: '固定顺序提示词',
            label: '固定顺序提示词',
            action: SettingsTransferSummaryAction.add,
            count: 1,
          ),
          SettingsTransferSummaryItem(
            key: '输出正则处理',
            label: '输出正则处理',
            action: SettingsTransferSummaryAction.add,
            count: 1,
          ),
        ],
        containsSensitive: true,
      );
      await pumpTestApp(
        tester,
        preferences: preferences,
        viewportSize: const Size(390, 480),
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (_) => SyncImportConfirmDialog(preparedImport: prepared),
            ),
            child: const Text('打开导入'),
          ),
        ),
      );
      await tester.tap(find.text('打开导入'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.drag(find.text('包含敏感凭据'), const Offset(0, -250));
      await tester.pumpAndSettle();
      expect(find.text('输出正则处理').hitTestable(), findsOneWidget);
      expect(find.text('取消').hitTestable(), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('确认同步配置'), findsNothing);
    });
  });
}
