import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/composition/cross_feature_bindings.dart';
import 'package:oh_my_llm/core/http/http_client_provider.dart';
import 'package:oh_my_llm/core/logging/app_network_logger_provider.dart';
import 'package:oh_my_llm/core/logging/network_logger.dart';
import 'package:oh_my_llm/core/persistence/app_database.dart';
import 'package:oh_my_llm/core/persistence/app_database_provider.dart';
import 'package:oh_my_llm/core/persistence/shared_preferences_provider.dart';
import 'package:oh_my_llm/core/widgets/notification_bubble/notification_bubble_stack.dart';
import 'package:oh_my_llm/features/sync/application/ports/sync_pairing_repository.dart';
import 'package:oh_my_llm/features/sync/data/security/secure_sync_pairing_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 挂载测试应用并推进首帧。由调用方传入的数据库仍由调用方关闭。
Future<AppDatabase> pumpTestApp(
  WidgetTester tester, {
  Widget? child,
  required SharedPreferences preferences,
  AppDatabase? database,
  Size viewportSize = const Size(1440, 1200),
  List<Override> extraOverrides = const [],
  GoRouter? router,
}) async {
  assert((child == null) != (router == null));
  final db = database ?? AppDatabase.inMemory();
  if (database == null) addTearDown(db.close);
  tester.view.physicalSize = viewportSize;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  Widget withNotifications(BuildContext context, Widget? content) =>
      Stack(children: [content!, const NotificationBubbleStack()]);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        sharedPreferencesProvider.overrideWithValue(preferences),
        appNetworkLoggerProvider.overrideWithValue(const NoopNetworkLogger()),
        customHeadersMapProvider.overrideWith((ref) => const {}),
        syncSecureStoreProvider.overrideWith(
          (ref) => InMemorySyncSecureStore(),
        ),
        ...appCompositionOverrides(),
        ...extraOverrides,
      ],
      child: router == null
          ? MaterialApp(home: child, builder: withNotifications)
          : MaterialApp.router(
              routerConfig: router,
              builder: withNotifications,
            ),
    ),
  );
  await tester.pump();
  return db;
}
