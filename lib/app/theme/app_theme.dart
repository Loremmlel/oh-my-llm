import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/theme/app_page_transitions.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/theme/app_typography.dart';
import 'package:oh_my_llm/core/theme/app_ui_colors.dart';

final class AppTheme {
  const AppTheme._();

  /// 按 brightness 生成 M3 默认 textTheme，确保 light/dark 各自拿到正确的文字颜色。
  /// 同时注入 fontFamily，使所有 TextStyle 默认携带思源黑体（外层 ThemeData.fontFamily 不会向显式 textTheme 内部回退）。
  static TextTheme _m3TextTheme(Brightness brightness) {
    final text = ThemeData(
      brightness: brightness,
      useMaterial3: true,
      fontFamily: appSansFontFamily,
    ).textTheme;
    // 部分默认层级没有 letterSpacing，不能通过 apply 的乘法归零。
    TextStyle? zeroSpacing(TextStyle? style) =>
        style?.copyWith(letterSpacing: 0);
    return text.copyWith(
      displayLarge: zeroSpacing(text.displayLarge),
      displayMedium: zeroSpacing(text.displayMedium),
      displaySmall: zeroSpacing(text.displaySmall),
      headlineLarge: zeroSpacing(text.headlineLarge),
      headlineMedium: zeroSpacing(text.headlineMedium),
      headlineSmall: zeroSpacing(text.headlineSmall),
      titleLarge: zeroSpacing(text.titleLarge),
      titleMedium: zeroSpacing(text.titleMedium),
      titleSmall: zeroSpacing(text.titleSmall),
      bodyLarge: zeroSpacing(text.bodyLarge),
      bodyMedium: zeroSpacing(text.bodyMedium),
      bodySmall: zeroSpacing(text.bodySmall),
      labelLarge: zeroSpacing(text.labelLarge),
      labelMedium: zeroSpacing(text.labelMedium),
      labelSmall: zeroSpacing(text.labelSmall),
    );
  }

  static TextTheme _shiftTextThemeWeight(TextTheme text, int delta) {
    if (delta == 0) return text;
    // ThemeData.textTheme 在 localize 前不含字重几何默认值，
    // 需用 M3 2021 几何字重兜底，避免 labelLarge/Medium/Small 从 w500 退回 w400。
    const geometry = Typography.englishLike2021;
    TextStyle? shift(TextStyle? style, TextStyle? fallback) => style?.copyWith(
      fontWeight: shiftFontWeight(
        style.fontWeight ?? fallback?.fontWeight,
        delta,
      ),
    );
    return text.copyWith(
      displayLarge: shift(text.displayLarge, geometry.displayLarge),
      displayMedium: shift(text.displayMedium, geometry.displayMedium),
      displaySmall: shift(text.displaySmall, geometry.displaySmall),
      headlineLarge: shift(text.headlineLarge, geometry.headlineLarge),
      headlineMedium: shift(text.headlineMedium, geometry.headlineMedium),
      headlineSmall: shift(text.headlineSmall, geometry.headlineSmall),
      titleLarge: shift(text.titleLarge, geometry.titleLarge),
      titleMedium: shift(text.titleMedium, geometry.titleMedium),
      titleSmall: shift(text.titleSmall, geometry.titleSmall),
      bodyLarge: shift(text.bodyLarge, geometry.bodyLarge),
      bodyMedium: shift(text.bodyMedium, geometry.bodyMedium),
      bodySmall: shift(text.bodySmall, geometry.bodySmall),
      labelLarge: shift(text.labelLarge, geometry.labelLarge),
      labelMedium: shift(text.labelMedium, geometry.labelMedium),
      labelSmall: shift(text.labelSmall, geometry.labelSmall),
    );
  }

  static ThemeData lightTheme({
    double bodyFontSize = 14,
    int baseFontWeight = 400,
    TargetPlatform? platform,
    bool reduceMotion = false,
  }) => _buildTheme(
    Brightness.light,
    bodyFontSize: bodyFontSize,
    baseFontWeight: baseFontWeight,
    platform: platform ?? defaultTargetPlatform,
    reduceMotion: reduceMotion,
  );

  static ThemeData darkTheme({
    double bodyFontSize = 14,
    int baseFontWeight = 400,
    TargetPlatform? platform,
    bool reduceMotion = false,
  }) => _buildTheme(
    Brightness.dark,
    bodyFontSize: bodyFontSize,
    baseFontWeight: baseFontWeight,
    platform: platform ?? defaultTargetPlatform,
    reduceMotion: reduceMotion,
  );

  static ThemeData _buildTheme(
    Brightness brightness, {
    required double bodyFontSize,
    required int baseFontWeight,
    required TargetPlatform platform,
    required bool reduceMotion,
  }) {
    final ripple = platform == TargetPlatform.android && !reduceMotion;
    final baseColor = brightness == Brightness.light
        ? const Color(0xFF2F5D46)
        : const Color(0xFFAACBB4);
    final isLight = brightness == Brightness.light;
    final surface = isLight ? const Color(0xFFFEFDF9) : const Color(0xFF242923);
    final canvas = isLight ? const Color(0xFFF8F7F2) : const Color(0xFF191D19);
    final ink = isLight ? const Color(0xFF292923) : const Color(0xFFE8E9DF);
    final muted = isLight ? const Color(0xFF706E64) : const Color(0xFFB4B7AA);
    final selection = isLight
        ? const Color(0xFFEDEBE3)
        : const Color(0xFF343A32);
    final userInput = isLight
        ? const Color(0xFFF0F2E9)
        : const Color(0xFF2C382E);
    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: baseColor,
          brightness: brightness,
        ).copyWith(
          primary: baseColor,
          onPrimary: isLight ? Colors.white : const Color(0xFF183523),
          primaryContainer: userInput,
          onPrimaryContainer: ink,
          secondary: muted,
          onSecondary: surface,
          secondaryContainer: selection,
          onSecondaryContainer: ink,
          tertiary: muted,
          onTertiary: surface,
          tertiaryContainer: selection,
          onTertiaryContainer: ink,
          onSurface: ink,
          onSurfaceVariant: muted,
          inverseSurface: isLight
              ? const Color(0xFF30312B)
              : const Color(0xFFE8E9DF),
          onInverseSurface: isLight ? surface : canvas,
          inversePrimary: isLight
              ? const Color(0xFFAACBB4)
              : const Color(0xFF2F5D46),
          surfaceTint: Colors.transparent,
          surface: surface,
          surfaceContainerLowest: surface,
          surfaceContainerLow: canvas,
          surfaceContainer: isLight
              ? const Color(0xFFF1EFE7)
              : const Color(0xFF2B322B),
          surfaceContainerHigh: isLight
              ? const Color(0xFFEAE7DD)
              : const Color(0xFF343A32),
          surfaceContainerHighest: isLight
              ? const Color(0xFFE1DDD2)
              : const Color(0xFF40463C),
          outline: isLight ? const Color(0xFF969184) : const Color(0xFF858B7D),
          outlineVariant: isLight
              ? const Color(0xFFDAD6CA)
              : const Color(0xFF4B5548),
        );
    final controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadii.sm),
    );

    // 界面 TextTheme 保持稳定的 M3 字号层级（整体缩放由根层 TextScaler 驱动），
    // 阅读字号与字重偏移通过 AppTypography 传递。
    final fontWeightDelta = baseFontWeight - 400;
    final serifFallback = appSerifFontFallback(platform);
    final defaultTextTheme = _m3TextTheme(brightness);
    final textTheme = _shiftTextThemeWeight(
      defaultTextTheme.copyWith(
        headlineSmall: defaultTextTheme.headlineSmall?.copyWith(
          fontFamily: appSerifFontFamily,
          fontFamilyFallback: serifFallback,
        ),
        titleLarge: defaultTextTheme.titleLarge?.copyWith(
          fontFamily: appSerifFontFamily,
          fontFamilyFallback: serifFallback,
          fontWeight: FontWeight.w600,
        ),
        titleMedium: defaultTextTheme.titleMedium?.copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
        titleSmall: defaultTextTheme.titleSmall?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: defaultTextTheme.bodyLarge?.copyWith(fontSize: 16),
        bodyMedium: defaultTextTheme.bodyMedium?.copyWith(fontSize: 14),
        bodySmall: defaultTextTheme.bodySmall?.copyWith(fontSize: 12),
      ),
      fontWeightDelta,
    );

    return ThemeData(
      useMaterial3: true,
      platform: platform,
      brightness: brightness,
      colorScheme: colorScheme,
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          ...const PageTransitionsTheme().builders,
          TargetPlatform.android: const PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.windows: reduceMotion
              ? const AppDesktopPageTransitionsBuilder(reduceMotion: true)
              : const AppDesktopPageTransitionsBuilder(reduceMotion: false),
        },
      ),
      extensions: [
        AppUiColors(
          selection: selection,
          userInput: userInput,
          warning: isLight ? const Color(0xFF94651B) : const Color(0xFFE2BE79),
        ),
        AppTypography(
          bodyFontSize: bodyFontSize,
          fontWeightDelta: fontWeightDelta,
          serifFallback: serifFallback,
        ),
      ],
      splashFactory: ripple ? InkRipple.splashFactory : NoSplash.splashFactory,
      splashColor: ripple ? ink.withValues(alpha: 0.06) : null,
      highlightColor: ripple ? ink.withValues(alpha: 0.03) : null,
      fontFamily: appSansFontFamily,
      textTheme: textTheme,
      scaffoldBackgroundColor: canvas,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        backgroundColor: Colors.transparent,
        foregroundColor: colorScheme.onSurface,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: brightness == Brightness.light
            ? SystemUiOverlayStyle.dark.copyWith(
                statusBarColor: Colors.transparent,
              )
            : SystemUiOverlayStyle.light.copyWith(
                statusBarColor: Colors.transparent,
              ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.md),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.sm,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.sm),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.sm),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.sm),
          borderSide: BorderSide(color: colorScheme.primary),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(shape: controlShape),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: controlShape,
          foregroundColor: ink,
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(shape: controlShape, foregroundColor: ink),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: muted,
          iconSize: 20,
          shape: controlShape,
        ),
      ),
      switchTheme: SwitchThemeData(
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? baseColor
              : colorScheme.surfaceContainerHighest,
        ),
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled) ? muted : surface,
        ),
        materialTapTargetSize: MaterialTapTargetSize.padded,
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
        side: BorderSide(color: colorScheme.outline, width: 1),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(controlShape),
          side: WidgetStatePropertyAll(
            BorderSide(color: colorScheme.outlineVariant),
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? muted.withValues(alpha: 0.5)
                : ink,
          ),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? surface
                : colorScheme.surfaceContainer,
          ),
          textStyle: WidgetStateProperty.resolveWith(
            (states) => textTheme.labelLarge?.copyWith(
              fontWeight: shiftFontWeight(
                states.contains(WidgetState.selected)
                    ? FontWeight.w600
                    : FontWeight.w400,
                fontWeightDelta,
              ),
            ),
          ),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: ink,
        unselectedLabelColor: muted,
        labelStyle: textTheme.labelLarge?.copyWith(
          fontWeight: shiftFontWeight(FontWeight.w600, fontWeightDelta),
        ),
        unselectedLabelStyle: textTheme.labelLarge,
        indicatorColor: baseColor,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: Colors.transparent,
        indicator: UnderlineTabIndicator(
          borderSide: BorderSide(color: baseColor, width: 2),
        ),
      ),
      listTileTheme: ListTileThemeData(
        selectedColor: ink,
        selectedTileColor: selection,
        iconColor: muted,
        shape: controlShape,
      ),
      expansionTileTheme: ExpansionTileThemeData(
        expansionAnimationStyle: reduceMotion
            ? AnimationStyle.noAnimation
            : const AnimationStyle(
                duration: AppAnimations.panelTransition,
                curve: AppAnimations.emphasizedCurve,
                reverseCurve: AppAnimations.emphasizedCurve,
              ),
        shape: const Border(),
        collapsedShape: const Border(),
        textColor: ink,
        collapsedTextColor: ink,
        iconColor: muted,
        collapsedIconColor: muted,
      ),
      chipTheme: ChipThemeData(
        elevation: 0,
        pressElevation: 0,
        backgroundColor: canvas,
        selectedColor: selection,
        secondarySelectedColor: selection,
        surfaceTintColor: Colors.transparent,
        side: BorderSide(color: colorScheme.outlineVariant),
        shape: controlShape,
        labelStyle: textTheme.labelMedium?.copyWith(color: ink),
        secondaryLabelStyle: textTheme.labelMedium?.copyWith(color: ink),
      ),
      navigationBarTheme: NavigationBarThemeData(
        elevation: 0,
        backgroundColor: canvas,
        surfaceTintColor: Colors.transparent,
        indicatorColor: selection,
        indicatorShape: controlShape,
        iconTheme: WidgetStatePropertyAll(IconThemeData(color: ink, size: 22)),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => textTheme.labelSmall?.copyWith(
            color: ink,
            fontWeight: shiftFontWeight(
              states.contains(WidgetState.selected)
                  ? FontWeight.w600
                  : FontWeight.w400,
              fontWeightDelta,
            ),
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: colorScheme.surfaceContainer,
        elevation: 0,
        indicatorColor: selection,
        indicatorShape: controlShape,
        selectedIconTheme: IconThemeData(color: ink, size: 22),
        unselectedIconTheme: IconThemeData(color: muted, size: 22),
        selectedLabelTextStyle: textTheme.labelSmall?.copyWith(
          color: ink,
          fontWeight: shiftFontWeight(FontWeight.w600, fontWeightDelta),
        ),
        unselectedLabelTextStyle: textTheme.labelSmall?.copyWith(color: muted),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 2,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
        activeTrackColor: baseColor,
        inactiveTrackColor: colorScheme.outlineVariant,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => muted.withValues(
            alpha:
                states.contains(WidgetState.hovered) ||
                    states.contains(WidgetState.dragged)
                ? 0.7
                : 0.4,
          ),
        ),
        radius: const Radius.circular(AppRadii.sm),
        thickness: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.hovered) ? 6 : 4,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        backgroundColor: surface,
        foregroundColor: ink,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.md),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: colorScheme.inverseSurface,
          borderRadius: BorderRadius.circular(AppRadii.tag),
        ),
        textStyle: textTheme.bodySmall?.copyWith(
          color: colorScheme.onInverseSurface,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        elevation: 0,
        modalElevation: 0,
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppRadii.dialog),
          ),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      drawerTheme: DrawerThemeData(
        elevation: 0,
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: Border(right: BorderSide(color: colorScheme.outlineVariant)),
        endShape: Border(left: BorderSide(color: colorScheme.outlineVariant)),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          elevation: const WidgetStatePropertyAll(0),
          backgroundColor: WidgetStatePropertyAll(surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(controlShape),
          side: WidgetStatePropertyAll(
            BorderSide(color: colorScheme.outlineVariant),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        elevation: 0,
        titleTextStyle: defaultTextTheme.titleLarge?.copyWith(
          fontSize: 20,
          fontWeight: shiftFontWeight(FontWeight.w600, fontWeightDelta),
          color: ink,
        ),
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.dialog),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        elevation: 0,
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: controlShape.copyWith(
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: colorScheme.inverseSurface,
        contentTextStyle: TextStyle(color: colorScheme.onInverseSurface),
      ),
    );
  }
}
