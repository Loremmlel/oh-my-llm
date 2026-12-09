import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:oh_my_llm/core/persistence/settings_key_value_store.dart';
import 'package:oh_my_llm/core/persistence/versioned_json_store.dart';
import 'package:oh_my_llm/features/settings/application/preferences/versioned_json_settings_controller.dart';
import 'package:oh_my_llm/features/settings/domain/models/preferences/chat_defaults.dart';

const String chatDefaultsStorageKey = 'settings.chat_defaults';

final chatDefaultsStoreProvider = Provider<VersionedJsonStore<ChatDefaults>>(
  (ref) => VersionedJsonStore(
    storage: ref.watch(settingsKeyValueStoreProvider),
    key: chatDefaultsStorageKey,
    subject: 'chat defaults',
    fallback: () => const ChatDefaults(),
    fromJson: ChatDefaults.fromJson,
    toJson: (defaults) => defaults.toJson(),
  ),
);

final chatDefaultsProvider =
    NotifierProvider<ChatDefaultsController, ChatDefaults>(
      ChatDefaultsController.new,
    );

/// 聊天页最近一次选择记忆控制器。
class ChatDefaultsController
    extends VersionedJsonSettingsController<ChatDefaults> {
  ChatDefaultsController() : super(chatDefaultsStoreProvider);

  Future<void> rememberModelId(String? modelId) => updatePersisted(
    (current) => current.copyWith(
      defaultModelId: modelId,
      clearDefaultModelId: modelId == null,
    ),
  );

  Future<void> rememberPresetPromptId(String? presetPromptId) =>
      updatePersisted(
        (current) => current.copyWith(
          defaultPresetPromptId: presetPromptId,
          clearDefaultPresetPromptId: presetPromptId == null,
        ),
      );

  Future<void> clearRememberedModelIdIfMatches(String modelId) =>
      updatePersisted(
        (current) => current.defaultModelId == modelId
            ? current.copyWith(clearDefaultModelId: true)
            : null,
      );

  Future<void> clearRememberedPresetPromptIdIfMatches(String presetPromptId) =>
      updatePersisted(
        (current) => current.defaultPresetPromptId == presetPromptId
            ? current.copyWith(clearDefaultPresetPromptId: true)
            : null,
      );
}
