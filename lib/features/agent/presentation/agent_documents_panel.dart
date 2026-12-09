import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/core/widgets/app_empty_state.dart';
import 'package:oh_my_llm/core/widgets/app_entrance_transition.dart';
import 'package:oh_my_llm/core/widgets/app_help_button.dart';
import 'package:oh_my_llm/features/agent/application/agent_workspace_controller.dart';
import 'package:oh_my_llm/features/agent/domain/agent_models.dart';
import 'package:oh_my_llm/features/agent/presentation/agent_document_editor.dart';
import 'package:oh_my_llm/features/agent/presentation/app_text_tab.dart';

class AgentDocumentsPanel extends ConsumerStatefulWidget {
  const AgentDocumentsPanel({super.key});
  @override
  ConsumerState<AgentDocumentsPanel> createState() =>
      _AgentDocumentsPanelState();
}

class _AgentDocumentsPanelState extends ConsumerState<AgentDocumentsPanel> {
  AgentDocumentKind? _kind;
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(
      agentWorkspaceProvider.select(
        (s) => (documents: s.documents, busy: s.busy),
      ),
    );
    final documents = state.documents
        .where((d) => _kind == null || d.kind == _kind)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      AppTextTab(
                        label: '全部 ${state.documents.length}',
                        selected: _kind == null,
                        onPressed: () => setState(() => _kind = null),
                      ),
                      const SizedBox(width: AppSpacing.xxs),
                      for (final kind in AgentDocumentKind.values) ...[
                        AppTextTab(
                          label:
                              '${agentDocumentKindLabel(kind)} ${state.documents.where((d) => d.kind == kind).length}',
                          selected: _kind == kind,
                          onPressed: () => setState(() => _kind = kind),
                        ),
                        const SizedBox(width: AppSpacing.xxs),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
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
                onPressed: state.busy
                    ? null
                    : () => showAgentDocumentEditor(context),
                icon: const Icon(Icons.note_add_outlined, size: 18),
                label: const Text('新建文档'),
              ),
              const AppHelpButton(
                title: '工作文档',
                message: '文档按世界书、人物卡、剧本和普通文档分类。修改后直接保存，下次运行采用当前内容。',
              ),
            ],
          ),
        ),
        if (state.busy)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
            child: Text(
              '运行结束后可编辑文档。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        Expanded(
          child: AppSurfaceReveal(
            surfaceColor: Theme.of(context).scaffoldBackgroundColor,
            revealKey: _kind ?? 'all',
            slideOffsetY: 4,
            child: documents.isEmpty
                ? const AppEmptyState(
                    icon: Icons.description_outlined,
                    title: '此分类还没有资料。',
                    description: '新建文档时可以选择世界书、人物卡、剧本或普通文档。',
                  )
                : ListView.builder(
                    key: ValueKey(_kind),
                    itemCount: documents.length,
                    itemBuilder: (context, index) {
                      final document = documents[index];
                      return DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: Theme.of(context)
                                  .colorScheme
                                  .outlineVariant,
                            ),
                          ),
                        ),
                        child: ListTile(
                          title: Text(document.name),
                          subtitle: Text(
                            '${agentDocumentKindLabel(document.kind)} · ${document.content.length} 字符${document.description.isEmpty ? '' : '\n${document.description}'}',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.edit_outlined),
                          enabled: !state.busy,
                          onTap: () => showAgentDocumentEditor(
                            context,
                            document: document,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}
