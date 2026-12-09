import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/app.dart';
import 'package:oh_my_llm/app/composition/chat_generation_foreground_service_bindings.dart';
import 'package:oh_my_llm/app/composition/cross_feature_bindings.dart';
import 'package:oh_my_llm/app/platform/chat_generation_terminal_notification.dart';
import 'package:oh_my_llm/app/theme/app_theme.dart';
import 'package:oh_my_llm/core/constants/app_identity.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/http/custom_headers_provider.dart';
import 'package:oh_my_llm/core/logging/app_network_logger.dart';
import 'package:oh_my_llm/core/logging/app_network_logger_provider.dart';
import 'package:oh_my_llm/core/logging/network_logger.dart';
import 'package:oh_my_llm/core/persistence/app_database.dart';
import 'package:oh_my_llm/core/persistence/app_database_provider.dart';
import 'package:oh_my_llm/core/persistence/shared_preferences_provider.dart';
import 'package:oh_my_llm/core/widgets/app_empty_state.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_generation_foreground_service.dart';
import 'package:oh_my_llm/features/settings/application/preferences/custom_headers_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

/// Windows 窗口 runtime 初始化器：仅在 Windows 平台生产 bootstrap 调用一次。
typedef WindowsWindowInitializer = Future<void> Function();

/// 加载 Windows 窗口运行时；测试注入 no-op 以避免调用原生窗口 API。
Future<void> initializeWindowsVideoWindowRuntime() async {
  WindowManager.instance.getCurrent();
}

/// 应用启动入口：初始化持久化层，最后启动 Flutter 应用。
///
/// [sharedPreferences]、[database]、[networkLogger]、[windowsWindowInitializer]、
/// [hostPlatform] 仅供测试注入；生产代码传 `null`，由函数内部通过对应
/// `.open()` / `.getInstance()` / `.create()` 获取实例。
///
/// 当传入 [database] 时，[networkLogger] 不会自动按 database 路径创建日志文件，
/// 而是直接使用传入的实例。[database] 与 [networkLogger] 通常成对传入或成对为 null；
/// [sharedPreferences] 可独立注入。测试可用 [hostPlatform] 显式指定平台（避免修改
/// 全局平台状态），并用 [windowsWindowInitializer] 注入 no-op window runtime。
Future<void> bootstrap({
  SharedPreferences? sharedPreferences,
  AppDatabase? database,
  NetworkLogger? networkLogger,
  WindowsWindowInitializer? windowsWindowInitializer,
  TargetPlatform? hostPlatform,
}) async {
  WidgetsFlutterBinding.ensureInitialized();

  AppDatabase? appDatabase;
  NetworkLogger? logger;
  try {
    final effectivePlatform = hostPlatform ?? defaultTargetPlatform;
    if (effectivePlatform == TargetPlatform.windows) {
      await (windowsWindowInitializer ?? initializeWindowsVideoWindowRuntime)();
    }

    final preferences =
        sharedPreferences ?? await SharedPreferences.getInstance();
    appDatabase = database ?? await AppDatabase.open();
    logger =
        networkLogger ??
        await AppNetworkLogger.create(
          directoryPath: File(appDatabase.path).parent.path,
        );
    await logger.onAppLaunch();

    runApp(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          appDatabaseProvider.overrideWithValue(appDatabase),
          appNetworkLoggerProvider.overrideWithValue(logger),
          // 将 feature 层的 CustomHeadersConfig 映射为 core 层所需的 Map。
          customHeadersMapProvider.overrideWith(
            (ref) => ref.watch(customHeadersProvider).toHeaderMap(),
          ),
          chatGenerationTerminalNotificationSenderProvider.overrideWithValue(
            createChatGenerationTerminalNotificationSender(
              platform: effectivePlatform,
            ),
          ),
          chatGenerationForegroundServiceProvider.overrideWith((ref) {
            final service = createChatGenerationForegroundService(
              platform: effectivePlatform,
            );
            ref.onDispose(service.dispose);
            return service;
          }),
          ...appCompositionOverrides(hostPlatform: effectivePlatform),
        ],
        child: const OhMyLlmApp(),
      ),
    );
  } catch (error, stackTrace) {
    try {
      await logger?.drain();
    } catch (cleanupError, cleanupStackTrace) {
      debugPrint('启动失败后排空网络日志失败：$cleanupError');
      debugPrintStack(stackTrace: cleanupStackTrace);
    }
    try {
      appDatabase?.close();
    } catch (cleanupError, cleanupStackTrace) {
      debugPrint('启动失败后关闭数据库失败：$cleanupError');
      debugPrintStack(stackTrace: cleanupStackTrace);
    }
    debugPrint('应用启动失败：${error.runtimeType}');
    debugPrintStack(stackTrace: stackTrace);
    runApp(_StartupFailureApp(error: error));
  }
}

/// 启动初始化未完成时提供可见、可复制的错误，避免窗口永远停在首帧前。
class _StartupFailureApp extends StatelessWidget {
  const _StartupFailureApp({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppIdentity.displayName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme(),
      darkTheme: AppTheme.darkTheme(),
      themeMode: ThemeMode.system,
      home: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppContentWidths.readable,
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: AppEmptyState(
                  icon: Icons.error_outline,
                  title: '应用启动失败',
                  description: '应用未完成初始化。请关闭此窗口，根据下方错误详情处理后重试。',
                  action: SelectableText(
                    error.toString(),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
