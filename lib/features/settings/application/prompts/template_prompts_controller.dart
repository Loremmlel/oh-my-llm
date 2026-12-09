import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/core/persistence/sqlite_entity_repository.dart';
import 'package:oh_my_llm/features/settings/application/prompts/settings_entity_controller.dart';
import 'package:oh_my_llm/features/settings/data/prompts/template_prompt_repository.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/template_prompt.dart';

final templatePromptsProvider =
    NotifierProvider<TemplatePromptsController, List<TemplatePrompt>>(
      TemplatePromptsController.new,
    );

class TemplatePromptsController
    extends SettingsEntityController<TemplatePrompt> {
  @override
  SqliteEntityRepository<TemplatePrompt> get repository =>
      ref.read(templatePromptRepositoryProvider);
}
