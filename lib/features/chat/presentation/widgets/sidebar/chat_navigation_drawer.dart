import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_entrance_transition.dart';
import 'package:oh_my_llm/core/widgets/app_side_drawer.dart';
import 'package:oh_my_llm/features/chat/application/composer/chat_composer_command.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_controller.dart';
import 'package:oh_my_llm/features/chat/application/sidebar/chat_sidebar_controller.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/prompts/preset_prompt_panel.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/sidebar/conversation_history_panel.dart';

/// 宽窄屏共用历史与预设入口，按需挂载面板并在切换分段时保留滚动状态与平滑揭示。
class ChatNavigationDrawer extends ConsumerStatefulWidget {
  const ChatNavigationDrawer({
    required this.historyPanel,
    required this.presetPanel,
    super.key,
  });

  final Widget historyPanel;
  final Widget presetPanel;

  @override
  ConsumerState<ChatNavigationDrawer> createState() =>
      _ChatNavigationDrawerState();
}

class _ChatNavigationDrawerState extends ConsumerState<ChatNavigationDrawer> {
  final Set<ChatSidebarFunction> _builtFunctions = <ChatSidebarFunction>{};

  @override
  Widget build(BuildContext context) {
    final activeFunction = ref.watch(chatSidebarProvider);
    _builtFunctions.add(activeFunction);
    final isEndDrawer = Scaffold.of(context).hasEndDrawer;
    final theme = Theme.of(context);
    final surfaceColor = isEndDrawer
        ? theme.colorScheme.surface
        : theme.colorScheme.surfaceContainer;
    final panels = [widget.historyPanel, widget.presetPanel];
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
              AppSpacing.xs,
            ),
            child: SegmentedButton<ChatSidebarFunction>(
              expandedInsets: isEndDrawer ? null : EdgeInsets.zero,
              showSelectedIcon: false,
              style: isEndDrawer
                  ? const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    )
                  : const ButtonStyle(visualDensity: VisualDensity.standard),
              segments: const [
                ButtonSegment(
                  value: ChatSidebarFunction.history,
                  icon: Icon(Icons.history_rounded, size: 18),
                  label: Text('历史会话'),
                ),
                ButtonSegment(
                  value: ChatSidebarFunction.preset,
                  icon: Icon(Icons.tune_rounded, size: 18),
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
            child: AppSurfaceReveal(
              surfaceColor: surfaceColor,
              revealKey: activeFunction,
              slideOffsetY: 4,
              child: IndexedStack(
                index: activeFunction.index,
                children: [
                  for (final function in ChatSidebarFunction.values)
                    _builtFunctions.contains(function)
                        ? panels[function.index]
                        : const SizedBox.shrink(),
                ],
              ),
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
    final groupedSummaries = ref.watch(
      chatGroupedConversationSummariesProvider,
    );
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
        groups: groupedSummaries,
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
