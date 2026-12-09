import 'dart:io';

import 'package:oh_my_llm/core/persistence/migrations/schema_migrations.dart';
import 'package:oh_my_llm/core/persistence/schema/current_schema.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

const chatDatabaseFileName = 'chat_history.sqlite';

/// 应用级 SQLite 数据库，负责打开文件并维护基础 schema。
class AppDatabase {
  AppDatabase._({required this._connection, required this.path}) {
    try {
      _configure();
      _initializeSchema();
    } catch (_) {
      // schema 初始化失败（如版本不匹配被拒绝）时释放连接，避免文件句柄泄漏。
      _connection.close();
      rethrow;
    }
  }

  static const int minSupportedSchemaVersion = 13;
  static const int currentSchemaVersion = 29;

  final sqlite.Database _connection;
  final String path;

  /// 是否为 `:memory:` 内存库：连接不能跨 isolate 发送，也无法用文件
  /// 路径在别的 isolate 重建，调用方只能走进程内同连接路径。
  bool get isInMemory => path == ':memory:';

  /// 打开正式数据库文件，并在首次使用时创建 schema。
  static Future<AppDatabase> open() async {
    final supportDirectory = await getApplicationSupportDirectory();
    await supportDirectory.create(recursive: true);
    final databasePath =
        '${supportDirectory.path}${Platform.pathSeparator}$chatDatabaseFileName';
    return AppDatabase._(
      connection: sqlite.sqlite3.open(databasePath),
      path: databasePath,
    );
  }

  /// 打开测试用内存数据库。
  factory AppDatabase.inMemory() {
    return AppDatabase._(
      connection: sqlite.sqlite3.openInMemory(),
      path: ':memory:',
    );
  }

  /// 以独立连接打开指定路径的文件数据库。
  ///
  /// 供后台读写 isolate 对同一文件库各持连接使用；sqlite3 connection 不能
  /// 跨 isolate 发送，跨 isolate 只能共享文件路径。
  factory AppDatabase.forPath(String path) {
    return AppDatabase._(connection: sqlite.sqlite3.open(path), path: path);
  }

  sqlite.Database get connection => _connection;

  /// 关闭数据库连接。
  void close() {
    _connection.close();
  }

  void _configure() {
    _connection.execute('PRAGMA foreign_keys = ON;');
    _connection.execute('PRAGMA busy_timeout = 5000;');
    if (!isInMemory) _connection.execute('PRAGMA journal_mode = WAL;');
  }

  /// 回调同步完成后提交，抛错时回滚。读快照可指定 DEFERRED 模式。
  T runInTransaction<T>(
    T Function(sqlite.Database db) action, {
    String mode = 'IMMEDIATE',
  }) {
    if (mode != 'IMMEDIATE' && mode != 'DEFERRED' && mode != 'EXCLUSIVE') {
      throw ArgumentError.value(mode, 'mode');
    }
    _connection.execute('BEGIN $mode;');
    try {
      final result = action(_connection);
      _connection.execute('COMMIT;');
      return result;
    } catch (_) {
      if (!_connection.autocommit) _connection.execute('ROLLBACK;');
      rethrow;
    }
  }

  int get _schemaVersion =>
      _connection.select('PRAGMA user_version;').single['user_version'] as int;

  void _initializeSchema() {
    final version = _schemaVersion;
    if (version == currentSchemaVersion) return;
    if (version == 0) {
      _runMigrationStep(currentSchemaVersion, createCurrentSchema);
      return;
    }
    if (version < minSupportedSchemaVersion || version > currentSchemaVersion) {
      throw AppDatabaseSchemaVersionException(version);
    }
    final steps = schemaMigrations(version);
    for (var target = version + 1; target <= currentSchemaVersion; target++) {
      _runMigrationStep(target, steps[target]!);
    }
  }

  void _runMigrationStep(
    int targetVersion,
    void Function(sqlite.Database) body,
  ) {
    runInTransaction((db) {
      // 其它连接可能已在等待写锁期间完成了这一步。
      final version = _schemaVersion;
      if (version > currentSchemaVersion) {
        throw AppDatabaseSchemaVersionException(version);
      }
      if (version >= targetVersion) return;
      body(db);
      db.execute('PRAGMA user_version = $targetVersion;');
    });
  }
}

class AppDatabaseSchemaVersionException implements Exception {
  AppDatabaseSchemaVersionException(this.version);

  /// 数据库实际报告的 user_version。
  final int version;

  @override
  String toString() {
    if (version < AppDatabase.minSupportedSchemaVersion) {
      return '不支持的旧版数据库 schema（user_version=$version < '
          '${AppDatabase.minSupportedSchemaVersion}）：已超出自动升级范围，'
          '请使用当前版本重建或迁移数据';
    }
    return '数据库 schema 由更新版本的应用创建（user_version=$version > '
        '${AppDatabase.currentSchemaVersion}）：当前版本拒绝打开以避免损坏数据';
  }
}
