import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/features/settings/application/prompts/settings_entity_controller.dart';
import 'package:oh_my_llm/features/settings/data/prompts/sqlite_fixed_prompt_sequence_repository.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/fixed_prompt_sequence.dart';

final fixedPromptSequencesProvider =
    NotifierProvider<
      SettingsEntityController<FixedPromptSequence>,
      List<FixedPromptSequence>
    >(() => SettingsEntityController(fixedPromptSequenceRepositoryProvider));
