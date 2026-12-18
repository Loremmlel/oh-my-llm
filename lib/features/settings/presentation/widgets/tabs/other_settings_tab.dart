import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/theme/app_typography.dart';
import 'package:oh_my_llm/core/widgets/app_entrance_transition.dart';
import 'package:oh_my_llm/core/widgets/app_field_group.dart';
import 'package:oh_my_llm/core/widgets/app_inline_notice.dart';
import 'package:oh_my_llm/core/widgets/app_text_field.dart';
import 'package:oh_my_llm/core/widgets/settings_section_card.dart';
import 'package:oh_my_llm/features/settings/application/preferences/auto_retry_settings_controller.dart';
import 'package:oh_my_llm/features/settings/application/preferences/font_size_settings_controller.dart';
import 'package:oh_my_llm/features/settings/application/preferences/motion_settings_controller.dart';
import 'package:oh_my_llm/features/settings/application/preferences/trailing_directive_settings_controller.dart';
import 'package:oh_my_llm/features/settings/domain/models/preferences/auto_retry_settings.dart';
import 'package:oh_my_llm/features/settings/domain/models/preferences/font_size_settings.dart';

/// 开关项的统一形状：hover 高亮带圆角。
/// contentPadding 保持 EdgeInsets.zero，让 title 与上方
/// SegmentedButton / 数字输入框的左基线对齐。
const _switchTileShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(AppRadii.md)),
);

/// 其它设置标签页，包含自动重试等杂项配置。
class OtherSettingsTab extends ConsumerWidget {
  const OtherSettingsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(autoRetrySettingsProvider);
    final trailingSettings = ref.watch(trailingDirectiveSettingsProvider);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const _DisplayTypographySection(),
        const SizedBox(height: 16),
        SettingsSectionCard(
          title: '自动重试',
          maxWidth: AppContentWidths.readable,
          description:
              '当请求失败时自动重试的间隔与次数控制。'
              '每分钟窗口：每分钟在前 n 秒内随机一个毫秒发起重试；'
              '固定间隔：每 n 秒 + 随机 1000ms 抖动发起重试。'
              '最大次数设为 0 表示不限。\n\n'
              '异常 finish_reason 重试：当模型返回的 finish_reason 不是 stop 或 tool_calls 时自动重试。\n\n'
              '超时自动重试：当服务器在指定时间内没有响应时自动断开并重试。',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SegmentedButton<RetryMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment<RetryMode>(
                    value: RetryMode.perMinuteWindow,
                    label: Text('每分钟窗口'),
                  ),
                  ButtonSegment<RetryMode>(
                    value: RetryMode.fixedInterval,
                    label: Text('固定间隔'),
                  ),
                ],
                selected: {settings.retryMode},
                onSelectionChanged: (selected) => ref
                    .read(autoRetrySettingsProvider.notifier)
                    .save(settings.copyWith(retryMode: selected.first)),
              ),
              const SizedBox(height: 16),
              AppFieldGroup(
                fieldWidth: 240,
                children: [
                  _AutoRetryNumberField(
                    key: const ValueKey('auto-retry-max-jitter-field'),
                    label: settings.retryMode == RetryMode.fixedInterval
                        ? '重试间隔（秒）'
                        : '最大重试间隔（秒）',
                    value: settings.maxJitterSeconds,
                    min: 0,
                    max: 60,
                    onChanged: (value) => ref
                        .read(autoRetrySettingsProvider.notifier)
                        .save(settings.copyWith(maxJitterSeconds: value)),
                  ),
                  _AutoRetryNumberField(
                    key: const ValueKey('auto-retry-max-count-field'),
                    label: '最大重试次数（0 不限）',
                    value: settings.maxRetryCount,
                    min: 0,
                    max: 100,
                    onChanged: (value) => ref
                        .read(autoRetrySettingsProvider.notifier)
                        .save(settings.copyWith(maxRetryCount: value)),
                  ),
                ],
              ),
              const Divider(height: 24),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                shape: _switchTileShape,
                title: const Text('异常 finish_reason 重试'),
                value: settings.retryOnAbnormalFinishReason,
                onChanged: (value) => ref
                    .read(autoRetrySettingsProvider.notifier)
                    .save(
                      settings.copyWith(retryOnAbnormalFinishReason: value),
                    ),
              ),
              const Divider(height: 1),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                shape: _switchTileShape,
                title: const Text('超时自动重试'),
                value: settings.retryOnTimeout,
                onChanged: (value) => ref
                    .read(autoRetrySettingsProvider.notifier)
                    .save(settings.copyWith(retryOnTimeout: value)),
              ),
              AppAnimatedSize(
                child: settings.retryOnTimeout
                    ? Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: _AutoRetryNumberField(
                          key: const ValueKey(
                            'auto-retry-timeout-seconds-field',
                          ),
                          label: '超时时间（秒）',
                          value: settings.timeoutSeconds,
                          min: 1,
                          max: 300,
                          onChanged: (value) => ref
                              .read(autoRetrySettingsProvider.notifier)
                              .save(settings.copyWith(timeoutSeconds: value)),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SettingsSectionCard(
          title: '末尾指令',
          maxWidth: AppContentWidths.readable,
          description:
              '在对话页开启「末尾指令」开关后，输入框内容将作为倒数第二条用户消息，这里配置的内容将作为最后一条用户消息发送（仅用于当次请求，不写入聊天记录）。\n\n'
              '普通模式：按「已有上下文 → 用户输入 → 末尾指令」顺序组装；若有预设后置条目，末尾指令放在其前面。\n\n'
              '轮替模式：在用户输入后拼接过渡提示「请输出"明白"，具体指令我接下来会给你。」，并插入助手消息「明白」，再发送末尾指令，以提高不同协议的兼容性。',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _TrailingDirectiveContentField(
                content: trailingSettings.content,
                onChanged: (value) => ref
                    .read(trailingDirectiveSettingsProvider.notifier)
                    .updateContent(value),
              ),
              const Divider(height: 24),
              SwitchListTile(
                key: const ValueKey('trailing-directive-alternating-switch'),
                contentPadding: EdgeInsets.zero,
                shape: _switchTileShape,
                title: const Text('轮替模式'),
                value: trailingSettings.alternatingMode,
                onChanged: (value) => ref
                    .read(trailingDirectiveSettingsProvider.notifier)
                    .setAlternatingMode(value),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

String _fontWeightLabel(int weight) {
  final name = switch (weight) {
    <= 300 => '较细',
    <= 350 => '偏细',
    <= 400 => '标准',
    <= 450 => '适中',
    <= 500 => '偏粗',
    <= 550 => '较粗',
    _ => '粗',
  };
  return '$name（$weight）';
}

class _DisplaySliderRow extends StatelessWidget {
  const _DisplaySliderRow({
    required this.sliderKey,
    required this.title,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final Key sliderKey;
  final String title;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(title)),
            const SizedBox(width: AppSpacing.sm),
            Text(valueText, style: theme.textTheme.titleMedium),
          ],
        ),
        Slider(
          key: sliderKey,
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          label: valueText,
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
        ),
      ],
    );
  }
}

class _DisplayTypographySection extends ConsumerStatefulWidget {
  const _DisplayTypographySection();

  @override
  ConsumerState<_DisplayTypographySection> createState() =>
      _DisplayTypographySectionState();
}

class _DisplayTypographySectionState
    extends ConsumerState<_DisplayTypographySection> {
  FontSizeSettings? _draft;
  int _commitGeneration = 0;
  bool _saveFailed = false;

  void _updateDraft(FontSizeSettings next) {
    if (_draft == next) return;
    _commitGeneration++;
    setState(() => _draft = next);
  }

  void _commit(FontSizeSettings next) {
    unawaited(_save(next));
  }

  Future<void> _save(FontSizeSettings next) async {
    final saved = ref.read(fontSizeSettingsProvider);
    if (next == saved) {
      if (_draft != null || _saveFailed) {
        setState(() {
          _draft = null;
          _saveFailed = false;
        });
      }
      return;
    }
    // 保留 _draft 直到异步落盘发布新 state（或失败回退），避免松手瞬间滑块回弹一帧。
    final generation = ++_commitGeneration;
    setState(() {
      _draft = next;
      _saveFailed = false;
    });
    var failed = false;
    try {
      await ref.read(fontSizeSettingsProvider.notifier).save(next);
    } catch (_) {
      failed = true;
    }
    if (mounted && _commitGeneration == generation) {
      setState(() {
        _draft = null;
        _saveFailed = failed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(fontSizeSettingsProvider);
    final current = _draft ?? saved;

    return SettingsSectionCard(
      title: '显示',
      maxWidth: AppContentWidths.readable,
      description:
          '界面缩放应用于导航、按钮、表单与列表，并与系统字号缩放叠加；'
          '正文字号独立应用于聊天消息、Markdown 与作品阅读区；'
          '基础粗细度会相对平移常规、半粗与加粗字重（最高封顶 900）。'
          '拖动滑块时仅实时更新下方预览，松手后应用到整个应用。',
      action: TextButton(
        onPressed: current.isDefault
            ? null
            : () => _commit(const FontSizeSettings()),
        child: const Text('恢复默认'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DisplaySliderRow(
            sliderKey: const ValueKey('display-ui-font-scale-slider'),
            title: '界面缩放',
            valueText: '${(current.uiFontScale * 100).round()}%',
            value: current.uiFontScale.clamp(
              FontSizeSettings.minUiFontScale,
              FontSizeSettings.maxUiFontScale,
            ),
            min: FontSizeSettings.minUiFontScale,
            max: FontSizeSettings.maxUiFontScale,
            divisions: FontSizeSettings.uiFontScaleDivisions,
            onChanged: (value) {
              final rounded = (value * 100).round() / 100;
              _updateDraft(current.copyWith(uiFontScale: rounded));
            },
            onChangeEnd: (value) {
              final rounded = (value * 100).round() / 100;
              _commit(current.copyWith(uiFontScale: rounded));
            },
          ),
          const SizedBox(height: AppSpacing.xs),
          _DisplaySliderRow(
            sliderKey: const ValueKey('display-body-font-size-slider'),
            title: '正文字号',
            valueText: '${current.bodyFontSize.round()}',
            value: current.bodyFontSize.clamp(
              FontSizeSettings.minBodyFontSize,
              FontSizeSettings.maxBodyFontSize,
            ),
            min: FontSizeSettings.minBodyFontSize,
            max: FontSizeSettings.maxBodyFontSize,
            divisions: FontSizeSettings.bodyFontSizeDivisions,
            onChanged: (value) =>
                _updateDraft(current.copyWith(bodyFontSize: value)),
            onChangeEnd: (value) =>
                _commit(current.copyWith(bodyFontSize: value)),
          ),
          const SizedBox(height: AppSpacing.xs),
          _DisplaySliderRow(
            sliderKey: const ValueKey('display-base-font-weight-slider'),
            title: '基础粗细度',
            valueText: _fontWeightLabel(current.baseFontWeight),
            value: current.baseFontWeight.toDouble().clamp(
              FontSizeSettings.minBaseFontWeight.toDouble(),
              FontSizeSettings.maxBaseFontWeight.toDouble(),
            ),
            min: FontSizeSettings.minBaseFontWeight.toDouble(),
            max: FontSizeSettings.maxBaseFontWeight.toDouble(),
            divisions: FontSizeSettings.baseFontWeightDivisions,
            onChanged: (value) =>
                _updateDraft(current.copyWith(baseFontWeight: value.round())),
            onChangeEnd: (value) =>
                _commit(current.copyWith(baseFontWeight: value.round())),
          ),
          const SizedBox(height: AppSpacing.xs),
          _TypographyPreview(settings: current),
          if (_saveFailed) ...[
            const SizedBox(height: AppSpacing.xs),
            const AppInlineNotice.error(message: '未能保存显示偏好，请重试。'),
          ],
          const Divider(height: 24),
          const _ReduceMotionTile(),
        ],
      ),
    );
  }
}

class _TypographyPreview extends StatelessWidget {
  const _TypographyPreview({required this.settings});

  final FontSizeSettings settings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final serifFallback = theme.appTypography.serifFallback;
    final readingSize = settings.bodyFontSize + 2;
    final weightDelta = settings.fontWeightDelta;
    final media = MediaQuery.of(context);
    final systemScaler =
        SystemTextScalerScope.maybeOf(context) ?? media.textScaler;
    final previewUiScaler = settings.uiFontScale == 1.0
        ? systemScaler
        : MultipliedTextScaler(systemScaler, settings.uiFontScale);
    final readingBase = TextStyle(
      fontFamily: appSerifFontFamily,
      fontFamilyFallback: serifFallback,
      color: colors.onSurface,
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadii.sm),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MediaQuery(
            data: media.copyWith(textScaler: previewUiScaler),
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xxs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '界面标签',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: shiftFontWeight(FontWeight.w500, weightDelta),
                  ),
                ),
                Text(
                  '选中状态',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurface,
                    fontWeight: shiftFontWeight(FontWeight.w600, weightDelta),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          ReadingTextScope(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '阅读标题',
                  style: readingBase.copyWith(
                    fontSize: 20 * (readingSize / 16.0),
                    fontWeight: shiftFontWeight(FontWeight.w600, weightDelta),
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text.rich(
                  TextSpan(
                    style: readingBase.copyWith(
                      fontSize: readingSize,
                      fontWeight: shiftFontWeight(FontWeight.w400, weightDelta),
                      height: 1.65,
                    ),
                    children: [
                      const TextSpan(text: '常规正文与'),
                      TextSpan(
                        text: '加粗强调',
                        style: TextStyle(
                          fontWeight: shiftFontWeight(
                            FontWeight.bold,
                            weightDelta,
                          ),
                        ),
                      ),
                      const TextSpan(text: '会同步变化，保持清晰层级。'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReduceMotionTile extends ConsumerStatefulWidget {
  const _ReduceMotionTile();

  @override
  ConsumerState<_ReduceMotionTile> createState() => _ReduceMotionTileState();
}

class _ReduceMotionTileState extends ConsumerState<_ReduceMotionTile> {
  bool _saveFailed = false;

  Future<void> _save(bool value) async {
    try {
      await ref.read(reduceMotionProvider.notifier).save(value);
      if (mounted && _saveFailed) setState(() => _saveFailed = false);
    } catch (_) {
      if (mounted) setState(() => _saveFailed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          shape: _switchTileShape,
          title: const Text('减少动效'),
          subtitle: const Text(
            '关闭时跟随系统，开启后减少本机的位移、缩放、展开和自动滚动动画。Android 页面转场仍由系统控制。',
          ),
          value: ref.watch(reduceMotionProvider),
          onChanged: _save,
        ),
        if (_saveFailed) const AppInlineNotice.error(message: '未能保存动效偏好，请重试。'),
      ],
    );
  }
}

class _TrailingDirectiveContentField extends StatefulWidget {
  const _TrailingDirectiveContentField({
    required this.content,
    required this.onChanged,
  });

  final String content;
  final ValueChanged<String> onChanged;

  @override
  State<_TrailingDirectiveContentField> createState() =>
      _TrailingDirectiveContentFieldState();
}

class _TrailingDirectiveContentFieldState
    extends State<_TrailingDirectiveContentField> {
  late final TextEditingController _controller;
  final List<String> _unacknowledgedLocalEdits = [];

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.content);
  }

  @override
  void didUpdateWidget(covariant _TrailingDirectiveContentField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.content == oldWidget.content) return;
    // 本地编辑回声（包括异步落后到达的中间快照）不回写控制器，避免抹掉后续键入与光标位置。
    final matchIndex = widget.content == _controller.text
        ? _unacknowledgedLocalEdits.lastIndexOf(widget.content)
        : _unacknowledgedLocalEdits.indexOf(widget.content);
    if (matchIndex != -1) {
      _unacknowledgedLocalEdits.removeRange(0, matchIndex + 1);
      return;
    }
    _unacknowledgedLocalEdits.clear();
    if (widget.content != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.content,
        selection: TextSelection.collapsed(offset: widget.content.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppTextField(
      key: const ValueKey('trailing-directive-content-field'),
      controller: _controller,
      minLines: 3,
      maxLines: 5,
      keyboardType: TextInputType.multiline,
      decoration: const InputDecoration(
        labelText: '指令内容',
        hintText: '例如：请根据上一条消息作答',
        border: OutlineInputBorder(),
      ),
      onChanged: (value) {
        _unacknowledgedLocalEdits.add(value);
        widget.onChanged(value);
      },
    );
  }
}

class _AutoRetryNumberField extends StatelessWidget {
  const _AutoRetryNumberField({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return AppTextField.form(
      initialValue: value.toString(),
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onChanged: (text) {
        final parsed = int.tryParse(text);
        if (parsed != null) {
          onChanged(parsed.clamp(min, max));
        }
      },
    );
  }
}
