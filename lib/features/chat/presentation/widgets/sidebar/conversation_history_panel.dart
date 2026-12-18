import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/theme/app_typography.dart';
import 'package:oh_my_llm/core/widgets/app_empty_state.dart';
import 'package:oh_my_llm/core/widgets/app_grouped_list.dart';
import 'package:oh_my_llm/core/widgets/app_selectable_surface.dart';
import 'package:oh_my_llm/features/chat/domain/chat_conversation_groups.dart';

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
                ? const AppEmptyState(
                    icon: Icons.history_rounded,
                    title: '还没有已保存的会话记录。',
                  )
                : AppGroupedList(
                    groups: groups.map(
                      (g) => (title: g.bucket.label, items: g.conversations),
                    ),
                    itemBuilder: (context, conversation) {
                      final isSelected =
                          conversation.id == activeConversationId;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 1),
                        // 背景与墨水在行内绘制，才会随条目一起受到列表视口裁剪。
                        child: AppSelectableSurface(
                          selected: isSelected,
                          borderRadius: BorderRadius.circular(AppRadii.sm),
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
                                  fontWeight: Theme.of(context).appTypography
                                      .weight(
                                        isSelected
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                      ),
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            onTap: () =>
                                onConversationSelected(conversation.id),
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
