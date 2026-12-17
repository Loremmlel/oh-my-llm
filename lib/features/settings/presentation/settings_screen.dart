import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/app/navigation/app_destination.dart';
import 'package:oh_my_llm/app/shell/app_shell_scaffold.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_adaptive_actions.dart';
import 'package:oh_my_llm/core/widgets/app_help_button.dart';
import 'package:oh_my_llm/core/widgets/dialogs/app_confirm_dialog.dart';
import 'package:oh_my_llm/core/widgets/notification_bubble/notification_bubble_context_ext.dart';
import 'package:oh_my_llm/features/settings/application/preferences/settings_tab_preferences.dart';
import 'package:oh_my_llm/features/settings/application/transfer/settings_transfer_coordinator_provider.dart';
import 'package:oh_my_llm/features/settings/domain/models/preferences/settings_tab.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_preparation.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_types.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/shared/settings_workspace.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/tabs/network_settings_tab.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/tabs/other_settings_tab.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/tabs/output_processing_tab.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/tabs/settings_presets_tab.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/tabs/settings_prompts_tab.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/tabs/settings_providers_tab.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/transfer/import_confirm_dialog.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/worldbooks/world_books_tab.dart';

SettingsTransferGroup _transferGroupForTab(SettingsTab tab) {
  switch (tab) {
    case SettingsTab.providers:
      return SettingsTransferGroup.providers;
    case SettingsTab.presets:
      return SettingsTransferGroup.presets;
    case SettingsTab.prompts:
      return SettingsTransferGroup.prompts;
    case SettingsTab.network:
      return SettingsTransferGroup.network;
    case SettingsTab.outputProcessing:
      return SettingsTransferGroup.outputProcessing;
    case SettingsTab.other:
      return SettingsTransferGroup.other;
    case SettingsTab.worldBooks:
      return SettingsTransferGroup.worldBooks;
  }
}

/// 设置页入口，使用可拖拽标签页组织服务商、预设、提示词和其它设置。
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen>
    with TickerProviderStateMixin {
  late TabController _tabController;
  Duration? _tabDuration;
  // 跨过宽窄断点时，活动分类从堆叠布局移到横滑视图，保留正在编辑的内容。
  final _tabKeys = {for (final tab in SettingsTab.values) tab: GlobalKey()};
  int? _promptCategory;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final duration = AppAnimations.resolve(
      context,
      AppAnimations.panelTransition,
    );
    if (_tabDuration == duration) return;
    final initial = _tabDuration == null;
    final count = ref.read(settingsTabOrderProvider).length;
    final index = initial
        ? ref.read(settingsTabPreferencesProvider).initialIndex(tabCount: count)
        : _tabController.index;
    // TabBarView 从控制器读取固定的 animationDuration，单次 animateTo 无法覆盖。
    if (!initial) _tabController.dispose();
    _tabDuration = duration;
    _tabController = TabController(
      initialIndex: index,
      length: count,
      animationDuration: duration,
      vsync: this,
    );
    _tabController.addListener(_onTabChanged);
    if (initial) unawaited(_migrateTabPreference());
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (!_tabController.indexIsChanging) {
      unawaited(_saveTabIndex());
    }
  }

  Future<void> _migrateTabPreference() async {
    await ref
        .read(settingsTabPreferencesProvider)
        .loadInitialIndex(tabCount: _tabController.length);
  }

  Future<void> _saveTabIndex() async {
    try {
      await ref
          .read(settingsTabPreferencesProvider)
          .saveIndex(_tabController.index);
    } catch (_) {
      // 标签切换不应因偏好写入失败而中断当前操作。
    }
  }

  Future<void> _handleReorder(int oldIndex, int newIndex) async {
    final currentOrder = ref.read(settingsTabOrderProvider);
    if (oldIndex < 0 ||
        oldIndex >= currentOrder.length ||
        newIndex < 0 ||
        newIndex >= currentOrder.length) {
      return;
    }

    final activeIndex = _tabController.index.clamp(0, currentOrder.length - 1);
    final activeTab = currentOrder[activeIndex];

    // 同步预计算重排后索引并更新控制器，避免 await 持久化导致 TabBarView 错帧闪烁
    final nextOrder = List<SettingsTab>.of(currentOrder);
    final item = nextOrder.removeAt(oldIndex);
    nextOrder.insert(newIndex, item);
    final nextActiveIndex = nextOrder.indexOf(activeTab);

    if (nextActiveIndex != -1 && nextActiveIndex != _tabController.index) {
      _tabController.index = nextActiveIndex;
    }

    await ref
        .read(settingsTabOrderProvider.notifier)
        .reorder(oldIndex, newIndex);

    await _saveTabIndex();
  }

  SettingsTab _currentTab(List<SettingsTab> tabsOrder) {
    if (tabsOrder.isEmpty) return SettingsTab.providers;
    final index = _tabController.index.clamp(0, tabsOrder.length - 1);
    return tabsOrder[index];
  }

  String _currentTabLabel(List<SettingsTab> tabsOrder) =>
      _currentTab(tabsOrder).exportLabel;

  SettingsTransferGroup _currentTransferGroup(List<SettingsTab> tabsOrder) =>
      _transferGroupForTab(_currentTab(tabsOrder));

  @override
  Widget build(BuildContext context) {
    final tabsOrder = ref.watch(settingsTabOrderProvider);

    return AppShellScaffold(
      currentDestination: AppDestination.settings,
      title: '设置',
      adaptiveActions: AppAdaptiveActions(
        wideActions: [
          Tooltip(
            message: '从剪贴板导入设置',
            child: TextButton.icon(
              onPressed: () => _importFromClipboard(),
              icon: const Icon(Icons.file_upload_outlined),
              label: const Text('导入'),
            ),
          ),
          ListenableBuilder(
            listenable: _tabController,
            builder: (context, _) => Tooltip(
              message: '导出${_currentTabLabel(tabsOrder)}',
              child: TextButton.icon(
                onPressed: () => _exportCurrentTab(tabsOrder),
                icon: const Icon(Icons.file_download_outlined),
                label: const Text('导出'),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
        ],
        compactActions: [
          IconButton(
            onPressed: () => _importFromClipboard(),
            icon: const Icon(Icons.file_upload_outlined),
            tooltip: '从剪贴板导入设置',
          ),
          ListenableBuilder(
            listenable: _tabController,
            builder: (context, _) => IconButton(
              onPressed: () => _exportCurrentTab(tabsOrder),
              icon: const Icon(Icons.file_download_outlined),
              tooltip: '导出${_currentTabLabel(tabsOrder)}',
            ),
          ),
        ],
      ),
      body: SettingsWorkspace(
        controller: _tabController,
        tabs: tabsOrder,
        selectedPromptCategory: _promptCategory,
        onReorder: _handleReorder,
        onPromptCategorySelected: (index) =>
            setState(() => _promptCategory = index < 0 ? null : index),
        onPromptOverview: () => setState(() => _promptCategory = null),
        providerAction: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppHelpButton(
              title: '服务商设置',
              message: '管理服务商与其下模型。聊天页会记住最近一次使用的模型。',
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(
                  0,
                  AppInteractionSizes.standardVisualControl,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xxs,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => showModelProviderDialog(context, ref),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('新增服务商'),
            ),
          ],
        ),
        children: [
          for (final tab in tabsOrder)
            KeyedSubtree(key: _tabKeys[tab], child: _buildTabContent(tab)),
        ],
      ),
    );
  }

  Widget _buildTabContent(SettingsTab tab) {
    switch (tab) {
      case SettingsTab.providers:
        return const ProvidersTab();
      case SettingsTab.presets:
        return const PresetsTab();
      case SettingsTab.prompts:
        return PromptsTab(_promptCategory);
      case SettingsTab.network:
        return const KeyedSubtree(
          key: ValueKey('settings_tab_content_network'),
          child: NetworkSettingsTab(),
        );
      case SettingsTab.outputProcessing:
        return const KeyedSubtree(
          key: ValueKey('settings_tab_content_output_processing'),
          child: OutputProcessingTab(),
        );
      case SettingsTab.other:
        return const KeyedSubtree(
          key: ValueKey('settings_tab_content_other'),
          child: OtherSettingsTab(),
        );
      case SettingsTab.worldBooks:
        return const KeyedSubtree(
          key: ValueKey('settings_tab_content_world_books'),
          child: WorldBooksTab(),
        );
    }
  }

  // ── 导出/导入 ──────────────────────────────────────────────────

  Future<void> _exportCurrentTab(List<SettingsTab> tabsOrder) async {
    final group = _currentTransferGroup(tabsOrder);
    final label = _currentTabLabel(tabsOrder);
    final preparation = ref
        .read(settingsTransferCoordinatorProvider)
        .exportGroups({group});
    if (preparation is SettingsExportNoContent) {
      context.showBubble('$label 没有可导出的数据');
      return;
    }

    final exportBatch = preparation as SettingsExportBatch;
    var confirmedSensitive = false;
    if (exportBatch.containsSensitive) {
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const AppConfirmDialog(
          title: '确认复制敏感设置',
          message: '服务商 API Key 和自定义 Header 值将进入系统剪贴板，可能被其他应用读取。',
          confirmLabel: '确认复制',
        ),
      );
      if (confirmed != true || !mounted) return;
      confirmedSensitive = true;
    }

    final exposed = exportBatch.exposeJson(
      confirmedSensitive: confirmedSensitive,
    );
    if (exposed is! SettingsExportJsonExposed) return;
    await Clipboard.setData(ClipboardData(text: exposed.text));
    if (mounted) {
      context.showBubble('已复制$label到剪贴板');
    }
  }

  Future<void> _importFromClipboard() async {
    final clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final preparation = ref
        .read(settingsTransferCoordinatorProvider)
        .prepareJson(clipboardData?.text);
    if (preparation is SettingsImportMalformed) {
      context.showBubble('导入内容无效');
      return;
    }
    if (preparation is SettingsImportUnsupportedVersion) {
      context.showBubble('不支持的设置传输版本');
      return;
    }
    if (preparation is SettingsImportUnknownSection) {
      context.showBubble('未知设置项：${preparation.sectionKey}');
      return;
    }
    if (preparation is SettingsImportNoChanges) {
      context.showBubble('没有可导入的变化');
      return;
    }
    if (preparation is SettingsImportSectionOutsideAllowedGroups ||
        preparation is SettingsImportInvalidSectionPayload) {
      context.showBubble('导入内容无效');
      return;
    }
    if (preparation is SettingsImportReady) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) =>
            ImportConfirmDialog(batch: preparation.batch),
      );
      if (confirmed == true && mounted) {
        context.showBubble('设置已成功导入');
      }
    }
  }
}
