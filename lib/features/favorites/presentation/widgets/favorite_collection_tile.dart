import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/utils/app_utils.dart';
import 'package:oh_my_llm/features/favorites/domain/models/favorite_collection_summary.dart';

/// 打开当前聚焦卡片上下文菜单的内部 intent；
/// 由 Menu key 与 Shift+F10 触发，作为鼠标右键的键盘等价操作。
class _OpenTileMenuIntent extends Intent {
  const _OpenTileMenuIntent();
}

/// 收藏夹总览网格中的单张收藏夹卡片。
///
/// 卡片高度由网格按内容和字号统一分配；普通卡片提供点击/Enter 打开与右键、长按、Menu key
/// 呼出的管理菜单；系统收藏夹只保留低调的身份标识，不提供任何管理操作。
class FavoriteCollectionTile extends StatefulWidget {
  const FavoriteCollectionTile({
    required this.summary,
    required this.onOpen,
    this.onRename,
    this.onDelete,
    this.autofocus = false,
    super.key,
  });

  final FavoriteCollectionSummary summary;

  /// 打开该收藏夹的浏览页。
  final VoidCallback onOpen;

  /// 发起重命名；为 null 时菜单不提供该项。
  final VoidCallback? onRename;

  /// 发起删除；为 null 时菜单不提供该项。
  final VoidCallback? onDelete;

  /// 新建完成后由网格对目标卡片置 true，让新卡获得可见焦点。
  final bool autofocus;

  @override
  State<FavoriteCollectionTile> createState() => _FavoriteCollectionTileState();
}

class _FavoriteCollectionTileState extends State<FavoriteCollectionTile> {
  final _menuKey = GlobalKey<PopupMenuButtonState<VoidCallback>>();

  /// 长按回调不带坐标，记录按下位置让长按与右键都从触点打开。
  Offset _pointerDownPosition = Offset.zero;

  bool get _hasMenu =>
      widget.summary.collection.isSystem == false &&
      (widget.onRename != null || widget.onDelete != null);

  /// 两个锚点共用的菜单项。
  List<PopupMenuEntry<VoidCallback>> _menuItems() => [
    if (widget.onRename != null)
      PopupMenuItem(value: widget.onRename, child: const Text('重命名')),
    if (widget.onDelete != null)
      PopupMenuItem(value: widget.onDelete, child: const Text('删除收藏夹')),
  ];

  Future<void> _openCardMenuAt(Offset position) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final point = overlay.globalToLocal(position);
    final action = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromRect(
        point & Size.zero,
        Offset.zero & overlay.size,
      ),
      popUpAnimationStyle: AppAnimations.menuStyle(context),
      items: _menuItems(),
    );
    if (mounted) action?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final collection = widget.summary.collection;
    final isSystem = collection.isSystem;

    final card = Listener(
      onPointerDown: (event) => _pointerDownPosition = event.position,
      child: Tooltip(
        message: collection.name,
        child: Card(
          margin: EdgeInsets.zero,
          elevation: 0,
          color: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.md),
            side: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
          child: InkWell(
            autofocus: widget.autofocus,
            onTap: widget.onOpen,
            onLongPress: _hasMenu
                ? () => _openCardMenuAt(_pointerDownPosition)
                : null,
            onSecondaryTapUp: _hasMenu
                ? (details) => _openCardMenuAt(details.globalPosition)
                : null,
            borderRadius: BorderRadius.circular(AppRadii.md),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        isSystem
                            ? Icons.folder_special_outlined
                            : Icons.folder_outlined,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const Spacer(),
                      if (_hasMenu)
                        PopupMenuButton<VoidCallback>(
                          key: _menuKey,
                          popUpAnimationStyle: AppAnimations.menuStyle(context),
                          tooltip: '更多操作',
                          icon: const Icon(Icons.more_vert),
                          style: IconButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          itemBuilder: (_) => _menuItems(),
                          onSelected: (action) => action(),
                        ),
                    ],
                  ),
                  Text(
                    collection.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge,
                  ),
                  if (isSystem)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xxs),
                      child: Text(
                        '系统',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  const Spacer(),
                  Text(
                    '${widget.summary.itemCount} 项收藏',
                    style: theme.textTheme.bodyMedium,
                  ),
                  Text(
                    formatDateOnly(widget.summary.recentAssignedAt),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (!_hasMenu) {
      return card;
    }

    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.contextMenu): _OpenTileMenuIntent(),
        SingleActivator(LogicalKeyboardKey.f10, shift: true):
            _OpenTileMenuIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _OpenTileMenuIntent: CallbackAction<_OpenTileMenuIntent>(
            onInvoke: (_) {
              // 键盘等价操作与按钮同锚点，菜单在可见按钮处弹出。
              _menuKey.currentState?.showButtonMenu();
              return null;
            },
          ),
        },
        child: card,
      ),
    );
  }
}
