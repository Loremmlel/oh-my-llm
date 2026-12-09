import 'package:flutter/foundation.dart' show protected;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/core/persistence/versioned_json_store.dart';

/// 同一个设置项的修改按调用顺序落盘，成功后才发布状态。
class VersionedJsonSettingsController<T extends Object> extends Notifier<T> {
  VersionedJsonSettingsController(this._storeProvider);

  final Provider<VersionedJsonStore<T>> _storeProvider;
  Future<void> _writes = Future.value();
  late T _persisted;

  @override
  T build() => _persisted = ref.read(_storeProvider).load();

  Future<void> save(T value) => updatePersisted((_) => value);

  /// 基于上一次成功写入的值计算修改；返回 null 跳过本次写入。
  @protected
  Future<void> updatePersisted(T? Function(T current) change) {
    final owner = ref;
    final store = owner.read(_storeProvider);
    final write = _writes.then((_) async {
      if (!owner.mounted) return;
      final next = change(_persisted);
      if (next == null) return;
      await store.save(next);
      _persisted = next;
      if (owner.mounted) state = next;
    });
    // 单次失败交给发起者处理，后续写入仍可继续。
    _writes = write.catchError((Object _) {});
    return write;
  }
}
