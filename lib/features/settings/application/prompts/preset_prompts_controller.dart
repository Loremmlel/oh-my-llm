import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/core/persistence/sqlite_entity_repository.dart';
import 'package:oh_my_llm/features/settings/application/prompts/settings_entity_controller.dart';
import 'package:oh_my_llm/features/settings/data/prompts/preset_prompt_repository.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/preset_prompt.dart';

final presetPromptsProvider =
    NotifierProvider<PresetPromptsController, List<PresetPrompt>>(
      PresetPromptsController.new,
    );

class PresetPromptsController extends SettingsEntityController<PresetPrompt> {
  @override
  SqliteEntityRepository<PresetPrompt> get repository =>
      ref.read(presetPromptRepositoryProvider);

  /// 切换指定预设中某条消息的启用/禁用状态，并持久化到 SQLite。
  Future<void> toggleMessageEnabled(String presetId, String messageId) {
    final preset = state.where((p) => p.id == presetId).firstOrNull;
    if (preset == null) return Future.value();
    final updatedMessages = preset.messages.map((m) {
      if (m.id == messageId) return m.copyWith(enabled: !m.enabled);
      return m;
    }).toList();
    return upsert(preset.copyWith(messages: updatedMessages));
  }

  /// 切换预设级单 System Prompt 模式并持久化。
  Future<void> setSingleSystemPrompt(String presetId, bool enabled) {
    final preset = state.where((p) => p.id == presetId).firstOrNull;
    if (preset == null) return Future.value();
    return upsert(preset.copyWith(singleSystemPrompt: enabled));
  }

  Future<void> setRandomHeader(String presetId, bool enabled) {
    final preset = state.where((p) => p.id == presetId).firstOrNull;
    if (preset == null) return Future.value();
    return upsert(preset.copyWith(randomHeader: enabled));
  }
}
