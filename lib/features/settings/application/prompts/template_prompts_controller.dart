import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/features/settings/application/prompts/settings_entity_controller.dart';
import 'package:oh_my_llm/features/settings/data/prompts/sqlite_template_prompt_repository.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/template_prompt.dart';

final templatePromptsProvider =
    NotifierProvider<
      SettingsEntityController<TemplatePrompt>,
      List<TemplatePrompt>
    >(() => SettingsEntityController(templatePromptRepositoryProvider));
