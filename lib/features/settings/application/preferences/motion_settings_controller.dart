import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/core/persistence/settings_key_value_store.dart';
import 'package:oh_my_llm/core/persistence/versioned_json_store.dart';
import 'package:oh_my_llm/features/settings/application/preferences/versioned_json_settings_controller.dart';

/// 动效偏好只保存在当前设备，独立于可交换的显示设置。
final reduceMotionProvider =
    NotifierProvider<VersionedJsonSettingsController<bool>, bool>(
      () => VersionedJsonSettingsController(_motionStoreProvider),
    );

final _motionStoreProvider = Provider<VersionedJsonStore<bool>>(
  (ref) => VersionedJsonStore<bool>(
    storage: ref.watch(settingsKeyValueStoreProvider),
    key: 'settings.motion',
    subject: 'motion settings',
    fallback: () => false,
    fromJson: (json) => json['reduceMotion'] == true,
    toJson: (value) => {'reduceMotion': value},
  ),
);
