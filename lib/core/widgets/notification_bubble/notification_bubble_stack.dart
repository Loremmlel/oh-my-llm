import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/notification_bubble/notification_bubble.dart';
import 'package:oh_my_llm/core/widgets/notification_bubble/notification_bubble_data.dart';
import 'package:oh_my_llm/core/widgets/notification_bubble/notification_bubble_provider.dart';

/// 全局通知气泡堆叠容器。
///
/// 在 [MaterialApp.builder] 中作为 Overlay 层插入，始终悬浮于右上角。
/// 最多同时可见 3 条，新通知将旧通知向下挤。
class NotificationBubbleStack extends ConsumerStatefulWidget {
  const NotificationBubbleStack({super.key});

  @override
  ConsumerState<NotificationBubbleStack> createState() =>
      _NotificationBubbleStackState();
}

class _NotificationBubbleStackState
    extends ConsumerState<NotificationBubbleStack> {
  final GlobalKey<AnimatedListState> _listKey = GlobalKey<AnimatedListState>();

  @override
  Widget build(BuildContext context) {
    // 列表保持挂载，最后一项也能完成退出。每次变化按顺序更新列表索引。
    final bubbles = ref.watch(notificationBubblesProvider);
    ref.listen(notificationBubblesProvider, (previous, next) {
      _syncLists(previous ?? const [], next);
    });
    final topPadding = MediaQuery.paddingOf(context).top + 8;

    return Positioned(
      top: topPadding,
      right: 8,
      child: SizedBox(
        width: _bubbleWidth(MediaQuery.sizeOf(context).width),
        child: IgnorePointer(
          ignoring: bubbles.isEmpty,
          child: AnimatedList(
            key: _listKey,
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            initialItemCount: bubbles.length,
            itemBuilder: (context, index, animation) =>
                _buildItem(bubbles[index], animation),
          ),
        ),
      ),
    );
  }

  // ── AnimatedList 同步 ──────────────────────────────────────────

  /// 对比新旧列表，调用 insertItem / removeItem 驱动动画。
  ///
  /// 先处理移除（倒序遍历避免索引错位），再处理插入——因为同一
  /// 步骤内 insert+remove 发生在不同索引时，倒序移除保证索引稳定。
  void _syncLists(
    List<NotificationBubbleData> oldList,
    List<NotificationBubbleData> newList,
  ) {
    final listState = _listKey.currentState;
    if (listState == null) return;

    final oldIds = oldList.map((d) => d.id).toList();
    final newIds = newList.map((d) => d.id).toList();
    final oldIdSet = oldIds.toSet();
    final newIdSet = newIds.toSet();

    // 倒序移除：从后往前删除，避免索引错位。
    for (var i = oldIds.length - 1; i >= 0; i -= 1) {
      if (!newIdSet.contains(oldIds[i])) {
        listState.removeItem(
          i,
          (context, animation) =>
              _buildItem(oldList[i], animation, exiting: true),
          duration: AppAnimations.resolve(context, AppAnimations.overlayExit),
        );
      }
    }

    // 正序插入。
    for (var i = 0; i < newIds.length; i += 1) {
      if (!oldIdSet.contains(newIds[i])) {
        listState.insertItem(
          i,
          duration: AppAnimations.resolve(context, AppAnimations.overlayEnter),
        );
      }
    }
  }

  Widget _buildItem(
    NotificationBubbleData data,
    Animation<double> animation, {
    bool exiting = false,
  }) {
    // removeItem 已从当前值反向播放，沿用同一补间保证进入中途关闭不跳帧。
    final progress = animation.drive(
      CurveTween(curve: AppAnimations.standardCurve),
    );
    final item = FadeTransition(
      opacity: progress,
      child: AnimatedBuilder(
        animation: progress,
        builder: (context, child) => Transform.translate(
          offset: Offset(24 * (1 - progress.value), 0),
          child: child,
        ),
        child: NotificationBubbleContent(
          key: ValueKey(data.id),
          data: data,
          onDismiss: () => _onDismiss(data.id),
        ),
      ),
    );
    if (!exiting) return item;
    return IgnorePointer(
      child: ExcludeFocus(child: ExcludeSemantics(child: item)),
    );
  }

  // ── 关闭回调 ────────────────────────────────────────────────────

  void _onDismiss(String id) {
    ref.read(notificationBubblesProvider.notifier).dismiss(id);
  }

  // ── 宽度计算 ────────────────────────────────────────────────────

  /// 气泡宽度 = 屏幕宽度的 50%，上限 320px。
  ///
  /// 小屏设备（≤360px）改用 90% 宽度以保证可读性。
  double _bubbleWidth(double screenWidth) {
    if (screenWidth <= 360) {
      return screenWidth * 0.9;
    }
    final half = screenWidth * 0.5;
    return half > 320 ? 320 : half;
  }
}
