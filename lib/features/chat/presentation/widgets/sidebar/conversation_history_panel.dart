import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_animations.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/theme/app_ui_colors.dart';

import 'package:oh_my_llm/features/chat/domain/chat_conversation_groups.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/sidebar/grouped_conversation_list.dart';

/// 聊天页侧边历史面板，用于快速切换会话。
class ConversationHistoryPanel extends StatelessWidget {
  const ConversationHistoryPanel({
    required this.groups,
    required this.activeConversationId,
    required this.onCreateConversation,
    required this.onConversationSelected,
    super.key,
  });

  final List<ChatConversationSummaryGroup> groups;
  final String activeConversationId;
  final VoidCallback? onCreateConversation;
  final ValueChanged<String> onConversationSelected;

  @override
  /// 构建按时间分组的会话列表与新建入口。
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Tooltip(
            message: '新建对话',
            child: TextButton.icon(
              style: TextButton.styleFrom(
                minimumSize: const Size(
                  0,
                  AppInteractionSizes.standardVisualControl,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs,
                  vertical: AppSpacing.xxs,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onCreateConversation,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('新建对话'),
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Expanded(
            child: groups.isEmpty
                ? const Center(child: Text('还没有已保存的会话记录。'))
                : GroupedConversationList(
                    groups: groups,
                    itemBuilder: (context, conversation) {
                      final theme = Theme.of(context);
                      final isSelected =
                          conversation.id == activeConversationId;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 1),
                        // 背景与墨水在行内绘制，才会随条目一起受到列表视口裁剪。
                        child: AnimatedContainer(
                          duration: AppAnimations.quickTransition,
                          curve: AppAnimations.standardCurve,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? theme.uiColors.selection
                                : theme.uiColors.selection.withValues(alpha: 0),
                            borderRadius: BorderRadius.circular(AppRadii.sm),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Material(
                            type: MaterialType.transparency,
                            child: ListTile(
                              dense: true,
                              visualDensity: const VisualDensity(vertical: -1),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.sm,
                              ),
                              selected: isSelected,
                              selectedTileColor: Colors.transparent,
                              title: Tooltip(
                                message: conversation.resolvedTitle,
                                child: Text(
                                  conversation.resolvedTitle,
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontWeight: isSelected
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              onTap: () =>
                                  onConversationSelected(conversation.id),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
