import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/navigation/app_destination.dart';
import 'package:oh_my_llm/app/shell/app_shell_scaffold.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_adaptive_actions.dart';
import 'package:oh_my_llm/core/widgets/app_empty_state.dart';
import 'package:oh_my_llm/core/widgets/app_entrance_transition.dart';
import 'package:oh_my_llm/core/widgets/app_inline_notice.dart';
import 'package:oh_my_llm/core/widgets/dialogs/app_confirm_dialog.dart';
import 'package:oh_my_llm/core/widgets/llm_usage_widgets.dart';
import 'package:oh_my_llm/core/widgets/long_text_editing_controller.dart';
import 'package:oh_my_llm/features/agent/application/agent_workspace_controller.dart';
import 'package:oh_my_llm/features/agent/domain/agent_models.dart';
import 'package:oh_my_llm/features/agent/domain/agent_story_state.dart';
import 'package:oh_my_llm/features/agent/presentation/agent_configuration_dialog.dart';
import 'package:oh_my_llm/features/agent/presentation/agent_context_dialog.dart';
import 'package:oh_my_llm/features/agent/presentation/agent_documents_panel.dart';
import 'package:oh_my_llm/features/agent/presentation/agent_navigation_drawer.dart';
import 'package:oh_my_llm/features/agent/presentation/agent_story_panel.dart';
import 'package:oh_my_llm/features/agent/presentation/agent_summary_dialog.dart';
import 'package:oh_my_llm/features/agent/presentation/agent_transcript.dart';
import 'package:oh_my_llm/features/agent/presentation/app_text_tab.dart';

enum _WorkspaceView { transcript, documents, story }

class AgentScreen extends ConsumerStatefulWidget {
  const AgentScreen({super.key});
  @override
  ConsumerState<AgentScreen> createState() => _AgentScreenState();
}

class _AgentScreenState extends ConsumerState<AgentScreen> {
  _WorkspaceView _view = _WorkspaceView.transcript;
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(
      agentWorkspaceProvider.select(
        (s) => (
          workspace: s.workspace == null
              ? null
              : (
                  id: s.workspace!.id,
                  title: s.workspace!.title,
                  modelId: s.workspace!.modelId,
                ),
          busy: s.busy,
          documentCount: s.documents.length,
          error: s.error,
        ),
      ),
    );
    final controller = ref.read(agentWorkspaceProvider.notifier);
    final workspace = state.workspace;
    final model = ref
        .watch(agentModelsProvider)
        .where((m) => m.id == workspace?.modelId)
        .firstOrNull;
    final pageActions = [
      if (workspace != null) ...[
        TextButton.icon(
          onPressed: () => showAgentConfiguration(context),
          icon: const Icon(Icons.tune),
          label: const Text('模型与规则'),
        ),
        TextButton.icon(
          onPressed: state.busy ? null : () => showAgentContext(context),
          icon: const Icon(Icons.manage_search),
          label: const Text('查看上下文'),
        ),
        TextButton.icon(
          onPressed: () => showAgentSummaries(context),
          icon: const Icon(Icons.summarize_outlined),
          label: const Text('总结管理'),
        ),
      ],
      TextButton.icon(
        onPressed: state.busy ? null : controller.createWorkspace,
        label: const Text('新建作品'),
        icon: const Icon(Icons.add),
      ),
    ];
    return AppShellScaffold(
      currentDestination: AppDestination.agent,
      title: workspace?.title ?? 'Agent 小说工作区',
      endDrawer: const AgentNavigationDrawer(),
      endDrawerOnWide: true,
      adaptiveActions: AppAdaptiveActions(
        breakpoint: AppBreakpoints.workspaceSidebarWidth,
        wideActions: pageActions,
        compactActions: [
          PopupMenuButton<String>(
            popUpAnimationStyle: AppAnimations.menuStyle(context),
            tooltip: '工作区操作',
            onSelected: (value) {
              if (value == 'workspace') controller.createWorkspace();
              if (value == 'configuration') {
                unawaited(showAgentConfiguration(context));
              }
              if (value == 'context') unawaited(showAgentContext(context));
              if (value == 'summary') unawaited(showAgentSummaries(context));
            },
            itemBuilder: (_) => [
              if (workspace != null) ...[
                const PopupMenuItem(
                  value: 'configuration',
                  child: Text('模型与规则'),
                ),
                PopupMenuItem(
                  value: 'context',
                  enabled: !state.busy,
                  child: const Text('查看上下文'),
                ),
                const PopupMenuItem(value: 'summary', child: Text('总结管理')),
              ],
              PopupMenuItem(
                value: 'workspace',
                enabled: !state.busy,
                child: const Text('新建作品'),
              ),
            ],
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, viewport) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 键盘与大字号压缩可用高度时，让上下文区滚动，保留输入和停止空间。
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: viewport.maxHeight * .5),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        0,
                        AppSpacing.md,
                        AppSpacing.xxs,
                      ),
                      child: Row(
                        children: [
                          if (workspace != null)
                            Expanded(
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: _buildViewTabs(),
                              ),
                            ),
                          if (workspace != null &&
                              state.busy &&
                              _view != _WorkspaceView.transcript)
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(
                                  0,
                                  AppInteractionSizes.standardVisualControl,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.xs,
                                ),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: controller.stop,
                              icon: const Icon(Icons.stop, size: 18),
                              label: const Text('停止'),
                            ),
                        ],
                      ),
                    ),
                    if (workspace != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          0,
                          AppSpacing.md,
                          AppSpacing.xs,
                        ),
                        child: _buildStatusRow(
                          context,
                          viewportWidth: viewport.maxWidth,
                          modelLabel: model?.label ?? '请在“模型与规则”中选择模型',
                          busy: state.busy,
                          documentCount: state.documentCount,
                          controller: controller,
                        ),
                      ),
                    const _ActiveChildRuns(),
                    const Divider(height: 1),
                    AppPresence(
                      visible: state.error.isNotEmpty,
                      offset: const Offset(0, -4),
                      builder: (context) => Padding(
                        padding: const EdgeInsets.all(AppSpacing.xs),
                        child: Semantics(
                          liveRegion: true,
                          child: AppInlineNotice.error(message: state.error),
                        ),
                      ),
                    ),
                    if (workspace != null && _view == _WorkspaceView.transcript)
                      const AgentStoryActions(),
                  ],
                ),
              ),
            ),
            if (workspace == null)
              const Expanded(
                child: AppEmptyState(icon: Icons.edit_note, title: '新建作品后开始写作'),
              )
            else ...[
              Expanded(
                child: AppSurfaceReveal(
                  surfaceColor: Theme.of(context).scaffoldBackgroundColor,
                  revealKey: '${_view.name}-${workspace.id}',
                  child: _view == _WorkspaceView.story
                      ? const AgentStoryPanel()
                      : _view == _WorkspaceView.documents
                      ? const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                          ),
                          child: AgentDocumentsPanel(),
                        )
                      : _WorkspaceTranscript(key: ValueKey(workspace.id)),
                ),
              ),
              if (_view == _WorkspaceView.transcript)
                AppSurfaceReveal(
                  surfaceColor: Theme.of(context).scaffoldBackgroundColor,
                  revealKey: workspace.id,
                  slideOffsetY: 4,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: viewport.maxHeight * .45,
                    ),
                    child: _Composer(key: ValueKey('composer/${workspace.id}')),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStatusRow(
    BuildContext context, {
    required double viewportWidth,
    required String modelLabel,
    required bool busy,
    required int documentCount,
    required AgentWorkspaceController controller,
  }) {
    final theme = Theme.of(context);
    final items = <Widget>[
      Text(modelLabel, style: theme.textTheme.bodySmall),
      Semantics(
        liveRegion: true,
        child: Text(
          busy ? '● 运行中' : '● 就绪',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
      ),
      Text('$documentCount 份文档', style: theme.textTheme.bodySmall),
      Consumer(
        builder: (_, ref, _) {
          ref.watch(agentWorkspaceProvider.select((s) => s.runs));
          return ConversationTokenUsage(summary: controller.usageSummary);
        },
      ),
    ];
    if (AppBreakpoints.useCompactShell(viewportWidth)) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: AppSpacing.sm),
              items[i],
            ],
          ],
        ),
      );
    }
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xxs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: items,
    );
  }

  Widget _buildViewTabs() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final item in [
          (_WorkspaceView.transcript, '正文', '返回执行流'),
          (_WorkspaceView.documents, '工作文档', '工作文档'),
          (_WorkspaceView.story, '剧情状态', '剧情状态与正文'),
        ]) ...[
          AppTextTab(
            label: item.$2,
            tooltip: item.$3,
            selected: _view == item.$1,
            onPressed: () => setState(() => _view = item.$1),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ],
    );
  }
}

class _Composer extends ConsumerStatefulWidget {
  const _Composer({super.key});
  @override
  ConsumerState<_Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<_Composer> {
  late final _input = LongTextEditingController(
    text: ref.read(agentWorkspaceProvider).workspace!.draft,
  );
  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(
      agentWorkspaceProvider.select(
        (s) => (
          modelId: s.workspace?.modelId,
          busy: s.busy,
          latestRound: s.latestRound,
          hasDraft: s.workspace?.draft.trim().isNotEmpty ?? false,
        ),
      ),
    );
    final controller = ref.read(agentWorkspaceProvider.notifier);
    final configured = ref
        .watch(agentModelsProvider)
        .any((m) => m.id == state.modelId);
    final canSend =
        !state.busy &&
        state.latestRound?.status != AgentStoryRoundStatus.pending &&
        configured &&
        state.hasDraft;
    ref.listen(agentWorkspaceProvider.select((s) => s.workspace?.draft), (
      _,
      text,
    ) {
      if (text != null &&
          normalizeEditorLineEndings(text) !=
              normalizeEditorLineEndings(_input.text)) {
        _input.loadText(text);
      }
    });
    void send() {
      // Enter 保留换行；组合输入尚未提交时快捷键也不发送。
      if (canSend && _input.value.composing.isCollapsed) {
        unawaited(controller.send());
      }
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.md,
          AppSpacing.sm,
        ),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: AppContentWidths.form),
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
                borderRadius: BorderRadius.circular(AppRadii.sm),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: CallbackShortcuts(
                      bindings: {
                        const SingleActivator(
                          LogicalKeyboardKey.enter,
                          control: true,
                        ): send,
                      },
                      child: TextField(
                        controller: _input,
                        minLines: 1,
                        maxLines: 4,
                        enabled: !state.busy,
                        decoration: const InputDecoration(
                          hintText: '描述下一步要完成的任务…',
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          filled: false,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: AppSpacing.xxs,
                            vertical: AppSpacing.xs,
                          ),
                        ),
                        onChanged: (_) =>
                            controller.setDraft(_input.textForSave()),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          state.busy
                              ? '任务执行中'
                              : FocusManager.instance.highlightMode ==
                                    FocusHighlightMode.traditional
                              ? 'Ctrl + Enter 发送 · Enter 换行'
                              : '',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      if (state.busy)
                        OutlinedButton.icon(
                          onPressed: controller.stop,
                          icon: const Icon(Icons.stop),
                          label: const Text('停止全部'),
                        )
                      else
                        FilledButton.icon(
                          onPressed: canSend ? send : null,
                          icon: const Icon(Icons.arrow_upward),
                          label: const Text('开始任务'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkspaceTranscript extends ConsumerWidget {
  const _WorkspaceTranscript({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(
      agentWorkspaceProvider.select(
        (s) => (runs: s.runs, busy: s.busy, storyRounds: s.storyRounds),
      ),
    );
    final controller = ref.read(agentWorkspaceProvider.notifier);
    final removedRounds = state.storyRounds
        .where(
          (r) =>
              r.status == AgentStoryRoundStatus.withdrawn ||
              r.status == AgentStoryRoundStatus.discarded,
        )
        .map((r) => r.id)
        .toSet();
    final roots =
        state.runs
            .where(
              (r) =>
                  r.parentId == null &&
                  r.role != AgentRole.summarizer &&
                  !removedRounds.contains(r.id),
            )
            .toList()
          ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
    final latest = roots.lastOrNull;
    return AgentTranscript(
      records: roots,
      allRuns: state.runs,
      retryReplyId: latest?.id,
      onRetry: state.busy || latest == null
          ? null
          : () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (_) => const AppConfirmDialog(
                  title: '重试最新回复？',
                  message: '将撤回这次回复写入的正文和剧情状态，按原指令重新生成。原回复及子任务会被覆盖，不保留版本。当前未发送的输入会保留。',
                  confirmLabel: '重试并覆盖',
                ),
              );
              if (confirmed == true && context.mounted) {
                unawaited(controller.send(retryReplyId: latest.id));
              }
            },
      storyRounds: state.storyRounds,
    );
  }
}

class _ActiveChildRuns extends ConsumerWidget {
  const _ActiveChildRuns();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeChildren = ref
        .watch(agentWorkspaceProvider.select((s) => s.runs))
        .where((r) => r.parentId != null && r.status == AgentRunStatus.running)
        .toList();
    return AppPresence(
      visible: activeChildren.isNotEmpty,
      offset: const Offset(0, -4),
      builder: (context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
        child: Row(
          children: [
            for (final child in activeChildren) AgentChildLink(record: child),
          ],
        ),
      ),
    );
  }
}
