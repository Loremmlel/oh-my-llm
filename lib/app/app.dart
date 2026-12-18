import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/composition/chat_generation_notification_coordinator.dart';
import 'package:oh_my_llm/app/platform/windows_navigation_input_adapter.dart';
import 'package:oh_my_llm/app/router/app_router.dart';
import 'package:oh_my_llm/app/theme/app_theme.dart';
import 'package:oh_my_llm/core/constants/app_constants.dart';
import 'package:oh_my_llm/core/http/http_client_provider.dart';
import 'package:oh_my_llm/core/theme/app_typography.dart';
import 'package:oh_my_llm/core/widgets/notification_bubble/notification_bubble_stack.dart';
import 'package:oh_my_llm/features/settings/application/preferences/font_size_settings_controller.dart';
import 'package:oh_my_llm/features/settings/application/preferences/motion_settings_controller.dart';

typedef _AppThemeKey = ({
  int baseFontWeight,
  bool reduceMotion,
  TargetPlatform platform,
});
typedef _AppThemePair = ({ThemeData light, ThemeData dark});

/// 按基础字重、动效开关与平台缓存主题对，避免界面缩放或正文字号变更时重复构建 `ThemeData`。
final _appThemePairProvider = Provider.autoDispose
    .family<_AppThemePair, _AppThemeKey>(
      (ref, key) => (
        light: AppTheme.lightTheme(
          baseFontWeight: key.baseFontWeight,
          platform: key.platform,
          reduceMotion: key.reduceMotion,
        ),
        dark: AppTheme.darkTheme(
          baseFontWeight: key.baseFontWeight,
          platform: key.platform,
          reduceMotion: key.reduceMotion,
        ),
      ),
    );

/// 应用根组件，负责接入路由与全局主题。
///
/// 这样可以让启动层保持轻薄，把导航和主题配置集中到各自的 provider
/// 和主题类里，后续维护时更容易定位。
class OhMyLlmApp extends ConsumerWidget {
  const OhMyLlmApp({super.key});

  /// 构建顶层 MaterialApp，并交由路由配置管理页面切换。
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 在应用根层 watch，确保 customHeadersSyncProvider 在冷启动后立即可用，
    // 不依赖用户是否访问过设置页。
    ref.watch(customHeadersSyncProvider);

    // 在应用根层 eager watch 生成通知协调器：生命周期不依赖 ChatScreen 是否
    // 挂载，ChatScreen 未挂载时发起的 generation 也会驱动前台服务通知。
    ref.watch(chatGenerationNotificationCoordinatorProvider);

    final baseFontWeight = ref.watch(
      fontSizeSettingsProvider.select((s) => s.baseFontWeight),
    );
    final localReduceMotion = ref.watch(reduceMotionProvider);
    final reduceMotion =
        localReduceMotion || MediaQuery.disableAnimationsOf(context);
    final platform = defaultTargetPlatform;
    final themes = ref.watch(
      _appThemePairProvider((
        baseFontWeight: baseFontWeight,
        reduceMotion: reduceMotion,
        platform: platform,
      )),
    );

    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: AppIdentity.displayName,
      debugShowCheckedModeBanner: false,
      theme: themes.light,
      darkTheme: themes.dark,
      // 跳过 AnimatedTheme 的 200ms 整树 lerp，避免字重切换时逐帧重建保活页并击穿 CJK 可变字体缓存。
      themeAnimationDuration: Duration.zero,
      themeAnimationStyle: AnimationStyle.noAnimation,
      themeMode: ThemeMode.system,
      routerConfig: router,
      builder: (context, child) {
        final content = _AppDisplayScope(
          reduceMotion: reduceMotion,
          child: child!,
        );
        // 仅 Windows 宿主把鼠标后退侧键与 browserBack 翻译成 dispatcher 的
        // 返回请求；其余平台沿用系统返回通道，不新增键盘/指针适配。
        if (platform != TargetPlatform.windows) {
          return content;
        }
        return WindowsNavigationInputAdapter(
          // defaultValue 传 false：Router 尚未注册回调时视为未消费。
          onBackRequested: () =>
              router.backButtonDispatcher.invokeCallback(Future.value(false)),
          child: content,
        );
      },
    );
  }
}

/// 隔离界面缩放与阅读字号的订阅，避免两者变更时触发 `MaterialApp` 与 `ThemeData` 重建。
class _AppDisplayScope extends ConsumerWidget {
  const _AppDisplayScope({required this.reduceMotion, required this.child});

  final bool reduceMotion;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uiFontScale = ref.watch(
      fontSizeSettingsProvider.select((s) => s.uiFontScale),
    );
    final media = MediaQuery.of(context);
    final systemTextScaler = media.textScaler;
    final uiTextScaler = uiFontScale == 1.0
        ? systemTextScaler
        : MultipliedTextScaler(systemTextScaler, uiFontScale);
    return SystemTextScalerScope(
      systemTextScaler: systemTextScaler,
      child: MediaQuery(
        data: media.copyWith(
          disableAnimations: reduceMotion,
          textScaler: uiTextScaler,
        ),
        // flutter_smooth_markdown 0.10 的选择手柄与浮层仍使用旧版 SDK Material，
        // 必须在 Navigator/Overlay 之上桥接旧版主题与本地化。
        // ignore: deprecated_member_use
        child: MaterialUiCompatibilityBridge(
          child: _ReadingFontSizeBridge(
            child: Stack(children: [child, const NotificationBubbleStack()]),
          ),
        ),
      ),
    );
  }
}

class _ReadingFontSizeBridge extends ConsumerWidget {
  const _ReadingFontSizeBridge({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bodyFontSize = ref.watch(
      fontSizeSettingsProvider.select((s) => s.bodyFontSize),
    );
    return ReadingFontSizeScope(bodyFontSize: bodyFontSize, child: child);
  }
}
