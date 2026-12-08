import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/core/constants/app_animations.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_side_drawer.dart';

import '../../../application/composer/chat_composer_command.dart';
import '../../../application/sessions/chat_sessions_controller.dart';
import '../../../application/sidebar/chat_sidebar_controller.dart';
import '../../../domain/chat_conversation_groups.dart';
import '../prompts/preset_prompt_panel.dart';
import 'conversation_history_panel.dart';

/// 宽窄屏共用历史与预设入口，切换分段时保留两个面板的滚动状态并平滑交叉淡入。
class ChatNavigationDrawer extends ConsumerWidget {
  const ChatNavigationDrawer({
    required this.historyPanel,
    required this.presetPanel,
    super.key,
  });

  final Widget historyPanel;
  final Widget presetPanel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeFunction = ref.watch(chatSidebarProvider);
    final panels = [historyPanel, presetPanel];
    return AppSideDrawer(
      title: '对话侧栏',
      width: AppContentWidths.chatDrawer,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.sm,
              0,
              AppSpacing.sm,
              AppSpacing.sm,
            ),
            child: SegmentedButton<ChatSidebarFunction>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: ChatSidebarFunction.history,
                  icon: Icon(Icons.history_rounded),
                  label: Text('历史会话'),
                ),
                ButtonSegment(
                  value: ChatSidebarFunction.preset,
                  icon: Icon(Icons.tune_rounded),
                  label: Text('预设'),
                ),
              ],
              selected: {activeFunction},
              onSelectionChanged: (selected) => ref
                  .read(chatSidebarProvider.notifier)
                  .selectFunction(selected.single),
            ),
          ),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                for (var i = 0; i < panels.length; i++)
                  _AnimatedSidebarPanel(
                    active: i == activeFunction.index,
                    child: panels[i],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 自包含的对话工作区侧栏，可直接嵌入常驻壳侧栏或作为右侧浮动抽屉使用。
class ChatWorkspaceSidebar extends ConsumerWidget {
  const ChatWorkspaceSidebar({this.onAfterCreateConversation, super.key});

  final VoidCallback? onAfterCreateConversation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conversationSummaries = ref.watch(chatConversationSummariesProvider);
    final activeConversationId = ref.watch(activeConversationIdProvider);
    final isBusy = ref.watch(isChatBusyProvider);
    final selectedPresetPromptId = ref.watch(
      activeChatConversationProvider.select(
        (conversation) => conversation.selectedPresetPromptId,
      ),
    );

    return ChatNavigationDrawer(
      historyPanel: ConversationHistoryPanel(
        key: const PageStorageKey('chat-drawer-history'),
        groups: groupConversationSummariesByUpdatedAt(conversationSummaries),
        activeConversationId: activeConversationId,
        onCreateConversation: isBusy
            ? null
            : () async {
                await ref
                    .read(chatComposerCommandProvider)
                    .createConversationAndResetDraft();
                onAfterCreateConversation?.call();
                if (context.mounted && Scaffold.of(context).hasEndDrawer) {
                  Scaffold.of(context).closeEndDrawer();
                }
              },
        onConversationSelected: (id) {
          if (isBusy) return;
          ref.read(chatSessionsProvider.notifier).selectConversation(id);
          if (Scaffold.of(context).hasEndDrawer) {
            Scaffold.of(context).closeEndDrawer();
          }
        },
      ),
      presetPanel: PresetPromptPanel(
        selectedPresetPromptId: selectedPresetPromptId,
        onPresetPromptSelected: (id) =>
            ref.read(chatComposerCommandProvider).selectPreset(id),
      ),
    );
  }
}

class _AnimatedSidebarPanel extends StatelessWidget {
  const _AnimatedSidebarPanel({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !active,
      child: ExcludeSemantics(
        excluding: !active,
        child: TickerMode(
          enabled: active,
          child: AnimatedOpacity(
            opacity: active ? 1 : 0,
            duration: AppAnimations.quickTransition,
            curve: AppAnimations.standardCurve,
            child: child,
          ),
        ),
      ),
    );
  }
}
