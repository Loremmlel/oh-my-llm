import 'package:oh_my_llm/core/persistence/app_database.dart';

/// 以”先清空再全量插入”的方式覆盖表内容，统一事务与回滚模板。
void replaceAllRowsInTable<T>({
  required AppDatabase database,
  required String deleteSql,
  required String insertSql,
  required Iterable<T> items,
  required List<Object?> Function(T item) buildValues,
}) {
  database.runInTransaction((connection) {
    connection.execute(deleteSql);
    final statement = connection.prepare(insertSql);
    try {
      for (final item in items) {
        statement.execute(buildValues(item));
      }
    } finally {
      statement.close();
    }
  });
}
