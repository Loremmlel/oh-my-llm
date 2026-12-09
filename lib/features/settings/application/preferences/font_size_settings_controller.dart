import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:oh_my_llm/core/persistence/settings_key_value_store.dart';
import 'package:oh_my_llm/core/persistence/versioned_json_store.dart';

import 'package:oh_my_llm/features/settings/application/preferences/versioned_json_settings_controller.dart';
import 'package:oh_my_llm/features/settings/domain/models/preferences/font_size_settings.dart';

const String fontSizeSettingsStorageKey = 'settings.font_size';

final fontSizeSettingsProvider =
    NotifierProvider<FontSizeSettingsController, FontSizeSettings>(
      FontSizeSettingsController.new,
    );

final fontSizeSettingsStoreProvider =
    Provider<VersionedJsonStore<FontSizeSettings>>(
      (ref) => VersionedJsonStore<FontSizeSettings>(
        storage: ref.watch(settingsKeyValueStoreProvider),
        key: fontSizeSettingsStorageKey,
        subject: 'font size settings',
        fallback: () => const FontSizeSettings(),
        fromJson: FontSizeSettings.fromJson,
        toJson: (settings) => settings.toJson(),
      ),
    );

class FontSizeSettingsController
    extends VersionedJsonSettingsController<FontSizeSettings> {
  FontSizeSettingsController() : super(fontSizeSettingsStoreProvider);

  /// 仅更新内存状态，不写入 SharedPreferences。
  /// 适合拖拽滑块等高频操作，磁盘写入由 [save] 在拖拽结束时负责。
  void updateLocal(FontSizeSettings settings) {
    state = settings;
  }
}
