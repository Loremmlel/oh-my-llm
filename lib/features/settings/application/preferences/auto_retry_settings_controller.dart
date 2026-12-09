import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:oh_my_llm/core/persistence/settings_key_value_store.dart';
import 'package:oh_my_llm/core/persistence/versioned_json_store.dart';

import 'package:oh_my_llm/features/settings/application/preferences/versioned_json_settings_controller.dart';
import 'package:oh_my_llm/features/settings/domain/models/preferences/auto_retry_settings.dart';

const String autoRetrySettingsStorageKey = 'settings.auto_retry';

final autoRetrySettingsProvider =
    NotifierProvider<
      VersionedJsonSettingsController<AutoRetrySettings>,
      AutoRetrySettings
    >(() => VersionedJsonSettingsController(autoRetrySettingsStoreProvider));

final autoRetrySettingsStoreProvider =
    Provider<VersionedJsonStore<AutoRetrySettings>>((ref) {
      return VersionedJsonStore<AutoRetrySettings>(
        storage: ref.watch(settingsKeyValueStoreProvider),
        key: autoRetrySettingsStorageKey,
        subject: 'auto retry settings',
        fallback: () => const AutoRetrySettings(),
        fromJson: AutoRetrySettings.fromJson,
        toJson: (settings) => settings.toJson(),
      );
    });
