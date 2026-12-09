import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:oh_my_llm/core/persistence/sqlite_entity_repository.dart';

import 'package:oh_my_llm/features/settings/domain/models/prompts/preset_prompt.dart';

final presetPromptRepository = SqliteEntityRepository<PresetPrompt>(
  tableName: 'preset_prompts',
  selectColumns: 'id, name, messages_json, single_system_prompt, updated_at, syntax, custom_reasoning_tag, random_header',
  insertColumns: 'id, name, messages_json, single_system_prompt, updated_at, syntax, custom_reasoning_tag, random_header',
  insertPlaceholders: '?, ?, ?, ?, ?, ?, ?, ?',
  rowToEntity: (row) {
    final rawMessages = jsonDecode(row['messages_json'] as String) as List;
    final messages = rawMessages
        .map(
          (item) =>
              PromptMessage.fromJson(Map<String, dynamic>.from(item as Map)),
        )
        .toList(growable: false);

    return PresetPrompt(
      id: row['id'] as String,
      name: row['name'] as String,
      syntax: PresetPromptSyntax.fromJson(row['syntax']),
      messages: messages,
      singleSystemPrompt: (row['single_system_prompt'] as int) != 0,
      randomHeader: (row['random_header'] as int) != 0,
      customReasoningTag: row['custom_reasoning_tag'] as String,
      updatedAt: DateTime.parse(row['updated_at'] as String),
    );
  },
  entityToValues: (t) => [
    t.id,
    t.name,
    jsonEncode(t.messages.map((m) => m.toJson()).toList()),
    t.singleSystemPrompt ? 1 : 0,
    t.updatedAt.toIso8601String(),
    t.syntax.name,
    t.customReasoningTag,
    t.randomHeader ? 1 : 0,
  ],
);

final presetPromptRepositoryProvider =
    Provider<SqliteEntityRepository<PresetPrompt>>(
      (ref) => presetPromptRepository,
    );
