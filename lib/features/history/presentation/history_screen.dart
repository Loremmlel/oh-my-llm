import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/navigation/app_destination.dart';
import 'package:oh_my_llm/app/shell/app_shell_scaffold.dart';
import 'package:oh_my_llm/core/widgets/dialogs/app_confirm_dialog.dart';
import 'package:oh_my_llm/core/widgets/dialogs/rename_conversation_dialog.dart';
import 'package:oh_my_llm/core/widgets/pagination/app_paginated_list_shell.dart';
import 'package:oh_my_llm/core/widgets/pagination/app_pagination_state.dart';
import 'package:oh_my_llm/features/chat/application/history/history_pagination_controller.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_controller.dart';
import 'package:oh_my_llm/features/chat/domain/chat_conversation_groups.dart';
import 'package:oh_my_llm/features/chat/domain/history_pagination_state.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_conversation_summary.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/sidebar/grouped_conversation_list.dart';
import 'package:oh_my_llm/features/history/presentation/widgets/empty_history_view.dart';
import 'package:oh_my_llm/features/history/presentation/widgets/history_conversation_tile.dart';
import 'package:oh_my_llm/features/history/presentation/widgets/history_toolbar.dart';

/// History 页 route query 的解析结果。
///
/// 只做原始 query 参数到可空数值的提取；数值校验与页码夹取统一由
/// controller 的 [HistoryPaginationController.loadRoute] 处理。
/// route 是 page/pageSize/keyword 的可序列化唯一 owner。
class HistoryBrowseRouteQuery extends Equatable {
  const HistoryBrowseRouteQuery({this.page, this.pageSize, this.keyword = ''});

  factory HistoryBrowseRouteQuery.fromQueryParameters(
    Map<String, String> params,
  ) {
    return HistoryBrowseRouteQuery(
      page: int.tryParse(params[AppRouteParameter.page] ?? ''),
      pageSize: int.tryParse(params[AppRouteParameter.pageSize] ?? ''),
      keyword: params[AppRouteParameter.q] ?? '',
    );
  }

  /// URL 显式提供的页码；缺失表示回退第 1 页（由运行时处理）。
  final int? page;

  /// URL 显式提供的容量；缺失或非法时运行时回退持久化偏好。
  final int? pageSize;

  /// 搜索关键词；URL 编码由 Uri 层负责解码。
  final String keyword;

  /// 以解析后的实际窗口构建可序列化 query 参数；空关键词省略 q。
  Map<String, String> toQueryParameters({
    required int resolvedPage,
    required int resolvedPageSize,
  }) {
    return {
      AppRouteParameter.page: '$resolvedPage',
      AppRouteParameter.pageSize: '$resolvedPageSize',
      if (keyword.trim().isNotEmpty) AppRouteParameter.q: keyword,
    };
  }

  @override
  List<Object?> get props => [page, pageSize, keyword];
}

/// Chat read model 的历史对话页入口，支持搜索、批量选择、删除和重命名。
///
/// History 允许依赖 Chat 的 query、pagination 和 selection application API；详细
/// ownership 见同目录 README，不应将其误拆为独立数据域。
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({
    super.key,
    this.routeQuery = const HistoryBrowseRouteQuery(),
  });

  /// 当前 location 解析出的浏览窗口；route 是窗口参数的唯一 writer。
  final HistoryBrowseRouteQuery routeQuery;

  /// 搜索输入防抖时长，避免每次按键都触发分页重置。
  static const searchDebounce = Duration(milliseconds: 300);

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

/// 历史页 UI 层：负责搜索输入与当前页选择；分页窗口由
/// [HistoryPaginationController] 持有，布局交给共享的
/// [AppPaginatedListShell]（固定底部分页栏 + 独立滚动列表）。
class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  late final TextEditingController _searchController;
  late final FocusNode _keyboardFocusNode;
  Timer? _searchDebounceTimer;

  /// 当前页选择集合；翻页、容量变化、搜索生效前清空。
  final Set<String> _selectedConversationIds = <String>{};
  bool _selectionRequested = false;

  /// Shift 区间选择的锚点；只在当前页内有效。
  String? _selectionAnchorId;

  bool get _selectionMode =>
      _selectionRequested || _selectedConversationIds.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _keyboardFocusNode = FocusNode(skipTraversal: true);
    // route 是初始化的唯一入口；provider 不允许在 widget 生命周期内同步
    // 修改，统一推迟到首帧后按 location 恢复浏览窗口。
    _scheduleSyncFromRoute(widget.routeQuery);
  }

  @override
  void didUpdateWidget(HistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 外部导航（前进/后退/新深链）改变 query 时重新加载；
    // 自身 mutation 触发的 replace 回声与当前窗口一致，直接跳过。
    if (widget.routeQuery != oldWidget.routeQuery) {
      _scheduleSyncFromRoute(widget.routeQuery);
    }
  }

  void _scheduleSyncFromRoute(HistoryBrowseRouteQuery query) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncFromRoute(query);
    });
  }

  /// 把 route query 应用到分页 controller。
  ///
  /// 已初始化且窗口与 query 一致时视为自身 replace 的回声，不再重复查询。
  void _syncFromRoute(HistoryBrowseRouteQuery query) {
    final state = ref.read(historyPaginationProvider);
    final sameAsCurrent =
        state.isInitialized &&
        (query.page == null || query.page == state.currentPage) &&
        (query.pageSize == null || query.pageSize == state.pageSize) &&
        query.keyword.trim() == state.keyword;
    if (sameAsCurrent) return;

    // 外部导航改变窗口时旧窗口的选中在新窗口不可见，先清空再加载。
    _prepareForWindowChange();
    unawaited(
      _awaitLoadAndSyncRoute(
        ref
            .read(historyPaginationProvider.notifier)
            .loadRoute(
              page: query.page ?? 1,
              pageSize: query.pageSize,
              keyword: query.keyword,
            ),
      ),
    );
  }

  /// 等待一次窗口加载结束后按三态结论收尾 route。
  ///
  /// `committed`：以新 committed 窗口 canonicalize 地址（含越界页夹取）。
  /// `failed`：controller 保留最后成功窗口，replace 把地址恢复为其 canonical
  /// 形式（初次深链失败时即默认窗口）。
  /// `ignored`：本调用不拥有提交权（no-op / 被更新目标超越 / dispose），
  /// 地址让更新的请求接管，不做 route mutation。
  Future<void> _awaitLoadAndSyncRoute(
    Future<HistoryWindowLoadOutcome> load,
  ) async {
    final outcome = await load;
    if (!mounted || outcome == HistoryWindowLoadOutcome.ignored) return;
    _replaceRouteLocation();
  }

  /// mutation 后以 replace 更新当前 location，避免堆叠历史记录。
  ///
  /// 关键词与窗口数值一律取 controller 当前状态；replace 后 builder 以
  /// 新 location 重建本页，回声经 [_syncFromRoute] 的一致性检查跳过。
  void _replaceRouteLocation() {
    if (!mounted) return;
    // 顶层页面保活时，用户切到其他分支后迟到的加载结果不得改写当前路由。
    final currentPath = GoRouter.maybeOf(context)?.state.uri.path;
    if (currentPath != null && currentPath != AppDestination.history.path) {
      return;
    }
    final state = ref.read(historyPaginationProvider);
    final uri = Uri(
      path: AppDestination.history.path,
      queryParameters: HistoryBrowseRouteQuery(keyword: state.keyword)
          .toQueryParameters(
            resolvedPage: state.currentPage,
            resolvedPageSize: state.pageSize,
          ),
    );
    context.replace(uri.toString());
  }

  @override
  void dispose() {
    _searchDebounceTimer?.cancel();
    _searchController.dispose();
    _keyboardFocusNode.dispose();
    super.dispose();
  }

  // ── 构建 ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    // 每次写操作（create/rename/delete）后重建；分页 controller 内部
    // 已按数据库真实结果修正窗口，revision 变化不会丢弃已加载数据。
    ref.watch(chatHistoryRevisionProvider);

    final paginationState = ref.watch(historyPaginationProvider);

    return KeyboardListener(
      focusNode: _keyboardFocusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: AppShellScaffold(
        currentDestination: AppDestination.history,
        title: '历史对话',
        // 选择态是页面本地返回目标：系统返回优先清选择，而不是直接退回对话页。
        hasLocalBackTarget: _selectionMode,
        onLocalBack: _clearSelection,
        body: AppPaginatedListShell(
          header: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: HistoryToolbar(
              mode: _selectionMode
                  ? HistoryToolbarMode.selection
                  : HistoryToolbarMode.search,
              searchController: _searchController,
              onNewConversation: () async {
                await ref
                    .read(chatSessionsProvider.notifier)
                    .createConversation();
                if (context.mounted) {
                  AppShellHost.openChat(
                    context,
                    returnDestination: AppDestination.history,
                  );
                }
              },
              onEnterSelection: () =>
                  setState(() => _selectionRequested = true),
              selectedCount: _selectedConversationIds.length,
              hasConversations: paginationState.hasAnyConversations,
              onSearchChanged: _handleSearchChanged,
              onSearchCleared: _handleSearchCleared,
              onSelectCurrentPage: _selectCurrentPage,
              onClearSelection: _clearSelection,
              onDeletePressed: _selectedConversationIds.isEmpty
                  ? null
                  : _confirmDeleteSelected,
              onExitSelection: _clearSelection,
            ),
          ),
          paginationState: AppPaginationState(
            currentPage: paginationState.currentPage,
            pageSize: paginationState.pageSize,
            totalItems: paginationState.totalItems,
            isBusy: paginationState.isLoading,
          ),
          pageIdentity:
              '${paginationState.keyword} '
              '${paginationState.currentPage} '
              '${paginationState.pageSize}',
          initialLoading: !paginationState.isInitialized,
          error: paginationState.errorMessage,
          onRetry: paginationState.errorMessage == null
              ? null
              : () => _awaitLoadAndSyncRoute(
                  ref.read(historyPaginationProvider.notifier).retry(),
                ),
          onPageChanged: (page) {
            _prepareForWindowChange();
            unawaited(
              _awaitLoadAndSyncRoute(
                ref.read(historyPaginationProvider.notifier).goToPage(page),
              ),
            );
          },
          onPageSizeChanged: (size) {
            _prepareForWindowChange();
            unawaited(
              _awaitLoadAndSyncRoute(
                ref.read(historyPaginationProvider.notifier).setPageSize(size),
              ),
            );
          },
          bodyBuilder: (context, scrollController) => _buildConversationList(
            context,
            paginationState,
            scrollController,
          ),
        ),
      ),
    );
  }

  Widget _buildConversationList(
    BuildContext context,
    HistoryPaginationState paginationState,
    ScrollController scrollController,
  ) {
    if (paginationState.conversations.isEmpty &&
        !paginationState.isLoading &&
        paginationState.isInitialized) {
      return EmptyHistoryView(
        hasConversations: paginationState.hasAnyConversations,
        searchKeyword: _searchController.text,
        onClearSearch: _handleSearchCleared,
      );
    }

    final groups = groupConversationSummariesByUpdatedAt(
      paginationState.conversations,
    );

    return GroupedConversationList(
      groups: groups,
      scrollController: scrollController,
      // 与收藏夹内容页一致：整页列表自带滚动区边距，不再依赖外层容器。
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      itemBuilder: (context, conversation) {
        return Padding(
          padding: EdgeInsets.zero,
          child: HistoryConversationTile(
            conversation: conversation,
            selected: _selectedConversationIds.contains(conversation.id),
            selectionMode: _selectionMode,
            contextMenuKey: GlobalObjectKey('history-tile-${conversation.id}'),
            onTap: () => _handleRowTap(conversation),
            onLongPress: () => _toggleSelectionWithAnchor(conversation.id),
            onSelectRequested: () =>
                _toggleSelectionWithAnchor(conversation.id),
            onRenameRequested: () =>
                _showRenameDialog(conversation: conversation),
            onDeleteRequested: () => _confirmDeleteSingle(conversation.id),
          ),
        );
      },
    );
  }

  // ── 选择 ─────────────────────────────────────────────────────────────────

  void _handleRowTap(ChatConversationSummary conversation) {
    final keyboard = HardwareKeyboard.instance;
    if (_selectionMode ||
        keyboard.isControlPressed ||
        keyboard.isShiftPressed) {
      if (keyboard.isShiftPressed && _selectionAnchorId != null) {
        _selectRangeTo(conversation.id);
        return;
      }
      _toggleSelectionWithAnchor(conversation.id);
      return;
    }

    ref.read(chatSessionsProvider.notifier).selectConversation(conversation.id);
    // 常驻保活壳内切回唯一对话分支并记录返回目标；独立路由回退为 push。
    AppShellHost.openChat(
      context,
      location: Uri(
        path: AppDestination.chat.path,
        queryParameters: {AppRouteParameter.conversationId: conversation.id},
      ).toString(),
      returnDestination: AppDestination.history,
    );
  }

  /// 切换单项选择并更新区间锚点。
  void _toggleSelectionWithAnchor(String conversationId) {
    setState(() {
      if (_selectedConversationIds.contains(conversationId)) {
        _selectedConversationIds.remove(conversationId);
      } else {
        _selectedConversationIds.add(conversationId);
      }
      _selectionAnchorId = conversationId;
    });
  }

  /// Shift 区间选择：从锚点到目标在当前页顺序上取闭区间全部选中。
  void _selectRangeTo(String targetId) {
    final ids = ref
        .read(historyPaginationProvider)
        .conversations
        .map((c) => c.id)
        .toList(growable: false);
    final anchorIndex = ids.indexOf(_selectionAnchorId!);
    final targetIndex = ids.indexOf(targetId);
    setState(() {
      if (anchorIndex < 0 || targetIndex < 0) {
        _selectedConversationIds.add(targetId);
      } else {
        final start = anchorIndex <= targetIndex ? anchorIndex : targetIndex;
        final end = anchorIndex <= targetIndex ? targetIndex : anchorIndex;
        for (var i = start; i <= end; i++) {
          _selectedConversationIds.add(ids[i]);
        }
      }
    });
  }

  /// Ctrl+A 等价：选择当前页全部会话。
  void _selectCurrentPage() {
    final ids = ref
        .read(historyPaginationProvider)
        .conversations
        .map((c) => c.id)
        .toSet();
    if (ids.isEmpty) return;
    setState(() {
      _selectedConversationIds.addAll(ids);
      _selectionAnchorId = null;
    });
  }

  void _clearSelection() {
    setState(() {
      _selectionRequested = false;
      _selectedConversationIds.clear();
      _selectionAnchorId = null;
    });
  }

  /// 翻页 / 容量变化 / 搜索生效前的窗口变更准备：清空选择与锚点。
  void _prepareForWindowChange() {
    if (!_selectionMode && _selectionAnchorId == null) return;
    setState(() {
      _selectionRequested = false;
      _selectedConversationIds.clear();
      _selectionAnchorId = null;
    });
  }

  // ── 键盘 ─────────────────────────────────────────────────────────────────

  void _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return;
    final keyboard = HardwareKeyboard.instance;

    if (keyboard.isControlPressed &&
        event.logicalKey == LogicalKeyboardKey.keyA) {
      _selectCurrentPage();
      return;
    }
    if (_selectionMode && event.logicalKey == LogicalKeyboardKey.escape) {
      _clearSelection();
      return;
    }
    if (_selectionMode && event.logicalKey == LogicalKeyboardKey.delete) {
      unawaited(_confirmDeleteSelected());
      return;
    }
    if (event.logicalKey == LogicalKeyboardKey.contextMenu) {
      final anchor =
          _selectionAnchorId ??
          (_selectedConversationIds.isEmpty
              ? null
              : _selectedConversationIds.first);
      if (anchor != null) {
        _openContextMenuFor(anchor);
      }
    }
  }

  /// 菜单键：在锚点（或首个选中项）所在行打开上下文菜单。
  void _openContextMenuFor(String conversationId) {
    final key = GlobalObjectKey('history-tile-$conversationId');
    final context = key.currentContext;
    if (context == null) return;
    final box = context.findRenderObject()! as RenderBox;
    final center = box.localToGlobal(box.size.center(Offset.zero));
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    unawaited(
      showMenu<String>(
        context: context,
        position: RelativeRect.fromLTRB(
          center.dx,
          center.dy,
          overlay.size.width - center.dx,
          overlay.size.height - center.dy,
        ),
        items: [
          const PopupMenuItem(value: 'rename', child: Text('重命名')),
          const PopupMenuItem(value: 'delete', child: Text('删除')),
        ],
      ).then((action) {
        if (!mounted || action == null) return;
        switch (action) {
          case 'rename':
            final matches = ref
                .read(historyPaginationProvider)
                .conversations
                .where((c) => c.id == conversationId)
                .toList();
            if (matches.isEmpty) return;
            unawaited(_showRenameDialog(conversation: matches.first));
          case 'delete':
            unawaited(_confirmDeleteSingle(conversationId));
        }
      }),
    );
  }

  // ── 搜索 ─────────────────────────────────────────────────────────────────

  void _handleSearchChanged(String value) {
    _searchDebounceTimer?.cancel();
    final nextKeyword = value.trim();

    _searchDebounceTimer = Timer(HistoryScreen.searchDebounce, () {
      if (!mounted) return;
      // 搜索生效改变结果集，先清空选择再查询并同步 location；
      // no-op 判定交给 controller（在途目标优先于 committed 关键词）。
      _prepareForWindowChange();
      unawaited(
        _awaitLoadAndSyncRoute(
          ref.read(historyPaginationProvider.notifier).setKeyword(nextKeyword),
        ),
      );
    });
  }

  /// 文本框被明确清空时总是提交空关键词目标。
  ///
  /// 不能用 committed keyword 为空直接返回：在途非空搜索仍未提交时，
  /// 清空必须生成新目标去超越它；no-op 由 controller 判定。
  void _handleSearchCleared() {
    _searchDebounceTimer?.cancel();
    _prepareForWindowChange();
    unawaited(
      _awaitLoadAndSyncRoute(
        ref.read(historyPaginationProvider.notifier).setKeyword(''),
      ),
    );
  }

  // ── 重命名 ───────────────────────────────────────────────────────────────

  Future<void> _showRenameDialog({
    required ChatConversationSummary conversation,
  }) async {
    final nextTitle = await showDialog<String>(
      context: context,
      builder: (dialogContext) =>
          RenameConversationDialog(initialTitle: conversation.resolvedTitle),
    );

    if (!mounted || nextTitle == null || nextTitle.trim().isEmpty) return;

    await ref
        .read(chatSessionsProvider.notifier)
        .renameConversation(conversationId: conversation.id, title: nextTitle);

    if (!mounted) return;
    // 非搜索态由 controller 本地更新标题保留滚动位置；搜索态由 controller
    // 重查匹配集合，两种语义统一经 afterRename 收尾。
    await _awaitLoadAndSyncRoute(
      ref
          .read(historyPaginationProvider.notifier)
          .afterRename(conversation.id, nextTitle),
    );
  }

  // ── 删除 ─────────────────────────────────────────────────────────────────

  /// 单项删除入口（overflow / 右键菜单）。
  Future<void> _confirmDeleteSingle(String conversationId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AppConfirmDialog(
        title: '删除选中的对话',
        message: '将删除 1 个会话，此操作不可撤销。',
        confirmLabel: '确认删除',
      ),
    );

    if (confirmed != true || !mounted) return;
    await _deleteConversations({conversationId});
  }

  /// 批量删除入口（工具栏 / Delete 键）。
  Future<void> _confirmDeleteSelected() async {
    final count = _selectedConversationIds.length;
    if (count == 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AppConfirmDialog(
        title: '删除选中的对话',
        message: '将删除 $count 个会话，此操作不可撤销。',
        confirmLabel: '确认删除',
      ),
    );

    if (confirmed != true || !mounted) return;
    await _deleteConversations(_selectedConversationIds.toSet());
  }

  Future<void> _deleteConversations(Set<String> deletedIds) async {
    await ref
        .read(chatSessionsProvider.notifier)
        .deleteConversations(deletedIds);

    if (!mounted) return;
    _clearSelection();

    // controller 按数据库真实结果重拉当前窗口并处理页码回退。
    await _awaitLoadAndSyncRoute(
      ref.read(historyPaginationProvider.notifier).afterDelete(deletedIds),
    );
  }
}
