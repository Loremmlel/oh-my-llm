import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_scroll_motion.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_message.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

/// 聊天页滚动与锚点管理器。
///
/// 封装消息列表的 [ItemScrollController] 和 [ItemPositionsListener]，
/// 以及「滚到底部」按钮和用户消息锚点的推导逻辑。
///
/// [showScrollToBottomNotifier] 和 [activeAnchorMessageIdNotifier] 用
/// [ValueNotifier] 暴露状态，消费方通过 [ValueListenableBuilder] 局部监听，
/// 避免滚动时高频触发宿主 [State] 的 [setState] 导致整页重建。
///
/// 宿主在 [State.initState] 里创建本对象并注册监听：
/// ```dart
/// _scroll = ChatScrollController();
/// _scroll.itemPositionsListener.itemPositions.addListener(
///   _scroll.handleVisibleItemsChanged,
/// );
/// ```
/// 并在 [State.dispose] 里反注册：
/// ```dart
/// _scroll.itemPositionsListener.itemPositions.removeListener(
///   _scroll.handleVisibleItemsChanged,
/// );
/// ```
class ChatScrollController {
  ChatScrollController();

  final ItemScrollController itemScrollController = ItemScrollController();
  final ItemPositionsListener itemPositionsListener =
      ItemPositionsListener.create();

  /// 当前是否需要显示「滚到底部」按钮。
  final ValueNotifier<bool> showScrollToBottomNotifier = ValueNotifier<bool>(
    false,
  );

  /// 当前高亮的用户消息锚点 ID。
  final ValueNotifier<String?> activeAnchorMessageIdNotifier =
      ValueNotifier<String?>(null);

  bool get showScrollToBottom => showScrollToBottomNotifier.value;
  String? get activeAnchorMessageId => activeAnchorMessageIdNotifier.value;

  String? _lastConversationId;
  String? _lastMessageId;
  List<ChatMessage> _latestMessages = const [];
  List<ChatMessage> _latestUserMessages = const [];
  List<int> _latestUserMessageIndexes = const [];
  Map<String, int> _latestMessageIndexById = const {};

  // 追底只取决于当前位置，不能沿用按钮的显隐迟滞。
  bool _isAtBottom = true;

  /// 是否已释放，防止 post-frame 回调在 dispose 后触发状态写入。
  bool _disposed = false;

  /// 释放持有的 [ValueNotifier] 资源，由宿主在 [State.dispose] 调用。
  void dispose() {
    _disposed = true;
    showScrollToBottomNotifier.dispose();
    activeAnchorMessageIdNotifier.dispose();
  }

  // ── 元数据缓存 ──────────────────────────────────────────────────────────────

  /// 缓存当前可见列表所需的索引信息，避免滚动监听里重复全量计算。
  void cacheVisibleMessageMetadata(
    List<ChatMessage> messages,
    List<ChatMessage> userMessages,
  ) {
    _latestMessages = messages;
    _latestUserMessages = userMessages;
    _latestMessageIndexById = <String, int>{
      for (var index = 0; index < messages.length; index += 1)
        messages[index].id: index,
    };
    _latestUserMessageIndexes = <int>[
      for (var index = 0; index < messages.length; index += 1)
        if (messages[index].role == ChatMessageRole.user) index,
    ];
  }

  // ── 滚动触发 ────────────────────────────────────────────────────────────────

  bool _resizing = false;
  late final ScrollPhysics physics = _ChatResizePhysics(
    () => _resizing && _isAtBottom,
  );

  /// 只补偿窗口改变的这一帧，避免流式正文增长或输入区展开触发追底。
  void markWindowResize() {
    _resizing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _resizing = false);
  }

  /// 打开会话时定位末尾；同一会话新增一轮且用户原先在底部时再定位一次。
  ///
  /// [lastMessageId] 来自 canonical 消息结构，流式正文增长不会改变它，因而
  /// 不会触发自动追底。
  void scheduleConversationScroll({
    required String conversationId,
    required String? lastMessageId,
    bool skipJumpToBottom = false,
  }) {
    final conversationChanged = _lastConversationId != conversationId;
    final messageTailChanged = _lastMessageId != lastMessageId;
    final wasAtBottom = _isAtBottom;
    if (conversationChanged || lastMessageId == null) _isAtBottom = true;
    _lastConversationId = conversationId;
    _lastMessageId = lastMessageId;
    if (skipJumpToBottom ||
        (!conversationChanged && (!messageTailChanged || !wasAtBottom))) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || !itemScrollController.isAttached) return;
      unawaited(scrollToBottom(jump: true));
    });
  }

  /// 自动定位只需对齐末条开头。手动到底即使减少动效也要对齐超长消息的末尾。
  Future<void> scrollToBottom({
    bool jump = false,
    bool reduceMotion = false,
  }) async {
    if (_latestMessages.isEmpty || !itemScrollController.isAttached) return;

    final targetIndex = _latestMessages.length - 1;
    if (jump) {
      itemScrollController.jumpTo(index: targetIndex, alignment: 0);
      _scheduleVisibleItemsSync();
      return;
    }

    // 离屏时没有可靠的末条高度。即时定位也要先挂载并测量，不能停在长消息开头。
    if (reduceMotion &&
        !itemPositionsListener.itemPositions.value.any(
          (item) => item.index == targetIndex,
        )) {
      final tailId = _latestMessages.last.id;
      itemScrollController.jumpTo(index: targetIndex);
      await WidgetsBinding.instance.endOfFrame;
      if (_disposed ||
          !itemScrollController.isAttached ||
          _latestMessages.lastOrNull?.id != tailId) {
        return;
      }
    }
    await _scrollToIndex(targetIndex, reduceMotion: reduceMotion);
    _scheduleVisibleItemsSync();
  }

  /// 滚动到某条指定消息。
  Future<void> scrollToMessage(
    String messageId, {
    bool reduceMotion = false,
  }) async {
    final targetIndex = _latestMessageIndexById[messageId];
    if (targetIndex == null || !itemScrollController.isAttached) return;

    await _scrollToIndex(targetIndex, reduceMotion: reduceMotion, anchor: 0.12);
  }

  Future<void> _scrollToIndex(
    int index, {
    required bool reduceMotion,
    double? anchor,
  }) async {
    final position = itemPositionsListener.itemPositions.value
        .where((item) => item.index == index)
        .firstOrNull;
    final alignment =
        anchor ??
        (position == null
            ? 0.0
            : 1 - (position.itemTrailingEdge - position.itemLeadingEdge));
    final distance = position == null
        ? null
        : position.itemLeadingEdge - alignment;
    final targetId = _latestMessages[index].id;
    await scrollToTarget(
      reduceMotion: reduceMotion,
      viewports: distance,
      jump: (remaining) async {
        itemScrollController.jumpTo(
          index: index,
          alignment: alignment + remaining,
        );
        // 先跳近时需要等虚拟列表发布新的可见位置，再计算最后一屏的滚动量。
        if (remaining != 0) await WidgetsBinding.instance.endOfFrame;
      },
      animate: (duration) async {
        if (_disposed ||
            !itemScrollController.isAttached ||
            _latestMessageIndexById[targetId] != index) {
          return;
        }
        await itemScrollController.scrollTo(
          index: index,
          alignment: alignment,
          duration: duration,
          curve: AppAnimations.standardCurve,
        );
      },
    );
  }

  // ── 可见性监听 ──────────────────────────────────────────────────────────────

  /// 根据当前可见项更新追底判定、「滚到底部」按钮和激活锚点。
  ///
  /// 通过 [ValueNotifier] 更新状态，消费方局部监听，不再触发宿主 setState。
  void handleVisibleItemsChanged() {
    if (_disposed || _latestMessages.isEmpty) return;

    final positions =
        itemPositionsListener.itemPositions.value
            .where((p) => p.index >= 0 && p.index < _latestMessages.length)
            .toList(growable: false)
          ..sort((l, r) => l.index.compareTo(r.index));

    final lastRealIndex = _latestMessages.length - 1;
    final lastItemPos = positions
        .where((p) => p.index == lastRealIndex)
        .firstOrNull;
    final edge = lastItemPos?.itemTrailingEdge ?? double.infinity;
    _isAtBottom = edge <= 1.01;
    final nextShowScrollToBottom =
        positions.isNotEmpty &&
        (showScrollToBottom ? !_isAtBottom : edge > 1.05);
    final nextActiveAnchorMessageId = _resolveActiveAnchorMessageId(positions);

    if (showScrollToBottom == nextShowScrollToBottom &&
        activeAnchorMessageId == nextActiveAnchorMessageId) {
      return;
    }

    showScrollToBottomNotifier.value = nextShowScrollToBottom;
    activeAnchorMessageIdNotifier.value = nextActiveAnchorMessageId;
  }

  /// 在主动滚动后补一次可见项同步，避免按钮状态滞后到下一次滚动事件。
  void _scheduleVisibleItemsSync() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || !itemScrollController.isAttached) return;
      handleVisibleItemsChanged();
    });
  }

  // ── 状态推导 ────────────────────────────────────────────────────────────────

  /// 根据当前可见消息位置推导出最合适的用户消息锚点。
  String? _resolveActiveAnchorMessageId(List<ItemPosition> positions) {
    if (_latestUserMessages.isEmpty || positions.isEmpty) return null;

    var bestVisibleAnchorId = '';
    var bestVisibleDistance = double.infinity;

    for (final position in positions) {
      final message = _latestMessages[position.index];
      if (message.role != ChatMessageRole.user) continue;

      final center = (position.itemLeadingEdge + position.itemTrailingEdge) / 2;
      final distance = (center - 0.5).abs();
      if (distance < bestVisibleDistance) {
        bestVisibleDistance = distance;
        bestVisibleAnchorId = message.id;
      }
    }

    if (bestVisibleAnchorId.isNotEmpty) return bestVisibleAnchorId;

    final firstVisibleIndex = positions.first.index;
    final lastVisibleIndex = positions.last.index;
    final nearestAboveIndex = _latestUserMessageIndexes.lastWhere(
      (index) => index <= firstVisibleIndex,
      orElse: () => -1,
    );
    if (nearestAboveIndex >= 0) return _latestMessages[nearestAboveIndex].id;

    final nearestBelowIndex = _latestUserMessageIndexes.firstWhere(
      (index) => index >= lastVisibleIndex,
      orElse: () => -1,
    );
    if (nearestBelowIndex >= 0) return _latestMessages[nearestBelowIndex].id;

    return _latestUserMessages.first.id;
  }
}

/// 在布局阶段保留贴底时的底部留白，连续拖动窗口也无需逐帧发起跳转。
class _ChatResizePhysics extends ScrollPhysics {
  const _ChatResizePhysics(this.pinBottom, {super.parent});

  final bool Function() pinBottom;

  @override
  _ChatResizePhysics applyTo(ScrollPhysics? ancestor) =>
      _ChatResizePhysics(pinBottom, parent: buildParent(ancestor));

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) {
    if (!isScrolling && pinBottom()) {
      final gap = oldPosition.maxScrollExtent - newPosition.pixels;
      return (newPosition.maxScrollExtent - gap)
          .clamp(newPosition.minScrollExtent, newPosition.maxScrollExtent)
          .toDouble();
    }
    return super.adjustPositionForNewDimensions(
      oldPosition: oldPosition,
      newPosition: newPosition,
      isScrolling: isScrolling,
      velocity: velocity,
    );
  }
}
