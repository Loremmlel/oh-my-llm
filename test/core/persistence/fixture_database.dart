import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

/// 仅用固化 SQL 构造旧库。调用方写完样本后关闭连接，再由 AppDatabase 执行迁移。
(String, sqlite.Database) openFixtureDatabaseAtVersion(int version) {
  final directory = Directory.systemTemp.createTempSync('schema-v$version-');
  addTearDown(() => directory.deleteSync(recursive: true));
  final path = '${directory.path}/chat.sqlite';
  final db = sqlite.sqlite3.open(path);
  addTearDown(db.close);

  void apply(String name) {
    db.execute(File('test/helpers/fixtures/$name.sql').readAsStringSync());
  }

  // v14 与 v15 的唯一区别是消息用量列。v21 之后的快照按增量保存。
  if (version == 14) {
    apply('schema_v15');
    db.execute('ALTER TABLE messages DROP COLUMN token_usage_json;');
    db.execute('PRAGMA user_version = 14;');
  } else {
    final base = version > 21 ? 21 : version;
    apply('schema_v$base');
    for (var next = base + 1; next <= version; next++) {
      apply('schema_v${next}_from_v${next - 1}');
    }
  }
  expect(db.select('PRAGMA user_version').single['user_version'], version);
  return (path, db);
}
