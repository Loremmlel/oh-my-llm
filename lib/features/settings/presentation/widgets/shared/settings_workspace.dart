import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/theme/app_typography.dart';
import 'package:oh_my_llm/core/widgets/app_entrance_transition.dart';
import 'package:oh_my_llm/core/widgets/app_reorder_proxy.dart';
import 'package:oh_my_llm/core/widgets/app_selectable_surface.dart';
import 'package:oh_my_llm/features/settings/domain/models/preferences/settings_tab.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/shared/draggable_settings_tab_bar.dart';

/// 宽屏分类常驻左侧（支持拖拽排序），窄屏标签横向滚动可拖拽；各分类保留自己的滚动与状态。
class SettingsWorkspace extends StatelessWidget {
  const SettingsWorkspace({
    required this.controller,
    required this.tabs,
    required this.onReorder,
    required this.children,
    required this.providerAction,
    this.onPromptCategorySelected,
    this.onPromptOverview,
    this.selectedPromptCategory,
    super.key,
  });

  final TabController controller;
  final List<SettingsTab> tabs;
  final void Function(int oldIndex, int newIndex) onReorder;
  final List<Widget> children;
  final Widget providerAction;
  final ValueChanged<int>? onPromptCategorySelected;
  final VoidCallback? onPromptOverview;
  final int? selectedPromptCategory;

  static const _promptLabels = ['记忆总结提示词', '模板提示词', '固定顺序提示词'];

  void _select(int index, SettingsTab tab) {
    if (controller.index == index) {
      if (tab == SettingsTab.prompts) {
        onPromptOverview?.call();
      }
      return;
    }
    controller.index = index;
    if (tab == SettingsTab.prompts) {
      onPromptOverview?.call();
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final wide =
            constraints.maxWidth / MediaQuery.textScalerOf(context).scale(1) >=
            AppBreakpoints.formMasterDetail;

        final isProvidersActive =
            controller.index >= 0 &&
            controller.index < tabs.length &&
            tabs[controller.index] == SettingsTab.providers;

        final isPromptsActive =
            controller.index >= 0 &&
            controller.index < tabs.length &&
            tabs[controller.index] == SettingsTab.prompts;

        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 176,
                child: ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  padding: const EdgeInsets.all(AppSpacing.xs),
                  itemCount: tabs.length,
                  onReorderStart: (_) => HapticFeedback.selectionClick(),
                  onReorderItem: onReorder,
                  proxyDecorator: appReorderProxy,
                  itemBuilder: (context, index) {
                    final tab = tabs[index];
                    final isSelected = controller.index == index;
                    final isPrompts = tab == SettingsTab.prompts;

                    return KeyedSubtree(
                      key: ValueKey(tab.key),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: AdaptiveReorderableDragListener(
                              index: index,
                              child: Material(
                                type: MaterialType.transparency,
                                child: ListTile(
                                  dense: true,
                                  selected: isSelected,
                                  title: Text(
                                    tab.label,
                                    style: TextStyle(
                                      fontWeight: Theme.of(context)
                                          .appTypography
                                          .weight(
                                            isSelected
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                          ),
                                    ),
                                  ),
                                  onTap: () => _select(index, tab),
                                ),
                              ),
                            ),
                          ),
                          AppAnimatedSize(
                            child: isPrompts && isSelected
                                ? Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      for (
                                        var category = 0;
                                        category < _promptLabels.length;
                                        category++
                                      )
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 2,
                                          ),
                                          child: AppSelectableSurface(
                                            selected:
                                                selectedPromptCategory ==
                                                category,
                                            borderRadius: BorderRadius.circular(
                                              AppRadii.sm,
                                            ),
                                            child: ListTile(
                                              dense: true,
                                              selected:
                                                  selectedPromptCategory ==
                                                  category,
                                              selectedTileColor:
                                                  Colors.transparent,
                                              contentPadding:
                                                  const EdgeInsets.only(
                                                    left: AppSpacing.lg,
                                                    right: AppSpacing.xs,
                                                  ),
                                              title: Text(
                                                _promptLabels[category],
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodySmall
                                                    ?.copyWith(
                                                      color: Theme.of(context)
                                                          .colorScheme
                                                          .onSurface,
                                                      fontWeight:
                                                          Theme.of(
                                                            context,
                                                          ).appTypography.weight(
                                                            selectedPromptCategory ==
                                                                    category
                                                                ? FontWeight
                                                                      .w600
                                                                : FontWeight
                                                                      .w400,
                                                          ),
                                                    ),
                                              ),
                                              onTap: () =>
                                                  onPromptCategorySelected
                                                      ?.call(category),
                                            ),
                                          ),
                                        ),
                                    ],
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: Column(
                  children: [
                    AppAnimatedSize(
                      child: isProvidersActive
                          ? Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.md,
                                ),
                                child: providerAction,
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                    Expanded(
                      child: _WideSettingsContent(
                        tabs: tabs,
                        index: controller.index,
                        children: children,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        }

        return Column(
          children: [
            DraggableSettingsTabBar(
              controller: controller,
              tabs: tabs,
              onReorder: onReorder,
              onPromptCategorySelected: onPromptCategorySelected,
              onPromptOverview: onPromptOverview,
            ),
            AppAnimatedSize(
              child: isPromptsActive
                  ? Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                        ),
                        child: PopupMenuButton<int>(
                          popUpAnimationStyle: AppAnimations.menuStyle(context),
                          tooltip: '提示词分类',
                          initialValue: selectedPromptCategory ?? -1,
                          onSelected: onPromptCategorySelected,
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: -1,
                              child: Text('全部提示词'),
                            ),
                            for (
                              var index = 0;
                              index < _promptLabels.length;
                              index++
                            )
                              PopupMenuItem(
                                value: index,
                                child: Text(_promptLabels[index]),
                              ),
                          ],
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.xs,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  selectedPromptCategory == null
                                      ? '全部提示词'
                                      : _promptLabels[selectedPromptCategory!],
                                ),
                                const Icon(Icons.expand_more, size: 18),
                              ],
                            ),
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            AppAnimatedSize(
              child: isProvidersActive
                  ? Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          AppSpacing.xxs,
                          AppSpacing.md,
                          AppSpacing.xxs,
                        ),
                        child: providerAction,
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            Expanded(
              child: TabBarView(
                controller: controller,
                children: [
                  for (var i = 0; i < tabs.length; i++)
                    _KeepSettingsTab(
                      key: ValueKey(tabs[i]),
                      child: TickerMode(
                        enabled: controller.index == i,
                        child: ExcludeFocus(
                          excluding: controller.index != i,
                          child: children[i],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// TabBarView 会回收滑出视口的页面，保留已访问分类的编辑与滚动状态。
class _KeepSettingsTab extends StatefulWidget {
  const _KeepSettingsTab({required this.child, super.key});

  final Widget child;

  @override
  State<_KeepSettingsTab> createState() => _KeepSettingsTabState();
}

class _KeepSettingsTabState extends State<_KeepSettingsTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// 只挂载已访问的分类，重排时按分类身份保留表单和滚动位置。
class _WideSettingsContent extends StatefulWidget {
  const _WideSettingsContent({
    required this.tabs,
    required this.index,
    required this.children,
  });

  final List<SettingsTab> tabs;
  final int index;
  final List<Widget> children;

  @override
  State<_WideSettingsContent> createState() => _WideSettingsContentState();
}

class _WideSettingsContentState extends State<_WideSettingsContent> {
  final _visited = <SettingsTab>{};

  @override
  Widget build(BuildContext context) {
    final active = widget.tabs[widget.index];
    _visited.add(active);
    return AppSurfaceReveal(
      surfaceColor: Theme.of(context).scaffoldBackgroundColor,
      revealKey: active,
      duration: AppAnimations.panelTransition,
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (var i = 0; i < widget.tabs.length; i++)
            if (_visited.contains(widget.tabs[i]))
              Visibility(
                key: ValueKey(widget.tabs[i]),
                visible: i == widget.index,
                maintainState: true,
                child: widget.children[i],
              ),
        ],
      ),
    );
  }
}
