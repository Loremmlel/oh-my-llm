import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:oh_my_llm/core/persistence/settings_key_value_store.dart';
import 'package:oh_my_llm/core/persistence/versioned_json_store.dart';

import 'package:oh_my_llm/features/settings/application/preferences/versioned_json_settings_controller.dart';
import 'package:oh_my_llm/features/settings/domain/models/preferences/custom_headers_config.dart';

const String customHeadersStorageKey = 'settings.custom_headers';

final customHeadersProvider =
    NotifierProvider<CustomHeadersController, CustomHeadersConfig>(
      CustomHeadersController.new,
    );

final customHeadersStoreProvider =
    Provider<VersionedJsonStore<CustomHeadersConfig>>(
      (ref) => VersionedJsonStore<CustomHeadersConfig>(
        storage: ref.watch(settingsKeyValueStoreProvider),
        key: customHeadersStorageKey,
        subject: 'custom headers',
        fallback: () => const CustomHeadersConfig(),
        fromJson: CustomHeadersConfig.fromJson,
        toJson: (config) => config.toJson(),
      ),
    );

class CustomHeadersController
    extends VersionedJsonSettingsController<CustomHeadersConfig> {
  CustomHeadersController() : super(customHeadersStoreProvider);

  Future<void> addHeader(String key, String value) => updatePersisted(
    (current) => current.copyWith(
      headers: [
        ...current.headers,
        CustomHeaderEntry(key: key, value: value),
      ],
    ),
  );

  Future<void> removeHeader(int index) => updatePersisted((current) {
    if (index < 0 || index >= current.headers.length) return null;
    return current.copyWith(headers: [...current.headers]..removeAt(index));
  });

  Future<void> updateHeader(int index, String key, String value) =>
      updatePersisted((current) {
        if (index < 0 || index >= current.headers.length) return null;
        final headers = [...current.headers];
        headers[index] = CustomHeaderEntry(key: key, value: value);
        return current.copyWith(headers: headers);
      });
}
