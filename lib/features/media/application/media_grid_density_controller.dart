import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:oh_my_llm/core/constants/app_layout_density.dart';
import 'package:oh_my_llm/core/persistence/browse_preference_controller.dart';
import 'package:oh_my_llm/core/persistence/shared_preferences_provider.dart';

const String mediaGridDensityStorageKey = 'app.feature.media.grid_density';

final mediaGridDensityDefaultProvider = Provider<AppLayoutDensity>(
  (ref) => AppLayoutDensity.standard,
);

final mediaGridDensityProvider =
    NotifierProvider<MediaGridDensityController, AppLayoutDensity>(
      MediaGridDensityController.new,
    );

class MediaGridDensityController
    extends BrowsePreferenceController<AppLayoutDensity> {
  @override
  AppLayoutDensity build() {
    final fallback = ref.watch(mediaGridDensityDefaultProvider);
    final raw = ref
        .watch(sharedPreferencesProvider)
        .getString(mediaGridDensityStorageKey);
    return switch (raw) {
      'compact' => AppLayoutDensity.compact,
      'standard' => AppLayoutDensity.standard,
      'comfortable' => AppLayoutDensity.comfortable,
      _ => fallback,
    };
  }

  Future<void> select(AppLayoutDensity density) => remember(
    density,
    (value) => ref
        .read(sharedPreferencesProvider)
        .setString(mediaGridDensityStorageKey, value.name),
  );
}
