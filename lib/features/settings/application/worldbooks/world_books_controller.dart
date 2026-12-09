import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/core/persistence/sqlite_entity_repository.dart';
import 'package:oh_my_llm/features/settings/application/prompts/settings_entity_controller.dart';
import 'package:oh_my_llm/features/settings/data/worldbooks/sqlite_world_book_repository.dart';
import 'package:oh_my_llm/features/settings/domain/models/worldbooks/world_book.dart';

final worldBooksProvider =
    NotifierProvider<WorldBooksController, List<WorldBook>>(
      WorldBooksController.new,
    );

final worldBookRepositoryProvider = Provider<SqliteEntityRepository<WorldBook>>(
  (_) => worldBookRepository,
);

class WorldBooksController extends SettingsEntityController<WorldBook> {
  @override
  SqliteEntityRepository<WorldBook> get repository =>
      ref.read(worldBookRepositoryProvider);
}

/// 删除的世界书不再注入；保留会话中的引用，便于明确显示缺失状态。
WorldBook? resolveWorldBook(List<WorldBook> books, String? id) =>
    books.where((book) => book.id == id).firstOrNull;
