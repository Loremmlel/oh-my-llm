import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/theme/app_ui_colors.dart';
import 'package:oh_my_llm/core/widgets/app_text_field.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/core/constants/app_animations.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_side_drawer.dart';
import 'package:oh_my_llm/core/widgets/dialogs/rename_conversation_dialog.dart';

import '../application/agent_workspace_controller.dart';

class AgentNavigationDrawer extends ConsumerStatefulWidget {
  const AgentNavigationDrawer({super.key});
  @override
  ConsumerState<AgentNavigationDrawer> createState() =>
      _AgentNavigationDrawerState();
}

class _AgentNavigationDrawerState extends ConsumerState<AgentNavigationDrawer> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _rename(String id, String title) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => RenameConversationDialog(
        initialTitle: title,
        title: '重命名作品',
        labelText: '作品名称',
      ),
    );
    if (name != null && mounted) {
      ref.read(agentWorkspaceProvider.notifier).renameWorkspace(id, name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(agentWorkspaceProvider);
    final controller = ref.read(agentWorkspaceProvider.notifier);
    final query = _search.text.trim().toLowerCase();
    final entries = state.workspaces
        .where((w) => w.title.toLowerCase().contains(query))
        .toList();
    void select(void Function() action) {
      action();
      if (ref.read(agentWorkspaceProvider).error.isEmpty &&
          Scaffold.of(context).hasEndDrawer) {
        Scaffold.of(context).closeEndDrawer();
      }
    }

    return AppSideDrawer(
      title: '作品',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: Column(
              children: [
                if (!Scaffold.of(context).hasEndDrawer)
                  Padding(
                    padding: const EdgeInsets.only(
                      top: AppSpacing.sm,
                      bottom: AppSpacing.xs,
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '作品',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ),
                AppTextField(
                  controller: _search,
                  focusNode: _searchFocus,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: '搜索作品',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: '清除搜索',
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              setState(_search.clear);
                              _searchFocus.requestFocus();
                            },
                          ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                TextButton.icon(
                  onPressed: state.busy
                      ? null
                      : () => select(controller.createWorkspace),
                  icon: const Icon(Icons.add),
                  label: const Text('新建作品'),
                ),
                const SizedBox(height: AppSpacing.sm),
                if (state.busy) const Text('运行中，可浏览列表；停止后可切换或重命名。'),
                if (state.error.isNotEmpty)
                  Text(
                    state.error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: entries.isEmpty
                ? Center(child: Text(query.isEmpty ? '新建作品后开始写作' : '没有匹配的作品'))
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      final isSelected = entry.id == state.workspace?.id;
                      final selectionColor = Theme.of(context)
                          .uiColors
                          .selection;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: AnimatedContainer(
                          duration: AppAnimations.quickTransition,
                          curve: AppAnimations.standardCurve,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? selectionColor
                                : selectionColor.withValues(alpha: 0),
                            borderRadius: BorderRadius.circular(AppRadii.sm),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Material(
                            type: MaterialType.transparency,
                            child: ListTile(
                              selected: isSelected,
                              selectedTileColor: Colors.transparent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  AppRadii.sm,
                                ),
                              ),
                              enabled: !state.busy,
                              title: Tooltip(
                                message: entry.title,
                                child: Text(
                                  entry.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              trailing: IconButton(
                                tooltip: '重命名作品「${entry.title}」',
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: state.busy
                                    ? null
                                    : () => _rename(entry.id, entry.title),
                              ),
                              onTap: () => select(
                                () => controller.selectWorkspace(entry.id),
                              ),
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
