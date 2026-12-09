import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:oh_my_llm/core/persistence/app_database_provider.dart';
import 'package:oh_my_llm/core/persistence/has_id_and_updated_at.dart';
import 'package:oh_my_llm/core/persistence/sqlite_entity_repository.dart';

/// "全量加载 + 全量写入"模式的设置实体控制器基类。
class SettingsEntityController<T extends HasIdAndUpdatedAt>
    extends Notifier<List<T>> {
  SettingsEntityController(this.repositoryProvider);
  final Provider<SqliteEntityRepository<T>> repositoryProvider;

  @override
  List<T> build() {
    return ref.watch(repositoryProvider).loadAll(ref.read(appDatabaseProvider));
  }

  Future<void> upsert(T item) {
    final items = [...state];
    final id = item.id;
    final existingIndex = items.indexWhere((i) => i.id == id);
    if (existingIndex == -1) {
      items.add(item);
    } else {
      items[existingIndex] = item;
    }
    return _commit(items);
  }

  Future<void> upsertAll(List<T> items) {
    final updated = [...state];
    for (final item in items) {
      final id = item.id;
      final i = updated.indexWhere((e) => e.id == id);
      if (i == -1) {
        updated.add(item);
      } else {
        updated[i] = item;
      }
    }
    return _commit(updated);
  }

  Future<void> deleteById(String id) {
    return _commit(state.where((i) => i.id != id).toList(growable: false));
  }

  /// 按 updatedAt 降序排列（最新在前）。
  Future<void> _commit(List<T> items) async {
    items.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final nextState = List<T>.unmodifiable(items);
    ref
        .read(repositoryProvider)
        .saveAll(ref.read(appDatabaseProvider), nextState);
    state = nextState;
  }
}
