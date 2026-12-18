import 'package:equatable/equatable.dart';

/// 字体与显示全局设置（阅读正文字号、界面缩放与基础字重）。
class FontSizeSettings extends Equatable {
  const FontSizeSettings({
    this.bodyFontSize = defaultBodyFontSize,
    this.uiFontScale = defaultUiFontScale,
    this.baseFontWeight = defaultBaseFontWeight,
  });

  static const double defaultBodyFontSize = 14;
  static const double minBodyFontSize = 12;
  static const double maxBodyFontSize = 24;
  static const int bodyFontSizeDivisions = 12;

  static const double defaultUiFontScale = 1.0;
  static const double minUiFontScale = 0.8;
  static const double maxUiFontScale = 1.4;
  static const int uiFontScaleDivisions = 12;

  static const int defaultBaseFontWeight = 400;
  static const int minBaseFontWeight = 300;
  static const int maxBaseFontWeight = 600;
  static const int baseFontWeightStep = 50;
  static const int baseFontWeightDivisions = 6;

  /// 阅读正文字号基数，范围 12–24，默认 14（阅读正文在此基础上 +2 为 16）。
  final double bodyFontSize;

  /// 界面文字缩放倍率，范围 0.8–1.4，默认 1.0（独立于阅读区，叠加系统缩放）。
  final double uiFontScale;

  /// 全局基础字重，范围 300–600（步进 50），默认 400（常规）。
  final int baseFontWeight;

  /// 相对默认常规字重（400）的偏移量。
  int get fontWeightDelta => baseFontWeight - defaultBaseFontWeight;

  /// 是否全部为默认配置。
  bool get isDefault => this == const FontSizeSettings();

  FontSizeSettings copyWith({
    double? bodyFontSize,
    double? uiFontScale,
    int? baseFontWeight,
  }) {
    return FontSizeSettings(
      bodyFontSize: bodyFontSize ?? this.bodyFontSize,
      uiFontScale: uiFontScale ?? this.uiFontScale,
      baseFontWeight: baseFontWeight ?? this.baseFontWeight,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'bodyFontSize': bodyFontSize,
      'uiFontScale': uiFontScale,
      'baseFontWeight': baseFontWeight,
    };
  }

  factory FontSizeSettings.fromJson(Map<String, dynamic> json) {
    return FontSizeSettings(
      bodyFontSize: _parseBodyFontSize(json['bodyFontSize']),
      uiFontScale: _parseUiFontScale(json['uiFontScale']),
      baseFontWeight: _parseBaseFontWeight(json['baseFontWeight']),
    );
  }

  static double _parseBodyFontSize(Object? raw) {
    if (raw is! num || !raw.isFinite) return defaultBodyFontSize;
    return raw.toDouble().clamp(minBodyFontSize, maxBodyFontSize);
  }

  static double _parseUiFontScale(Object? raw) {
    if (raw is! num || !raw.isFinite) return defaultUiFontScale;
    final clamped = raw.toDouble().clamp(minUiFontScale, maxUiFontScale);
    return (clamped * 100).round() / 100;
  }

  static int _parseBaseFontWeight(Object? raw) {
    if (raw is! num || !raw.isFinite) return defaultBaseFontWeight;
    final clamped = raw.round().clamp(minBaseFontWeight, maxBaseFontWeight);
    final stepIndex = ((clamped - minBaseFontWeight) / baseFontWeightStep)
        .round();
    return minBaseFontWeight + stepIndex * baseFontWeightStep;
  }

  @override
  List<Object?> get props => [bodyFontSize, uiFontScale, baseFontWeight];
}
