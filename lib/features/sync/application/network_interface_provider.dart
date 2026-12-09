import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:oh_my_llm/features/sync/domain/models/discovery/network_interface_info.dart';
import 'package:oh_my_llm/features/sync/domain/models/discovery/network_interface_utils.dart';

/// 本机可用的 IPv4 网络接口列表（异步加载）。
///
/// 枚举完成后仅作为应用缓存，不持有 socket，因此不随页面观察者释放。
final availableInterfacesProvider = FutureProvider<List<NetworkInterfaceInfo>>((
  ref,
) {
  return NetworkInterfaceUtils.getAvailableInterfaces();
});

/// 用户在服务端模式下选择的广播接口索引。
/// 这是设置 UI state，不持有网络资源。
class _SelectedInterfaceIndex extends Notifier<int> {
  @override
  int build() => 0;

  /// 更新选中的接口索引。
  void select(int index) => state = index;
}

/// 用户选择的广播网卡索引，默认为 0（第一个）。
final selectedInterfaceIndexProvider =
    NotifierProvider<_SelectedInterfaceIndex, int>(_SelectedInterfaceIndex.new);
