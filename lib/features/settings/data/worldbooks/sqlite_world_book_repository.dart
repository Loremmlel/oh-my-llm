import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/core/persistence/sqlite_entity_repository.dart';

import 'package:oh_my_llm/features/settings/domain/models/worldbooks/world_book.dart';

final worldBookRepository = SqliteEntityRepository<WorldBook>(
  tableName: 'world_books',
  columns: ['id', 'name', 'entries_json', 'updated_at'],
  rowToEntity: (row) => WorldBook.fromJson({
    'id': row['id'],
    'name': row['name'],
    'entries': jsonDecode(row['entries_json'] as String),
    'updatedAt': row['updated_at'],
  }),
  entityToValues: (book) => [
    book.id,
    book.name,
    jsonEncode(book.entries.map((entry) => entry.toJson()).toList()),
    book.updatedAt.toIso8601String(),
  ],
);

final worldBookRepositoryProvider = Provider<SqliteEntityRepository<WorldBook>>(
  (_) => worldBookRepository,
);
