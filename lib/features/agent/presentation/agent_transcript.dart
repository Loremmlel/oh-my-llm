import 'dart:convert';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/navigation/app_destination.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/theme/app_ui_colors.dart';
import 'package:oh_my_llm/core/widgets/app_empty_state.dart';
import 'package:oh_my_llm/core/widgets/app_entrance_transition.dart';
import 'package:oh_my_llm/core/widgets/app_inline_notice.dart';
import 'package:oh_my_llm/core/widgets/app_scroll_motion.dart';
import 'package:oh_my_llm/core/widgets/app_scroll_to_latest_button.dart';
import 'package:oh_my_llm/core/widgets/llm_usage_widgets.dart';
import 'package:oh_my_llm/core/widgets/reading_markdown_style.dart';
import 'package:oh_my_llm/features/agent/domain/agent_models.dart';
import 'package:oh_my_llm/features/agent/domain/agent_story_state.dart';
import 'package:oh_my_llm/features/agent/presentation/agent_context_dialog.dart';

String agentRoleLabel(AgentRole role) => switch (role) {
  AgentRole.coordinator => '主 Agent',
  AgentRole.writer => '写作 Agent',
  AgentRole.reviewer => '审稿 Agent',
  AgentRole.character => '角色 Agent',
  AgentRole.state => '状态 Agent',
  AgentRole.summarizer => '总结 Agent',
};

String agentStatusLabel(AgentRunStatus status) => switch (status) {
  AgentRunStatus.running => '运行中',
  AgentRunStatus.completed => '已完成',
  AgentRunStatus.cancelled => '已停止',
  AgentRunStatus.failed => '失败',
  AgentRunStatus.limitReached => '达到上限',
  AgentRunStatus.interrupted => '意外中断',
};

String agentUsageLabel(AgentRunRecord record) => _usageLabel(
  record.usage,
  completed: record.status == AgentRunStatus.completed,
);

String _usageLabel(AgentRunUsage total, {required bool completed}) {
  final usage = total.tokens;
  final input = usage?.inputTokens, cached = usage?.cachedInputTokens;
  return '${total.modelCalls} 次调用 · 输入 ${input ?? '—'} · 输出 ${usage?.outputTokens ?? '—'} · 缓存读取 ${cached ?? '—'} · 缓存写入 ${usage?.cacheWriteInputTokens ?? '—'}${total.incomplete || !completed ? '（部分用量未报告）' : ''}';
}

class AgentChildLink extends StatelessWidget {
  const AgentChildLink({super.key, required this.record});
  final AgentRunRecord record;
  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: () => context.pushNamed(
      AppRouteName.agentRun,
      pathParameters: {'workspaceId': record.workspaceId, 'runId': record.id},
    ),
    icon: Icon(
      record.status == AgentRunStatus.running
          ? Icons.pending_outlined
          : Icons.subdirectory_arrow_right,
      size: 18,
    ),
    label: Text(
      '${agentRoleLabel(record.role)} · ${record.id.split('-').last} · ${agentStatusLabel(record.status)}',
    ),
  );
}

/// 主时间线和子任务共用同一执行流，只有读者操作时才主动改变滚动位置。
class AgentTranscript extends StatefulWidget {
  const AgentTranscript({
    super.key,
    required this.records,
    required this.allRuns,
    this.storyRounds = const [],
    this.retryReplyId,
    this.onRetry,
  });
  final List<AgentRunRecord> records, allRuns;
  final List<AgentStoryRound> storyRounds;
  final String? retryReplyId;
  final VoidCallback? onRetry;
  @override
  State<AgentTranscript> createState() => _AgentTranscriptState();
}

class _AgentTranscriptState extends State<AgentTranscript> {
  Map<String, List<AgentRunRecord>> _children = {};
  Map<String, AgentRunUsage> _treeUsage = {};
  Map<String, AgentStoryRound> _rounds = {};
  @override
  void initState() {
    super.initState();
    _indexRuns();
    _indexRounds();
  }

  @override
  void didUpdateWidget(AgentTranscript oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.allRuns != widget.allRuns ||
        oldWidget.records != widget.records) {
      _indexRuns();
    }
    if (oldWidget.storyRounds != widget.storyRounds) _indexRounds();
  }

  void _indexRuns() {
    _children = {};
    for (final run in widget.allRuns) {
      if (run.parentId case final parent?) (_children[parent] ??= []).add(run);
    }
    for (final children in _children.values) {
      children.sort((a, b) => a.startedAt.compareTo(b.startedAt));
    }
    _treeUsage = {
      for (final record in widget.records)
        record.id: aggregateRunUsage(record, _children),
    };
  }

  void _indexRounds() {
    _rounds = {for (final round in widget.storyRounds) round.id: round};
  }

  final _scroll = ScrollController();
  bool _showLatestButton = false;

  Future<void> _scrollToLatest() async {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final target = position.maxScrollExtent;
    final height = position.viewportDimension;
    if (height <= 0) return;
    await scrollToTarget(
      reduceMotion: MediaQuery.disableAnimationsOf(context),
      viewports: (target - position.pixels) / height,
      jump: (remaining) => position.jumpTo(target - remaining * height),
      animate: (duration) => position.animateTo(
        target,
        duration: duration,
        curve: AppAnimations.standardCurve,
      ),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.records.isEmpty) {
      return const AppEmptyState(icon: Icons.edit_note, title: '描述下一步任务，开始写作。');
    }
    return Stack(
      children: [
        NotificationListener<Notification>(
          onNotification: (notification) {
            // 内容增长也会改变末尾距离；通知只控制按钮，不触发自动滚动。
            final metrics = switch (notification) {
              ScrollNotification(depth: 0, :final metrics) ||
              ScrollMetricsNotification(depth: 0, :final metrics) => metrics,
              _ => null,
            };
            if (metrics != null) {
              final showLatest =
                  metrics.extentAfter > (_showLatestButton ? 64 : 80);
              if (showLatest != _showLatestButton) {
                setState(() => _showLatestButton = showLatest);
              }
            }
            return false;
          },
          child: Scrollbar(
            controller: _scroll,
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(AppSpacing.md),
              itemCount: widget.records.length,
              itemBuilder: (context, index) {
                final record = widget.records[index];
                return Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppContentWidths.form,
                    ),
                    child: _RunTranscript(
                      key: ValueKey(record.id),
                      record: record,
                      usage: _treeUsage[record.id]!,
                      showRetry: record.id == widget.retryReplyId,
                      onRetry: widget.onRetry,
                      round:
                          record.role == AgentRole.writer ||
                              record.role == AgentRole.coordinator
                          ? _rounds[record.roundRunId]
                          : null,
                      children: _children[record.id] ?? const [],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        Positioned(
          right: AppSpacing.md,
          bottom: AppSpacing.xs,
          child: AppScrollToLatestButton(
            visible: _showLatestButton,
            onPressed: _scrollToLatest,
          ),
        ),
      ],
    );
  }
}

class _RunTranscript extends StatefulWidget {
  const _RunTranscript({
    super.key,
    required this.record,
    required this.children,
    required this.usage,
    this.round,
    this.showRetry = false,
    this.onRetry,
  });
  final AgentRunRecord record;
  final List<AgentRunRecord> children;
  final AgentRunUsage usage;
  final AgentStoryRound? round;
  final bool showRetry;
  final VoidCallback? onRetry;
  @override
  State<_RunTranscript> createState() => _RunTranscriptState();
}

class _RunTranscriptState extends State<_RunTranscript> {
  late bool _expanded = !_hasResult;
  AgentRunRecord get record => widget.record;
  List<AgentRunRecord> get children => widget.children;
  bool get _hasResult =>
      widget.round != null || record.status != AgentRunStatus.running;
  @override
  void didUpdateWidget(_RunTranscript oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.round == null && widget.round != null) ||
        (oldWidget.record.status == AgentRunStatus.running &&
            record.status != AgentRunStatus.running)) {
      _expanded = false;
    }
    if (oldWidget.record.status != AgentRunStatus.running &&
        record.status == AgentRunStatus.running) {
      _expanded = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: theme.uiColors.userInput,
              borderRadius: BorderRadius.circular(AppRadii.sm),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (record.parentId != null)
                  Text('委派任务', style: theme.textTheme.labelLarge),
                SelectableText(record.prompt),
              ],
            ),
          ),
          if (widget.round != null ||
              (record.status != AgentRunStatus.running &&
                  record.content.isNotEmpty))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    agentRoleLabel(record.role),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  ReadingMarkdownView(
                    content: widget.round?.document.content ?? record.content,
                  ),
                  if (record.steps
                          .where(
                            (step) =>
                                step.kind == AgentStepKind.model &&
                                step.content ==
                                    (widget.round?.document.content ??
                                        record.content),
                          )
                          .lastOrNull
                          ?.usage
                      case final usage?)
                    LlmReplyUsage(usage: usage),
                ],
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: Wrap(
                spacing: AppSpacing.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: () => setState(() => _expanded = !_expanded),
                    icon: AnimatedRotation(
                      turns: _expanded ? 0.5 : 0,
                      duration: AppAnimations.resolve(
                        context,
                        AppAnimations.quickTransition,
                      ),
                      curve: AppAnimations.standardCurve,
                      child: const Icon(Icons.expand_more, size: 18),
                    ),
                    label: Text(
                      '${_expanded ? '收起' : '展开'}执行过程 · ${record.steps.length} 步',
                    ),
                  ),
                  if (widget.showRetry)
                    TextButton.icon(
                      onPressed: widget.onRetry,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('重试'),
                    ),
                ],
              ),
            ),
          ),
          AppExpandTransition(
            // 采用正文时前方会插入阅读区，保留本轮正在收起的执行过程。
            key: ValueKey(record.id),
            visible: _expanded,
            builder: (context) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (children.isNotEmpty)
                  Wrap(
                    spacing: AppSpacing.xs,
                    children: [
                      for (final child in children)
                        AgentChildLink(key: ValueKey(child.id), record: child),
                    ],
                  ),
                for (var i = 0; i < record.steps.length; i++)
                  _StepView(
                    key: ValueKey('${record.id}/$i'),
                    step: record.steps[i],
                    record: record,
                  ),
                Text(
                  _usageLabel(
                    widget.usage,
                    completed: record.status == AgentRunStatus.completed,
                  ),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          if (widget.round?.status == AgentStoryRoundStatus.pending)
            const Text('正文已选定，剧情状态待更新。'),
          if (record.status == AgentRunStatus.running &&
              !record.steps.any((s) => s.isRunning))
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Text('等待子 Agent 完成…'),
            ),
          AppPresence(
            visible: record.error.isNotEmpty,
            builder: (context) => Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: AppInlineNotice.error(message: record.error),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Semantics(
            liveRegion: true,
            child: Text(
              widget.round?.status == AgentStoryRoundStatus.committed
                  ? '正文已采用'
                  : agentStatusLabel(record.status),
              style: theme.textTheme.labelMedium,
            ),
          ),
        ],
      ),
    );
  }
}

class _StepView extends StatefulWidget {
  const _StepView({super.key, required this.step, required this.record});
  final AgentStep step;
  final AgentRunRecord record;
  @override
  State<_StepView> createState() => _StepViewState();
}

class _StepViewState extends State<_StepView> {
  Object? _toolLabel;
  String _details = '';
  @override
  void initState() {
    super.initState();
    _updateTool();
  }

  @override
  void didUpdateWidget(_StepView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.step.kind != widget.step.kind ||
        oldWidget.step.content != widget.step.content) {
      _updateTool();
    }
  }

  void _updateTool() {
    if (widget.step.kind != AgentStepKind.tool) return;
    Map<String, dynamic>? payload;
    try {
      payload = jsonDecode(widget.step.content) as Map<String, dynamic>;
    } catch (_) {
      /* 旧记录保持可读。 */
    }
    final arguments = payload?['arguments'];
    _toolLabel = arguments is Map
        ? arguments['name'] ?? arguments['role'] ?? arguments['task_id']
        : null;
    _details = _formatTool(payload, widget.step.content);
  }

  @override
  Widget build(BuildContext context) {
    final step = widget.step;
    final record = widget.record;
    if (step.kind == AgentStepKind.tool) {
      final name = _toolLabel;
      return ExpansionTile(
        tilePadding: EdgeInsets.zero,
        minTileHeight: 48,
        dense: true,
        visualDensity: VisualDensity.compact,
        childrenPadding: const EdgeInsets.only(
          left: AppSpacing.lg,
          bottom: AppSpacing.sm,
        ),
        leading: Icon(
          step.isRunning
              ? Icons.pending_outlined
              : step.isError
              ? Icons.error_outline
              : Icons.check,
          size: 18,
        ),
        title: Text(
          [
            step.label,
            if (name != null) '$name',
            if (step.isRunning) '执行中',
            if (step.isError) '未成功',
          ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelLarge
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: SelectableText(_details),
          ),
        ],
      );
    }
    final details = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (step.inputItemCount != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () =>
                    showAgentContext(context, record: record, step: step),
                icon: const Icon(Icons.manage_search),
                label: Text('查看${step.label}的输入'),
              ),
            ),
          if (step.reasoning.isNotEmpty)
            _ReasoningView(text: step.reasoning, running: step.isRunning),
          if (step.isRunning && step.reasoning.isEmpty && step.content.isEmpty)
            const Text('等待模型响应…'),
          if (step.content.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: ReadingMarkdownView(content: step.content),
            ),
          if (step.usage != null) LlmReplyUsage(usage: step.usage!),
        ],
      ),
    );
    if (step.isRunning || record.status == AgentRunStatus.running) {
      return details;
    }
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      minTileHeight: 48,
      dense: true,
      leading: Icon(step.isError ? Icons.error_outline : Icons.check, size: 18),
      title: Text(
        step.label,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
      children: [details],
    );
  }
}

String _formatTool(Map<String, dynamic>? payload, String fallback) {
  if (payload == null) return fallback;
  Object? result = payload['result'];
  if (result is String) {
    try {
      result = jsonDecode(result);
    } catch (_) {
      /* 文本结果无需再解码。 */
    }
  }
  const encoder = JsonEncoder.withIndent('  ');
  return '参数\n${encoder.convert(payload['arguments'])}'
      '${payload.containsKey('result') ? '\n\n结果\n${result is String ? result : encoder.convert(result)}' : ''}';
}

class _ReasoningView extends StatefulWidget {
  const _ReasoningView({required this.text, required this.running});
  final String text;
  final bool running;
  @override
  State<_ReasoningView> createState() => _ReasoningViewState();
}

class _ReasoningViewState extends State<_ReasoningView> {
  bool _expanded = false;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = widget.text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => _expanded = !_expanded),
            icon: AnimatedRotation(
              turns: _expanded ? 0.5 : 0,
              duration: AppAnimations.resolve(
                context,
                AppAnimations.quickTransition,
              ),
              curve: AppAnimations.standardCurve,
              child: const Icon(Icons.expand_more, size: 18),
            ),
            label: Text(
              '${widget.running ? '思考中' : '思考过程'} · ${text.length} 字符${_expanded ? ' · 收起' : ' · 展开'}',
            ),
          ),
        ),
        AppExpandTransition(
          visible: _expanded || widget.running,
          builder: (context) => Container(
            padding: const EdgeInsets.only(left: AppSpacing.md),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: theme.colorScheme.outlineVariant,
                  width: 2,
                ),
              ),
            ),
            child: SelectableText(
              _expanded || text.length <= 480
                  ? text
                  : '…${text.substring(text.length - 480)}',
              maxLines: _expanded ? null : 4,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
