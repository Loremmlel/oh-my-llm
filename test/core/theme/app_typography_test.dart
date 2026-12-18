import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/theme/app_theme.dart';
import 'package:oh_my_llm/core/persistence/shared_preferences_provider.dart';
import 'package:oh_my_llm/core/theme/app_typography.dart';
import 'package:oh_my_llm/core/widgets/reading_markdown_style.dart';
import 'package:oh_my_llm/features/settings/application/preferences/font_size_settings_controller.dart';
import 'package:oh_my_llm/features/settings/domain/models/preferences/font_size_settings.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/tabs/other_settings_tab.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('AppTheme 将阅读字号与 UI TextTheme 解耦，并按基础字重相对偏移且封顶 900', () {
    final normal = AppTheme.lightTheme(
      bodyFontSize: 20,
      platform: TargetPlatform.windows,
    );
    expect(normal.textTheme.bodyMedium?.fontSize, 14);
    expect(normal.appTypography.bodyFontSize, 20);
    expect(normal.appTypography.readingFontSize, 22);

    final heavier = AppTheme.lightTheme(
      baseFontWeight: 550,
      platform: TargetPlatform.windows,
    );
    expect(heavier.textTheme.bodyMedium?.fontWeight, const FontWeight(550));
    expect(heavier.textTheme.labelLarge?.fontWeight, const FontWeight(650));
    expect(heavier.textTheme.titleMedium?.fontWeight, const FontWeight(750));
    expect(
      heavier.appTypography.weight(FontWeight.bold),
      const FontWeight(850),
    );
    expect(
      heavier.dialogTheme.titleTextStyle?.fontWeight,
      const FontWeight(750),
    );
    expect(heavier.tabBarTheme.labelStyle?.fontWeight, const FontWeight(750));

    final maxWeight = AppTheme.lightTheme(
      baseFontWeight: 600,
      platform: TargetPlatform.windows,
    );
    expect(
      maxWeight.appTypography.weight(FontWeight.bold),
      const FontWeight(900),
    );
    expect(
      maxWeight.appTypography.weight(FontWeight.w800),
      const FontWeight(900),
    );

    final lighter = AppTheme.lightTheme(
      baseFontWeight: 300,
      platform: TargetPlatform.windows,
    );
    expect(lighter.textTheme.bodyMedium?.fontWeight, const FontWeight(300));
    expect(
      lighter.appTypography.weight(FontWeight.bold),
      const FontWeight(600),
    );
  });

  test('衬线回退链在系统衬线体之后才兜底到内置黑体', () {
    final windowsFallback = appSerifFontFallback(TargetPlatform.windows);
    expect(
      windowsFallback.indexOf('SimSun'),
      lessThan(windowsFallback.indexOf(appSansFontFamily)),
    );
    expect(windowsFallback.last, appSansFontFamily);

    final androidFallback = appSerifFontFallback(TargetPlatform.android);
    expect(
      androidFallback.indexOf('serif'),
      lessThan(androidFallback.indexOf(appSansFontFamily)),
    );
    expect(androidFallback.last, appSansFontFamily);
  });

  test('readingMarkdownStyle 同步缩放各级标题与加粗，代码回退保持无衬线优先', () {
    final theme = AppTheme.lightTheme(
      bodyFontSize: 18,
      baseFontWeight: 500,
      platform: TargetPlatform.windows,
    );
    final sheet = readingMarkdownStyle(theme);
    expect(sheet.paragraphStyle?.fontSize, 20);
    expect(sheet.paragraphStyle?.fontWeight, const FontWeight(500));
    expect(
      sheet.paragraphStyle?.fontFamilyFallback,
      theme.appTypography.serifFallback,
    );
    expect(sheet.boldStyle?.fontSize, isNull);
    expect(sheet.boldStyle?.fontWeight, const FontWeight(800));
    expect(sheet.tableHeaderStyle?.fontWeight, const FontWeight(800));
    expect(sheet.codeBlockStyle?.fontFamilyFallback, appMonospaceFontFallback);
    expect(sheet.inlineCodeStyle?.fontFamilyFallback, appMonospaceFontFallback);

    final headings = [
      sheet.h1Style!.fontSize!,
      sheet.h2Style!.fontSize!,
      sheet.h3Style!.fontSize!,
      sheet.h4Style!.fontSize!,
      sheet.h5Style!.fontSize!,
      sheet.h6Style!.fontSize!,
    ];
    for (var i = 0; i < headings.length - 1; i++) {
      expect(headings[i], greaterThanOrEqualTo(headings[i + 1]));
    }
  });

  testWidgets('MultipliedTextScaler 叠加系统缩放，ReadingTextScope 保持仅随系统缩放', (
    tester,
  ) async {
    const systemScaler = TextScaler.linear(1.25);
    TextScaler? observedUi;
    TextScaler? observedReading;

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: systemScaler),
        child: SystemTextScalerScope(
          systemTextScaler: systemScaler,
          child: const MediaQuery(
            data: MediaQueryData(
              textScaler: MultipliedTextScaler(systemScaler, 1.2),
            ),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: _ScalerProbe(),
            ),
          ),
        ),
      ),
    );

    observedUi = MediaQuery.textScalerOf(tester.element(find.text('ui')));
    observedReading = MediaQuery.textScalerOf(
      tester.element(find.text('reading')),
    );
    expect(observedUi.scale(14), closeTo(21.0, 1e-6));
    expect(observedReading.scale(14), closeTo(17.5, 1e-6));
  });

  testWidgets('ReadingFontSizeScope 仅重建阅读订阅者，缺省时回退到 AppTypography', (
    tester,
  ) async {
    final notifier = ValueNotifier<double>(14);
    addTearDown(notifier.dispose);
    final theme = AppTheme.lightTheme(
      bodyFontSize: 18,
      platform: TargetPlatform.windows,
    );
    var uiBuilds = 0;
    var readingBuilds = 0;
    double? scopedSize;
    double? fallbackSize;

    await tester.pumpWidget(
      Theme(
        data: theme,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              Builder(
                builder: (context) {
                  fallbackSize = ReadingFontSizeScope.readingOf(context);
                  return const SizedBox();
                },
              ),
              ValueListenableBuilder<double>(
                valueListenable: notifier,
                builder: (context, size, child) =>
                    ReadingFontSizeScope(bodyFontSize: size, child: child!),
                child: Column(
                  children: [
                    Builder(
                      builder: (context) {
                        Theme.of(context);
                        uiBuilds++;
                        return const SizedBox();
                      },
                    ),
                    Builder(
                      builder: (context) {
                        scopedSize = ReadingFontSizeScope.readingOf(context);
                        readingBuilds++;
                        return const SizedBox();
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    expect(fallbackSize, 20);
    expect(scopedSize, 16);
    expect(uiBuilds, 1);
    expect(readingBuilds, 1);

    notifier.value = 22;
    await tester.pump();
    expect(scopedSize, 24);
    expect(uiBuilds, 1);
    expect(readingBuilds, 2);
  });

  testWidgets('拖动显示滑块期间仅更新局部预览，松手后才提交全局状态', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.lightTheme(platform: TargetPlatform.windows),
          home: const Scaffold(body: OtherSettingsTab()),
        ),
      ),
    );

    final sliderFinder = find.byKey(
      const ValueKey('display-body-font-size-slider'),
    );
    final rect = tester.getRect(sliderFinder);
    final start = Offset(rect.left + rect.width * 0.2, rect.center.dy);
    final gesture = await tester.startGesture(start);
    await tester.pump();
    await gesture.moveTo(Offset(rect.right - 8, rect.center.dy));
    await tester.pump();

    expect(container.read(fontSizeSettingsProvider), const FontSizeSettings());
    expect(find.text('24'), findsOneWidget);
    final previewTitle = tester.widget<Text>(find.text('阅读标题'));
    expect(previewTitle.style?.fontSize, closeTo(20 * (26 / 16), 1e-6));

    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      container.read(fontSizeSettingsProvider),
      const FontSizeSettings(bodyFontSize: 24),
    );
  });
}

class _ScalerProbe extends StatelessWidget {
  const _ScalerProbe();

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        Text('ui'),
        ReadingTextScope(child: Text('reading')),
      ],
    );
  }
}
