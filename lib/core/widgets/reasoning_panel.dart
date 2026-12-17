import 'package:material_ui/material_ui.dart';

import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';

import 'package:oh_my_llm/core/utils/chat_word_counter.dart';

import 'package:oh_my_llm/core/widgets/streaming_markdown_view.dart';

/// 折叠式推理内容面板，用于展示模型的深度思考文本。
class ReasoningPanel extends StatefulWidget {
  const ReasoningPanel({
    required this.content,
    this.isStreaming = false,
    super.key,
  });

  final String content;
  final bool isStreaming;

  @override
  State<ReasoningPanel> createState() => _ReasoningPanelState();
}

/// 推理面板的展开状态。
class _ReasoningPanelState extends State<ReasoningPanel> {
  bool _expanded = false;
  final _counter = StreamingChatWordCounter();

  @override
  void initState() {
    super.initState();
    _counter.update(widget.content);
  }

  @override
  void didUpdateWidget(ReasoningPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _counter.update(widget.content);
  }

  /// 指针与屏幕阅读器共用的展开切换入口。
  void _toggleExpanded() {
    setState(() {
      _expanded = !_expanded;
    });
  }

  Widget _buildReasoningMarkdown() {
    return StreamingMarkdownView(
      content: widget.content,
      isStreaming: widget.isStreaming,
    );
  }

  @override
  /// 构建可展开/收起的推理内容区域。
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textColor = theme.colorScheme.onSurfaceVariant;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          label: '深度思考',
          button: true,
          expanded: _expanded,
          hint: _expanded ? '激活以收起' : '激活以展开',
          onTap: _toggleExpanded,
          child: InkWell(
            excludeFromSemantics: true,
            focusColor: theme.colorScheme.primary.withValues(alpha: 0.12),
            onTap: _toggleExpanded,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  // 图标与「深度思考/展开/收起」只负责视觉；状态由
                  // expanded flag 与动态 hint 表达，避免重复播报。
                  ExcludeSemantics(
                    child: AnimatedRotation(
                      turns: _expanded ? 0.25 : 0,
                      duration: AppAnimations.resolve(
                        context,
                        AppAnimations.quickTransition,
                      ),
                      curve: AppAnimations.standardCurve,
                      child: Icon(
                        Icons.keyboard_arrow_right_rounded,
                        size: 18,
                        color: textColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  ExcludeSemantics(
                    child: Text(
                      '深度思考',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: textColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ExcludeSemantics(
                    child: Text(
                      '· ${_counter.count} 字',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: textColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: AppAnimations.resolve(
            context,
            AppAnimations.panelTransition,
          ),
          curve: AppAnimations.emphasizedCurve,
          alignment: Alignment.topCenter,
          child: _expanded
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(
                          color: theme.colorScheme.outlineVariant,
                          width: 2,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: Theme(
                        data: theme.copyWith(
                          textTheme: theme.textTheme
                              .apply(bodyColor: textColor)
                              .copyWith(
                                bodyMedium: theme.textTheme.bodyMedium
                                    ?.copyWith(
                                      color: textColor,
                                      fontSize:
                                          (theme
                                                  .textTheme
                                                  .bodyMedium
                                                  ?.fontSize ??
                                              14) -
                                          1,
                                    ),
                              ),
                        ),
                        child: _buildReasoningMarkdown(),
                      ),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}
