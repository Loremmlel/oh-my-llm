import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

/// 应用内置字体族名，与 `pubspec.yaml` 声明保持一致。
const String appSansFontFamily = 'Noto Sans SC';
const String appSerifFontFamily = 'Noto Serif SC';

/// 代码块与行内代码回退链：中文按设计约定回退至无衬线体。
const List<String> appMonospaceFontFallback = [appSansFontFamily, 'monospace'];

/// 衬线体默认回退链（兜底，未显式注入 [AppTypography] 时使用）。
const List<String> _defaultSerifFallback = [
  'Noto Serif CJK SC',
  'Noto Serif CJK TC',
  'Source Han Serif SC',
  'Source Han Serif TC',
  'Noto Serif',
  'serif',
  appSansFontFamily,
];

/// 按平台返回衬线体回退链。
///
/// 内置黑体与宋体共用同一份 8105 规范汉字子集；先命中系统/用户安装的完整衬线体
/// 才能避免繁体与生僻字突兀掉回黑体，最后仍保留内置黑体处理少量子集差异。
List<String> appSerifFontFallback(TargetPlatform platform) {
  return switch (platform) {
    TargetPlatform.windows => const [
      'Noto Serif CJK SC',
      'Noto Serif CJK TC',
      'Source Han Serif SC',
      'Source Han Serif TC',
      'SimSun',
      'NSimSun',
      'PMingLiU',
      'SimSun-ExtB',
      'SimSun-ExtG',
      'Times New Roman',
      'serif',
      appSansFontFamily,
    ],
    TargetPlatform.android => _defaultSerifFallback,
    _ => _defaultSerifFallback,
  };
}

/// 将基准字重按偏移量平移并限制在 100–900。
///
/// 不使用 `TextStyle.apply(fontWeightDelta: ...)`，因为其内部仍按 100 离散步进，
/// 无法驱动可变字体的 50 步进字重（如 450 / 550）。
FontWeight shiftFontWeight(FontWeight? base, int delta) {
  final resolved = base ?? FontWeight.w400;
  if (delta == 0) return resolved;
  return FontWeight((resolved.value + delta).clamp(100, 900));
}

/// 承载独立于 UI `TextTheme` 的阅读字号、全局字重偏移与衬线回退链。
@immutable
class AppTypography extends ThemeExtension<AppTypography> {
  const AppTypography({
    this.bodyFontSize = 14,
    this.fontWeightDelta = 0,
    this.serifFallback = _defaultSerifFallback,
  });

  /// 阅读正文字号基数（12–24，默认 14）。
  final double bodyFontSize;

  /// 全局字重偏移量（相对 `FontWeight.w400`，默认 0）。
  final int fontWeightDelta;

  /// 当前平台的衬线体回退链。
  final List<String> serifFallback;

  /// 阅读区主段落字号（在基数上 +2，默认 16）。
  double get readingFontSize => bodyFontSize + 2;

  /// 推理折叠面板等次级阅读字号（默认 15）。
  double get secondaryReadingFontSize => readingFontSize - 1;

  /// 按当前全局偏移量平移指定基准字重。
  FontWeight weight([FontWeight base = FontWeight.w400]) =>
      shiftFontWeight(base, fontWeightDelta);

  @override
  AppTypography copyWith({
    double? bodyFontSize,
    int? fontWeightDelta,
    List<String>? serifFallback,
  }) => AppTypography(
    bodyFontSize: bodyFontSize ?? this.bodyFontSize,
    fontWeightDelta: fontWeightDelta ?? this.fontWeightDelta,
    serifFallback: serifFallback ?? this.serifFallback,
  );

  @override
  AppTypography lerp(covariant AppTypography? other, double t) {
    if (other == null) return this;
    return AppTypography(
      bodyFontSize:
          lerpDouble(bodyFontSize, other.bodyFontSize, t) ?? bodyFontSize,
      fontWeightDelta:
          lerpDouble(
            fontWeightDelta.toDouble(),
            other.fontWeightDelta.toDouble(),
            t,
          )?.round() ??
          fontWeightDelta,
      serifFallback: t < 0.5 ? serifFallback : other.serifFallback,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppTypography &&
        other.bodyFontSize == bodyFontSize &&
        other.fontWeightDelta == fontWeightDelta &&
        listEquals(other.serifFallback, serifFallback);
  }

  @override
  int get hashCode =>
      Object.hash(bodyFontSize, fontWeightDelta, Object.hashAll(serifFallback));
}

extension AppTypographyTheme on ThemeData {
  AppTypography get appTypography =>
      extension<AppTypography>() ??
      AppTypography(serifFallback: appSerifFontFallback(platform));
}

/// 在保留系统（含非线性）[TextScaler] 曲线的前提下叠加应用内缩放倍率。
@immutable
final class MultipliedTextScaler extends TextScaler {
  const MultipliedTextScaler(this.parent, this.factor) : assert(factor > 0);

  final TextScaler parent;
  final double factor;

  @override
  double scale(double fontSize) {
    assert(fontSize >= 0);
    assert(fontSize.isFinite);
    return parent.scale(fontSize) * factor;
  }

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => parent.scale(1) * factor;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MultipliedTextScaler &&
        other.parent == parent &&
        other.factor == factor;
  }

  @override
  int get hashCode => Object.hash(parent, factor);

  @override
  String toString() => 'multiplied($parent * ${factor}x)';
}

/// 向阅读子树广播独立于 `ThemeData` 的正文字号基数，
/// 避免调整正文字号时触发全应用 `Theme.of(context)` 重建。
class ReadingFontSizeScope extends InheritedWidget {
  const ReadingFontSizeScope({
    required this.bodyFontSize,
    required super.child,
    super.key,
  });

  final double bodyFontSize;

  static double bodyOf(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<ReadingFontSizeScope>();
    return scope?.bodyFontSize ?? Theme.of(context).appTypography.bodyFontSize;
  }

  static double readingOf(BuildContext context) => bodyOf(context) + 2;

  static double secondaryOf(BuildContext context) => bodyOf(context) + 1;

  @override
  bool updateShouldNotify(ReadingFontSizeScope oldWidget) =>
      bodyFontSize != oldWidget.bodyFontSize;
}

/// 保存未叠加应用内 UI 缩放前的系统 [TextScaler]，供 [ReadingTextScope] 还原。
class SystemTextScalerScope extends InheritedWidget {
  const SystemTextScalerScope({
    required this.systemTextScaler,
    required super.child,
    super.key,
  });

  final TextScaler systemTextScaler;

  static TextScaler? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<SystemTextScalerScope>()
      ?.systemTextScaler;

  @override
  bool updateShouldNotify(SystemTextScalerScope oldWidget) =>
      systemTextScaler != oldWidget.systemTextScaler;
}

/// 让阅读子树仅遵循系统字号缩放，不受应用内界面缩放倍率影响。
class ReadingTextScope extends StatelessWidget {
  const ReadingTextScope({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final systemScaler = SystemTextScalerScope.maybeOf(context);
    if (systemScaler == null) return child;
    if (MediaQuery.textScalerOf(context) == systemScaler) return child;
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: systemScaler),
      child: child,
    );
  }
}
