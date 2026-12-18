import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smooth_markdown/flutter_smooth_markdown.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/theme/app_typography.dart';
import 'package:oh_my_llm/core/widgets/reading_markdown_style.dart';
import 'package:oh_my_llm/core/widgets/streaming_markdown_view.dart';

/// 只对已完成的长回复分块。整个回复仍是外层消息列表的一项、一个选区。
class ChatReplyMarkdown extends StatefulWidget {
  ChatReplyMarkdown({required this.content, required this.showEnd})
    : super(key: ValueKey(content));

  final String content;
  final bool showEnd;

  static const minLength = 1000;

  @override
  State<ChatReplyMarkdown> createState() => _ChatReplyMarkdownState();
}

class _ChatReplyMarkdownState extends State<ChatReplyMarkdown> {
  static final _cache = MarkdownParseCache(maxSize: 20);
  static const _prefetch = 240.0;
  // 小幅滚动合并起来，快速滚动时分散新段落的字形测量开销。
  static const _extendStep = 48.0;
  final _selection = SmoothSelectionController();
  final _paragraphs = _ReplySelectionDelegate();
  final _offset = ViewportOffset.zero();
  late final _blocks = _parse();
  final _extent = ValueNotifier(0.0);
  ScrollPosition? _position;
  bool _reverse = false;
  Future<void>? _pendingSelection;

  // 先解析完整文档，保留代码围栏、引用、嵌套列表等节点的上下文。
  // 顶层列表按项拆开，延续有序列表编号及原来的项间距。
  List<({MarkdownNode node, bool continuation})> _parse() {
    final source = normalizeLatexLikeTextForDisplay(widget.content);
    var nodes = _cache.get(source);
    if (nodes == null) {
      nodes = MarkdownParser().parse(source);
      _cache.put(source, nodes);
    }
    return [
      for (final node in nodes)
        if (node is ListNode && node.items.length > 1)
          for (var i = 0; i < node.items.length; i++)
            (
              node: node.copyWith(
                items: [node.items[i]],
                startIndex: node.startIndex + i,
              ),
              continuation: i > 0,
            )
        else
          (node: node, continuation: false),
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (_position != position) {
      _position?.removeListener(_extend);
      _position = position?..addListener(_extend);
    }
    // 按索引定位时，中心消息上方的列表从下往上生长。追加块应远离锚点。
    final sliver = context.findAncestorRenderObjectOfType<RenderSliverList>();
    _reverse = sliver?.constraints.growthDirection == GrowthDirection.reverse;
    if (position == null) {
      _extent.value = double.infinity;
      return;
    }
    // 调整窗口、收起输入区时可能没有滚动事件。首批至少铺满窗口可用高度。
    final window = MediaQuery.sizeOf(context).height;
    final viewport = position.hasViewportDimension
        ? position.viewportDimension
        : 0.0;
    final past = _reverse ? -position.pixels : position.pixels;
    final initial =
        math.max(window, viewport + _prefetch) + math.max(0.0, past);
    _extent.value = math.max(_extent.value, initial);
  }

  void _extend() {
    if (widget.showEnd || !_extent.value.isFinite) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || box.size.height < _extent.value) return;
    final position = _position!;
    final viewport = RenderAbstractViewport.of(box);
    final edge = viewport.getOffsetToReveal(box, _reverse ? 1 : 0).offset;
    final past = _reverse ? edge - position.pixels : position.pixels - edge;
    final needed = past + position.viewportDimension;
    final next = needed + _prefetch;
    if (next - _extent.value >= _extendStep) {
      _extent.value = next;
    }
  }

  @override
  void dispose() {
    _position?.removeListener(_extend);
    _extent.dispose();
    _offset.dispose();
    _paragraphs.dispose();
    super.dispose();
  }

  void _selectAll(SelectionChangedCause cause) {
    if (_pendingSelection != null) return;
    if (!_extent.value.isFinite || widget.showEnd) {
      _selection.selectAll(cause);
      return;
    }
    _pendingSelection = _layoutAndSelectAll(cause);
  }

  Future<void> _layoutAndSelectAll(SelectionChangedCause cause) async {
    _extent.value = double.infinity;
    // 新块在布局期间挂载，选区在该帧的帧尾才合并注册项，下一帧再派发全选。
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) _selection.selectAll(cause);
    _pendingSelection = null;
  }

  Future<void> _copySelection() async {
    if (_pendingSelection != null) await _pendingSelection;
    if (!mounted) return;
    final content = _paragraphs.getSelectedContent();
    if (content != null) {
      await Clipboard.setData(ClipboardData(text: content.plainText));
    }
  }

  @override
  Widget build(BuildContext context) {
    final full = widget.showEnd || MediaQuery.accessibleNavigationOf(context);
    return ReadingMarkdownMaterial(
      child: Actions(
        actions: {
          SelectAllTextIntent: CallbackAction<SelectAllTextIntent>(
            onInvoke: (intent) => _selectAll(intent.cause),
          ),
          CopySelectionTextIntent: CallbackAction<CopySelectionTextIntent>(
            onInvoke: (_) => _copySelection(),
          ),
        },
        child: SmoothSelectionRegion(
          controller: _selection,
          contextMenuBuilder: (context, region) =>
              readingMarkdownContextMenuBuilder(
                context,
                region,
                onSelectAll: () => _selectAll(SelectionChangedCause.toolbar),
              ),
          child: SelectionContainer(
            delegate: _paragraphs,
            child: ValueListenableBuilder<double>(
              valueListenable: _extent,
              builder: (context, extent, child) => ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: full ? double.infinity : extent,
                ),
                child: child,
              ),
              child: _buildBlocks(context),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBlocks(BuildContext context) {
    final style = readingMarkdownStyle(
      Theme.of(context),
      fontSize: ReadingFontSizeScope.readingOf(context),
    );
    final renderer = MarkdownRenderer(styleSheet: style);
    // SliverList 按真实高度填满已读区和预取区，默认给每块单独的 RepaintBoundary。
    return _ReplyViewport(
      offset: _offset,
      axisDirection: _reverse ? AxisDirection.up : AxisDirection.down,
      scrollCacheExtent: const ScrollCacheExtent.pixels(0),
      slivers: [
        SliverList.builder(
          itemCount: _blocks.length,
          itemBuilder: (context, index) {
            final i = _reverse ? _blocks.length - index - 1 : index;
            final block = _blocks[i];
            final gap = i == 0 || block.continuation
                ? 0.0
                : style.blockSpacing ?? 16.0;
            return Padding(
              padding: EdgeInsets.only(top: gap),
              child: renderer.render([
                block.node,
              ], context: const MarkdownRenderContext(selectable: true)),
            );
          },
        ),
      ],
    );
  }
}

// 本视口只按高度限制块的挂载范围，真正的滚动偏移归外层消息列表所有。
// 键盘焦点及 ensureVisible 定位段落时也必须返回外层坐标。
class _ReplyViewport extends ShrinkWrappingViewport {
  const _ReplyViewport({
    required super.offset,
    required super.axisDirection,
    required super.scrollCacheExtent,
    required super.slivers,
  });

  @override
  RenderShrinkWrappingViewport createRenderObject(BuildContext context) =>
      _RenderReplyViewport(
        offset: offset,
        axisDirection: axisDirection,
        crossAxisDirection: Viewport.getDefaultCrossAxisDirection(
          context,
          axisDirection,
        ),
        scrollCacheExtent: scrollCacheExtent,
      );
}

class _RenderReplyViewport extends RenderShrinkWrappingViewport {
  _RenderReplyViewport({
    required super.offset,
    required super.axisDirection,
    required super.crossAxisDirection,
    required super.scrollCacheExtent,
  });

  @override
  RevealedOffset getOffsetToReveal(
    RenderObject target,
    double alignment, {
    Rect? rect,
    Axis? axis,
  }) {
    final viewport = RenderAbstractViewport.maybeOf(parent);
    return viewport?.getOffsetToReveal(
          target,
          alignment,
          rect: rect,
          axis: axis,
        ) ??
        super.getOffsetToReveal(target, alignment, rect: rect, axis: axis);
  }
}

/// Flutter 默认把不同段落的选中文本直接拼接。同一行的列表标号和正文仍应相连。
class _ReplySelectionDelegate extends StaticSelectionContainerDelegate {
  static final _overlay = RegExp(r'^\u00a0+$');

  @override
  SelectedContent? getSelectedContent() {
    final buffer = StringBuffer();
    double? lastTop;
    for (final selectable in selectables) {
      final text = selectable.getSelectedContent()?.plainText;
      if (text == null || text.isEmpty || _overlay.hasMatch(text)) continue;
      final top = MatrixUtils.transformPoint(
        getTransformFrom(selectable),
        Offset.zero,
      ).dy;
      if (lastTop != null && top > lastTop) buffer.writeln();
      buffer.write(text);
      lastTop = top;
    }
    return buffer.isEmpty
        ? null
        : SelectedContent(plainText: buffer.toString());
  }
}
