import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/widgets/app_empty_state.dart';
import 'package:oh_my_llm/features/settings/application/worldbooks/world_books_controller.dart';
import 'package:oh_my_llm/features/settings/presentation/widgets/worldbooks/world_book_editor.dart';

class WorldBookEditorScreen extends ConsumerWidget {
  const WorldBookEditorScreen({this.worldBookId, super.key});
  final String? worldBookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final book = resolveWorldBook(ref.watch(worldBooksProvider), worldBookId);
    if (worldBookId != null && book == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('世界书不存在')),
        body: const AppEmptyState(
          icon: Icons.menu_book_outlined,
          title: '该世界书已被删除，请返回世界书列表。',
        ),
      );
    }
    return WorldBookEditor(
      initialValue: book,
      onSubmit: ref.read(worldBooksProvider.notifier).upsert,
    );
  }
}
