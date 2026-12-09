import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/core/persistence/sqlite_entity_repository.dart';
import 'package:oh_my_llm/features/settings/application/prompts/settings_entity_controller.dart';
import 'package:oh_my_llm/features/settings/data/prompts/sqlite_memory_prompt_repository.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/memory_prompt.dart';

final memoryPromptsProvider =
    NotifierProvider<MemoryPromptsController, List<MemoryPrompt>>(
      MemoryPromptsController.new,
    );

class MemoryPromptsController extends SettingsEntityController<MemoryPrompt> {
  @override
  SqliteEntityRepository<MemoryPrompt> get repository =>
      ref.read(memoryPromptRepositoryProvider);
}
