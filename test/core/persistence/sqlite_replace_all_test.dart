import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_llm/core/persistence/app_database.dart';
import 'package:oh_my_llm/core/persistence/sqlite_replace_all.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

/// 创建测试用的内存数据库，含一张临时数据表。
AppDatabase _createTestDb() {
  final db = AppDatabase.inMemory();
  db.connection.execute('''
    CREATE TABLE test_items (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL
    );
  ''');
  return db;
}

void main() {
  group('AppDatabase', () {
    test('主键冲突触发自动回滚时保留原始约束异常', () {
      final db = _createTestDb();
      addTearDown(db.close);
      expect(
        () => db.runInTransaction((connection) {
          connection.execute("INSERT INTO test_items VALUES ('a', 'first')");
          connection.execute(
            "INSERT OR ROLLBACK INTO test_items VALUES ('a', 'second')",
          );
        }),
        throwsA(
          isA<sqlite.SqliteException>().having(
            (error) => error.extendedResultCode,
            'extendedResultCode',
            sqlite.SqlExtendedError.SQLITE_CONSTRAINT_PRIMARYKEY,
          ),
        ),
      );
      expect(db.connection.select('SELECT id FROM test_items'), isEmpty);
    });

    test('启用外键约束', () {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      final result = db.connection.select('PRAGMA foreign_keys;').single;
      expect(result['foreign_keys'], equals(1));
    });
  });

  group('replaceAllRowsInTable', () {
    test('全量替换旧行并保留新集合', () {
      final db = _createTestDb();
      addTearDown(db.close);

      // 先插入两条基线数据
      db.connection.execute(
        "INSERT INTO test_items (id, name) VALUES ('a', 'old-a');",
      );
      db.connection.execute(
        "INSERT INTO test_items (id, name) VALUES ('b', 'old-b');",
      );

      // 全量替换为三条新数据
      replaceAllRowsInTable<MapEntry<String, String>>(
        database: db,
        deleteSql: 'DELETE FROM test_items;',
        insertSql: 'INSERT INTO test_items (id, name) VALUES (?, ?);',
        items: const [
          MapEntry('a', 'new-a'),
          MapEntry('c', 'new-c'),
          MapEntry('d', 'new-d'),
        ],
        buildValues: (item) => [item.key, item.value],
      );

      final rows = db.connection.select(
        'SELECT id, name FROM test_items ORDER BY id;',
      );
      expect(rows.length, equals(3));
      expect(rows[0]['id'], equals('a'));
      expect(rows[0]['name'], equals('new-a'));
      expect(rows[1]['id'], equals('c'));
      expect(rows[1]['name'], equals('new-c'));
      expect(rows[2]['id'], equals('d'));
      expect(rows[2]['name'], equals('new-d'));
    });

    test('中途构建数据失败时回滚并保留原始行', () {
      final db = _createTestDb();
      addTearDown(db.close);

      // 先插入一条基线数据
      db.connection.execute(
        "INSERT INTO test_items (id, name) VALUES ('baseline', 'baseline-name');",
      );

      // 构造一个会在第二项抛异常的 buildValues，触发事务回滚
      final items = <String>['x1', 'x2'];
      expect(
        () => replaceAllRowsInTable<String>(
          database: db,
          deleteSql: 'DELETE FROM test_items;',
          insertSql: 'INSERT INTO test_items (id, name) VALUES (?, ?);',
          items: items,
          buildValues: (item) {
            if (item == 'x2') {
              throw StateError('injected failure');
            }
            return [item, item];
          },
        ),
        throwsA(isA<StateError>()),
      );

      // 回滚后，表内容应回到调用前状态：仅剩基线数据，x1 未被写入
      final rows = db.connection.select(
        'SELECT id, name FROM test_items ORDER BY id;',
      );
      expect(rows.length, equals(1));
      expect(rows[0]['id'], equals('baseline'));
      expect(rows[0]['name'], equals('baseline-name'));
    });

    test('空集合清空表', () {
      final db = _createTestDb();
      addTearDown(db.close);

      db.connection.execute(
        "INSERT INTO test_items (id, name) VALUES ('a', 'a-name');",
      );
      db.connection.execute(
        "INSERT INTO test_items (id, name) VALUES ('b', 'b-name');",
      );

      replaceAllRowsInTable<String>(
        database: db,
        deleteSql: 'DELETE FROM test_items;',
        insertSql: 'INSERT INTO test_items (id, name) VALUES (?, ?);',
        items: const [],
        buildValues: (item) => [item, item],
      );

      final count = db.connection
          .select('SELECT COUNT(*) AS cnt FROM test_items;')
          .single['cnt'];
      expect(count, equals(0));
    });
  });
}
