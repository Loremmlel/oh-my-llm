import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:oh_my_llm/core/persistence/settings_key_value_store.dart';
import 'package:oh_my_llm/core/persistence/versioned_json_store.dart';

import 'package:oh_my_llm/features/settings/application/preferences/versioned_json_settings_controller.dart';
import 'package:oh_my_llm/features/settings/domain/models/preferences/output_processing_settings.dart';

const String outputProcessingSettingsStorageKey = 'settings.output_processing';

final outputProcessingSettingsProvider =
    NotifierProvider<
      OutputProcessingSettingsController,
      OutputProcessingSettings
    >(
      () => VersionedJsonSettingsController(
        outputProcessingSettingsStoreProvider,
      ),
    );

final outputProcessingSettingsStoreProvider =
    Provider<VersionedJsonStore<OutputProcessingSettings>>(
      (ref) => VersionedJsonStore<OutputProcessingSettings>(
        storage: ref.watch(settingsKeyValueStoreProvider),
        key: outputProcessingSettingsStorageKey,
        subject: 'output processing settings',
        fallback: () => const OutputProcessingSettings(),
        fromJson: OutputProcessingSettings.fromJson,
        toJson: (settings) => settings.toJson(),
      ),
    );

typedef OutputProcessingSettingsController =
    VersionedJsonSettingsController<OutputProcessingSettings>;
