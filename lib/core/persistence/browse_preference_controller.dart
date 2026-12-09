import 'package:flutter/foundation.dart' show protected;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 浏览偏好立即生效。存储不可用时，本次浏览仍使用用户选择。
abstract class BrowsePreferenceController<T> extends Notifier<T> {
  @protected
  Future<void> remember(T value, Future<bool> Function(T) write) async {
    state = value;
    try {
      await write(value);
    } catch (_) {
      // 分页和布局允许仅在当前会话生效。
    }
  }
}
