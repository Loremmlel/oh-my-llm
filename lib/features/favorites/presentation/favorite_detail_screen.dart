import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/navigation/app_destination.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_empty_state.dart';
import 'package:oh_my_llm/core/widgets/dialogs/app_confirm_dialog.dart';
import 'package:oh_my_llm/core/widgets/dialogs/app_text_input_dialog.dart';
import 'package:oh_my_llm/features/favorites/application/collections_controller.dart';
import 'package:oh_my_llm/features/favorites/application/favorite_source_conversation_command.dart';
import 'package:oh_my_llm/features/favorites/application/favorites_controller.dart';
import 'package:oh_my_llm/features/favorites/domain/models/favorite.dart';
import 'package:oh_my_llm/features/favorites/presentation/widgets/dialogs/move_favorites_dialog.dart';
import 'package:oh_my_llm/features/favorites/presentation/widgets/favorite_card.dart';

/// 单条收藏的详情页，展示完整对话内容。
///
/// 只接收 [favoriteId]（可能为 null/空），实体经 [favoriteByIdProvider]
/// 按 ID 读取；链接无效或收藏已删除时展示可返回的恢复状态。
/// 不保存任何 route 传入的 [Favorite] 镜像，避免陈旧数据。
class FavoriteDetailScreen extends ConsumerWidget {
  const FavoriteDetailScreen({required this.favoriteId, super.key});

  final String? favoriteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rawId = favoriteId?.trim() ?? '';
    final favorite = rawId.isEmpty
        ? null
        : ref.watch(favoriteByIdProvider(rawId));

    if (favorite == null) {
      final invalid = rawId.isEmpty;
      return _FavoriteDetailRecoveryPage(
        title: invalid ? '收藏链接无效' : '收藏不存在',
        description: invalid ? '链接中缺少有效的收藏 ID。' : '这条收藏可能已被删除。',
      );
    }

    final theme = Theme.of(context);
    final collections = ref.watch(collectionsProvider);
    final collectionById = {for (final c in collections) c.id: c};
    final collection = collectionById[favorite.collectionId];

    final hasSource = (favorite.sourceConversationId ?? '').trim().isNotEmpty;
    final sourceTitle = favorite.sourceConversationTitle?.trim() ?? '';

    return Scaffold(
      appBar: AppBar(
        title: Text(favorite.title ?? '收藏详情'),
        actions: [
          // 重命名/移动/删除收进溢出菜单，保持 AppBar 轻量。
          MenuAnchor(
            menuChildren: [
              MenuItemButton(
                onPressed: () => _showRenameDialog(context, ref, favorite),
                child: const Text('重命名'),
              ),
              MenuItemButton(
                onPressed: () => _showMoveDialog(context, ref, favorite),
                child: const Text('移动到收藏夹'),
              ),
              MenuItemButton(
                style: MenuItemButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
                onPressed: () => _confirmDelete(context, ref, favorite),
                child: const Text('删除'),
              ),
            ],
            builder: (context, controller, child) => IconButton(
              onPressed: () => controller.open(),
              tooltip: '更多操作',
              icon: const Icon(Icons.more_vert),
            ),
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        // 宽屏限宽可读宽度，窄屏由 ConstrainedBox 自然占满父宽。
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppContentWidths.readable,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ── 来源对话主操作 ────────────────────────────────────────
                OutlinedButton.icon(
                  onPressed: hasSource
                      ? () => _goToConversation(context, ref, favorite)
                      : null,
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  label: const Text('查看来源对话'),
                ),
                if (!hasSource)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '这条收藏没有关联的来源对话。',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else if (sourceTitle.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      sourceTitle,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                const SizedBox(height: 12),
                FavoriteCard(
                  favorite: favorite,
                  collectionName: collection?.name,
                  onCollectionTap: collection == null
                      ? null
                      : () => _openCollection(context, collection.id),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openCollection(BuildContext context, String collectionId) {
    // 详情页挂在根导航上，跳回壳层内的收藏夹列表应走 goNamed 避免重复压栈壳层。
    context.goNamed(
      AppRouteName.favoriteCollectionItems,
      pathParameters: {AppRouteParameter.collectionId: collectionId},
    );
  }

  Future<void> _showRenameDialog(
    BuildContext context,
    WidgetRef ref,
    Favorite favorite,
  ) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => AppTextInputDialog(
        title: '重命名收藏',
        decoration: const InputDecoration(
          labelText: '自定义标题',
          hintText: '留空则使用消息摘要',
          isDense: true,
          border: OutlineInputBorder(),
        ),
        confirmLabel: '确认',
        initialValue: favorite.title ?? '',
      ),
    );

    if (!context.mounted || result == null) return;
    final trimmed = result.trim();
    // 变更后由 favoriteByIdProvider 随 revision 重读，页面无需本地同步。
    ref
        .read(favoritesLibraryProvider.notifier)
        .rename(favorite.id, trimmed.isEmpty ? null : trimmed);
  }

  Future<void> _showMoveDialog(
    BuildContext context,
    WidgetRef ref,
    Favorite favorite,
  ) async {
    final targetCollectionId = await showDialog<String>(
      context: context,
      builder: (context) => const MoveFavoritesDialog(),
    );
    if (targetCollectionId == null || !context.mounted) return;

    // 移动成功后留在详情页；所属收藏夹随 revision 重读自动更新。
    ref.read(favoritesLibraryProvider.notifier).moveMany({
      favorite.id,
    }, targetCollectionId: targetCollectionId);
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Favorite favorite,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => const AppConfirmDialog(
        title: '删除收藏',
        message: '确定要删除这条收藏记录吗？',
        confirmLabel: '删除',
      ),
    );

    if (context.mounted && confirmed == true) {
      ref.read(favoritesLibraryProvider.notifier).remove(favorite.id);
      if (context.mounted) context.pop();
    }
  }

  void _goToConversation(
    BuildContext context,
    WidgetRef ref,
    Favorite favorite,
  ) {
    ref.read(favoriteSourceConversationCommandProvider)(
      conversationId: favorite.sourceConversationId!,
      assistantMessageId: favorite.sourceAssistantMessageId,
    );
    context.go(AppDestination.chat.path);
  }
}

/// 收藏详情恢复页：参数无效或收藏不存在时的可返回页面级状态。
class _FavoriteDetailRecoveryPage extends StatelessWidget {
  const _FavoriteDetailRecoveryPage({
    required this.title,
    required this.description,
  });

  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final router = GoRouter.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('收藏详情')),
      body: AppEmptyState(
        icon: Icons.bookmark_remove_rounded,
        title: title,
        description: description,
        action: FilledButton(
          onPressed: () {
            if (router.canPop()) {
              router.pop();
            } else {
              router.go(AppDestination.favorites.path);
            }
          },
          child: const Text('返回收藏列表'),
        ),
      ),
    );
  }
}
