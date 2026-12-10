import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_empty_state.dart';
import 'package:oh_my_llm/core/widgets/app_inline_notice.dart';
import 'package:oh_my_llm/core/widgets/app_search_field.dart';
import 'package:oh_my_llm/core/widgets/app_selectable_surface.dart';
import 'package:oh_my_llm/core/widgets/app_side_drawer.dart';
import 'package:oh_my_llm/core/widgets/dialogs/app_text_input_dialog.dart';
import 'package:oh_my_llm/features/agent/application/agent_workspace_controller.dart';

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
      builder: (_) => AppTextInputDialog(
        validator: AppTextInputDialog.requireTitle,
        initialValue: title,
        title: '重命名作品',
        decoration: const InputDecoration(labelText: '作品名称'),
      ),
    );
    if (name != null && mounted) {
      ref.read(agentWorkspaceProvider.notifier).renameWorkspace(id, name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(
      agentWorkspaceProvider.select(
        (s) => (
          workspaces: s.workspaces,
          busy: s.busy,
          error: s.error,
          workspaceId: s.workspace?.id,
        ),
      ),
    );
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
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.sm,
              AppSpacing.xxs,
              AppSpacing.sm,
              AppSpacing.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!Scaffold.of(context).hasEndDrawer)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '作品',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        label: '搜索作品',
                        child: AppSearchField(
                          controller: _search,
                          focusNode: _searchFocus,
                          onChanged: (_) => setState(() {}),
                          hintText: '搜索作品',
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xxs),
                    IconButton(
                      tooltip: '新建作品',
                      onPressed: state.busy
                          ? null
                          : () => select(controller.createWorkspace),
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
                if (state.busy)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xxs),
                    child: Text(
                      '运行中，可浏览列表；停止后可切换或重命名。',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                if (state.error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xxs),
                    child: AppInlineNotice.error(message: state.error),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: entries.isEmpty
                ? AppEmptyState(
                    icon: Icons.search,
                    title: query.isEmpty ? '新建作品后开始写作' : '没有匹配的作品',
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xxs,
                    ),
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      final isSelected = entry.id == state.workspaceId;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 1),
                        child: AppSelectableSurface(
                          selected: isSelected,
                          borderRadius: BorderRadius.circular(AppRadii.sm),
                          child: ListTile(
                            dense: true,
                            visualDensity: const VisualDensity(vertical: -1),
                            contentPadding: const EdgeInsets.only(
                              left: AppSpacing.sm,
                              right: AppSpacing.xxs,
                            ),
                            selected: isSelected,
                            selectedTileColor: Colors.transparent,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppRadii.sm),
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
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
