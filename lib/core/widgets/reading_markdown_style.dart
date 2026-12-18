// flutter_smooth_markdown 0.10 仍使用旧版 SDK Material 的 InkWell 与选区控件。
// ignore: deprecated_member_use
import 'package:flutter/material.dart'
    as legacy
    show Material, MaterialLocalizations, MaterialType;
import 'package:flutter/services.dart';
import 'package:flutter_smooth_markdown/flutter_smooth_markdown.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/theme/app_typography.dart';

/// 阅读区域单独使用宋体，避免表单和输入框继承长文排版。
MarkdownStyleSheet readingMarkdownStyle(ThemeData theme, {double? fontSize}) {
  final typography = theme.appTypography;
  final readingSize = fontSize ?? typography.readingFontSize;
  final scale = readingSize / 16.0;
  final readingBody = (theme.textTheme.bodyMedium ?? const TextStyle())
      .copyWith(
        fontFamily: appSerifFontFamily,
        fontFamilyFallback: typography.serifFallback,
        fontSize: readingSize,
        fontWeight: typography.weight(FontWeight.w400),
        height: 1.85,
      );
  final base = MarkdownStyleSheet.fromBrightness(
    theme.brightness,
    baseStyle: readingBody,
  );
  final codeSize = (readingSize * 0.875).clamp(11.0, 28.0);
  final kbdSize = (readingSize * 0.8125).clamp(10.0, 26.0);
  final headingBase = readingBody.copyWith(height: 1.35);
  return base.copyWith(
    textStyle: readingBody,
    paragraphStyle: readingBody,
    h1Style: headingBase.copyWith(
      fontSize: 24 * scale,
      fontWeight: typography.weight(FontWeight.w400),
    ),
    h2Style: headingBase.copyWith(
      fontSize: 22 * scale,
      fontWeight: typography.weight(FontWeight.w600),
    ),
    h3Style: headingBase.copyWith(
      fontSize: 18 * scale,
      fontWeight: typography.weight(FontWeight.w600),
      height: 1.4,
    ),
    h4Style: headingBase.copyWith(
      fontSize: 17 * scale,
      fontWeight: typography.weight(FontWeight.w600),
      height: 1.45,
    ),
    h5Style: headingBase.copyWith(
      fontSize: 16 * scale,
      fontWeight: typography.weight(FontWeight.w600),
      height: 1.45,
    ),
    h6Style: headingBase.copyWith(
      fontSize: 16 * scale,
      fontWeight: typography.weight(FontWeight.w600),
      color: theme.colorScheme.onSurfaceVariant,
      height: 1.45,
    ),
    // 不写死 fontSize，让标题或引用内的加粗继承所在块字号，并随基础字重同步偏移。
    boldStyle: TextStyle(
      fontWeight: typography.weight(FontWeight.bold),
      color: theme.brightness == Brightness.dark ? base.boldStyle?.color : null,
    ),
    tableHeaderStyle: readingBody.copyWith(
      fontWeight: typography.weight(FontWeight.bold),
      color: base.tableHeaderStyle?.color,
      height: 1.5,
    ),
    codeBlockStyle: base.codeBlockStyle?.copyWith(
      fontFamily: 'monospace',
      fontFamilyFallback: appMonospaceFontFallback,
      fontSize: codeSize,
      height: 1.5,
    ),
    inlineCodeStyle: base.inlineCodeStyle?.copyWith(
      fontFamily: 'monospace',
      fontFamilyFallback: appMonospaceFontFallback,
      fontSize: codeSize,
      height: 1.4,
    ),
    kbdStyle: base.kbdStyle?.copyWith(
      fontFamily: 'monospace',
      fontFamilyFallback: appMonospaceFontFallback,
      fontSize: kbdSize,
      height: 1.3,
    ),
  );
}

/// 使用 `material_ui` 构建 Markdown 选择菜单，避免挂到顶层 Overlay 时依赖旧版
/// SDK 的 `MaterialLocalizations`，并保留过滤非文本占位行的复制行为。
Widget readingMarkdownContextMenuBuilder(
  BuildContext context,
  SmoothSelectionRegionState selectableRegionState, {
  VoidCallback? onSelectAll,
}) {
  return AdaptiveTextSelectionToolbar.buttonItems(
    anchors: selectableRegionState.contextMenuAnchors,
    buttonItems: selectableRegionState.contextMenuButtonItems
        .map((item) {
          if (item.type == ContextMenuButtonType.selectAll &&
              onSelectAll != null) {
            return item.copyWith(onPressed: onSelectAll);
          }
          if (item.type == ContextMenuButtonType.copy) {
            final originalOnPressed = item.onPressed;
            return ContextMenuButtonItem(
              label: item.label,
              type: ContextMenuButtonType.copy,
              onPressed: () {
                originalOnPressed?.call();
                _scheduleMarkdownClipboardFilter();
              },
            );
          }
          return item;
        })
        .toList(growable: false),
  );
}

void _scheduleMarkdownClipboardFilter() {
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null) return;
    final filtered = text
        .split('\n')
        .where((line) => !RegExp(r'^\u00A0+$').hasMatch(line))
        .join('\n');
    if (filtered != text) {
      await Clipboard.setData(ClipboardData(text: filtered));
    }
  });
}

/// 为 Markdown 折叠块提供旧版墨水层；脱离应用根桥接时按需补齐旧版主题与本地化。
/// 上游改用 material_ui 后删掉此包装；Markdown 折叠块与长按选择用例覆盖这条路径。
class ReadingMarkdownMaterial extends StatelessWidget {
  const ReadingMarkdownMaterial({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final material = legacy.Material(
      type: legacy.MaterialType.transparency,
      child: child,
    );
    final hasLegacyLocalizations =
        Localizations.of<legacy.MaterialLocalizations>(
          context,
          legacy.MaterialLocalizations,
        ) !=
        null;
    if (hasLegacyLocalizations) {
      return ReadingTextScope(child: material);
    }
    return ReadingTextScope(
      // ignore: deprecated_member_use
      child: MaterialUiCompatibilityBridge(child: material),
    );
  }
}

class ReadingMarkdownView extends StatelessWidget {
  const ReadingMarkdownView({required this.content, this.fontSize, super.key});
  final String content;
  final double? fontSize;
  @override
  Widget build(BuildContext context) => ReadingMarkdownMaterial(
    child: SmoothMarkdown(
      data: content,
      selectable: true,
      contextMenuBuilder: readingMarkdownContextMenuBuilder,
      styleSheet: readingMarkdownStyle(
        Theme.of(context),
        fontSize: fontSize ?? ReadingFontSizeScope.readingOf(context),
      ),
    ),
  );
}
