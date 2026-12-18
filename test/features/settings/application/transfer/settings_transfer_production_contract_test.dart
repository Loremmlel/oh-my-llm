import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_llm/core/llm/llm_api_protocol.dart';
import 'package:oh_my_llm/core/persistence/app_database.dart';
import 'package:oh_my_llm/core/persistence/app_database_provider.dart';
import 'package:oh_my_llm/core/persistence/shared_preferences_provider.dart';
import 'package:oh_my_llm/features/settings/application/preferences/auto_retry_settings_controller.dart';
import 'package:oh_my_llm/features/settings/application/preferences/custom_headers_controller.dart';
import 'package:oh_my_llm/features/settings/application/preferences/font_size_settings_controller.dart';
import 'package:oh_my_llm/features/settings/application/preferences/motion_settings_controller.dart';
import 'package:oh_my_llm/features/settings/application/preferences/output_processing_settings_controller.dart';
import 'package:oh_my_llm/features/settings/application/preferences/trailing_directive_settings_controller.dart';
import 'package:oh_my_llm/features/settings/application/prompts/fixed_prompt_sequences_controller.dart';
import 'package:oh_my_llm/features/settings/application/prompts/memory_prompts_controller.dart';
import 'package:oh_my_llm/features/settings/application/prompts/preset_prompts_controller.dart';
import 'package:oh_my_llm/features/settings/application/prompts/template_prompts_controller.dart';
import 'package:oh_my_llm/features/settings/application/providers/llm_model_configs_controller.dart';
import 'package:oh_my_llm/features/settings/application/transfer/settings_transfer_coordinator.dart';
import 'package:oh_my_llm/features/settings/application/transfer/settings_transfer_coordinator_provider.dart';
import 'package:oh_my_llm/features/settings/application/worldbooks/world_books_controller.dart';
import 'package:oh_my_llm/features/settings/domain/models/preferences/auto_retry_settings.dart';
import 'package:oh_my_llm/features/settings/domain/models/preferences/custom_headers_config.dart';
import 'package:oh_my_llm/features/settings/domain/models/preferences/font_size_settings.dart';
import 'package:oh_my_llm/features/settings/domain/models/preferences/output_processing_settings.dart';
import 'package:oh_my_llm/features/settings/domain/models/preferences/trailing_directive_settings.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/fixed_prompt_sequence.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/memory_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/preset_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/template_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/models/providers/llm_provider_config.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_import_batch.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_document.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_preparation.dart';
import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_types.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/fixtures.dart';

const expectedFormatVersion = 14;

const expectedSectionKeys = <String>[
  'modelProviders',
  'presetPrompts',
  'memoryPrompts',
  'templatePrompts',
  'fixedPromptSequences',
  'customHeaders',
  'outputProcessing',
  'fontSizeSettings',
  'autoRetrySettings',
  'trailingDirectiveSettings',
];

const expectedCanonicalSections = <String, Object?>{
  'modelProviders': <Object?>[
    <String, Object?>{
      'id': 'snapshot-provider',
      'name': '快照服务商',
      'apiUrl': 'https://api.example.test/v1',
      'apiKey': 'test-provider-secret',
      'apiProtocol': 'responses',
      'models': <Object?>[
        <String, Object?>{
          'id': 'snapshot-model',
          'displayName': '快照模型',
          'modelName': 'snapshot-model-name',
          'supportsReasoning': true,
          'supportsImageInput': true,
        },
      ],
    },
  ],
  'presetPrompts': <Object?>[
    <String, Object?>{
      'id': 'snapshot-preset',
      'name': '快照预设',
      'syntax': 'plain',
      'messages': <Object?>[
        <String, Object?>{
          'id': 'snapshot-message',
          'role': 'system',
          'title': '系统消息',
          'content': '快照系统内容',
          'placement': 'before',
          'enabled': true,
        },
      ],
      'singleSystemPrompt': false,
      'randomHeader': false,
      'customReasoningTag': '',
      'updatedAt': '2026-08-19T00:00:00.000Z',
    },
  ],
  'memoryPrompts': <Object?>[
    <String, Object?>{
      'id': 'snapshot-memory',
      'name': '快照记忆',
      'content': '快照记忆内容',
      'updatedAt': '2026-08-19T00:00:00.000Z',
    },
  ],
  'templatePrompts': <Object?>[
    <String, Object?>{
      'id': 'snapshot-template',
      'title': '快照模板',
      'content': '固定模板正文',
      'variables': <Object?>[],
      'updatedAt': '2026-08-19T00:00:00.000Z',
    },
  ],
  'fixedPromptSequences': <Object?>[
    <String, Object?>{
      'id': 'snapshot-sequence',
      'name': '快照序列',
      'steps': <Object?>[
        <String, Object?>{
          'id': 'snapshot-step',
          'title': '第一步',
          'content': '快照步骤内容',
        },
      ],
      'updatedAt': '2026-08-19T00:00:00.000Z',
    },
  ],
  'customHeaders': <String, Object?>{
    'headers': <Object?>[
      <String, Object?>{'key': 'X-Test-Token', 'value': 'test-header-secret'},
    ],
  },
  'outputProcessing': <String, Object?>{
    'rules': <Object?>[
      <String, Object?>{
        'id': 'snapshot-rule',
        'title': '快照规则',
        'pattern': '秘密模式',
        'replacement': '[已替换]',
        'order': 2,
        'enabled': true,
      },
    ],
  },
  'fontSizeSettings': <String, Object?>{
    'bodyFontSize': 18.5,
    'uiFontScale': 1.15,
    'baseFontWeight': 500,
  },
  'autoRetrySettings': <String, Object?>{
    'maxJitterSeconds': 7,
    'maxRetryCount': 3,
    'retryMode': 'fixedInterval',
    'retryOnAbnormalFinishReason': true,
    'retryOnTimeout': true,
    'timeoutSeconds': 45,
  },
  'trailingDirectiveSettings': <String, Object?>{
    'content': '请根据上一条消息作答',
    'alternatingMode': true,
  },
};

Future<({ProviderContainer container, SettingsTransferCoordinator coordinator})>
_newContainer() async {
  SharedPreferences.setMockInitialValues({});
  final preferences = await SharedPreferences.getInstance();
  final database = AppDatabase.inMemory();
  final container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(database),
      sharedPreferencesProvider.overrideWithValue(preferences),
    ],
  );
  addTearDown(container.dispose);
  addTearDown(database.close);
  return (
    container: container,
    coordinator: container.read(settingsTransferCoordinatorProvider),
  );
}

void main() {
  test('世界书独立分组交换保留标题正文顺序与启停', () async {
    final source = await _newContainer();
    final base = TestFixtures.worldBook();
    final book = base.copyWith(
      entries: [base.entries.single.copyWith(enabled: false)],
    );
    await source.container.read(worldBooksProvider.notifier).upsert(book);
    final exported = source.coordinator.exportGroups({
      SettingsTransferGroup.worldBooks,
    }) as SettingsExportBatch;
    expect(exported.document.sections.keys, ['worldBooks']);
    final destination = await _newContainer();
    final ready = destination.coordinator.prepareDocument(
      exported.document,
    ) as SettingsImportReady;
    expect(
      await ready.batch.execute(confirmedSensitive: false),
      isA<SettingsImportSuccess>(),
    );
    expect(destination.container.read(worldBooksProvider).single, book);
    expect(
      destination.coordinator.prepareDocument(exported.document),
      isA<SettingsImportNoChanges>(),
    );
  });

  test('全量导出按协议排序并在敏感确认后写入新容器，重复执行被拒绝', () async {
    final (:coordinator, :container) = await _newContainer();
    await _seedFixtures(container);
    await container.read(reduceMotionProvider.notifier).save(true);
    final batch = coordinator.exportGroups(
      SettingsTransferGroup.values.toSet(),
    ) as SettingsExportBatch;
    expect(
      coordinator.groups.map((descriptor) => descriptor.group),
      SettingsTransferGroup.values,
    );
    expect(
      coordinator.groups.map((descriptor) => descriptor.containsSensitive),
      [true, false, false, true, false, false, false],
    );
    expect(batch.containsSensitive, isTrue);
    final actualSections = batch.document.sections;
    final document = batch.document;

    expect(actualSections.keys.toList(), expectedSectionKeys);
    expect(document.toJson()['formatVersion'], expectedFormatVersion);
    expect(
      document.toJson()['identifier'],
      SettingsTransferDocument.identifier,
    );
    expect(_sanitize(actualSections), _sanitize(expectedCanonicalSections));
    expect(
      ((actualSections['modelProviders']! as List).single as Map)['apiKey'],
      'test-provider-secret',
    );
    expect(
      (((actualSections['customHeaders']! as Map)['headers']! as List).single
          as Map)['value'],
      'test-header-secret',
    );
    expect(batch.summaryItems.map((item) => item.key), expectedSectionKeys);
    expect(
      batch.exposeJson(confirmedSensitive: false),
      isA<SettingsExportSensitiveConfirmationRequired>(),
    );
    final exposed =
        batch.exposeJson(confirmedSensitive: true) as SettingsExportJsonExposed;
    expect(exposed.text, contains('test-provider-secret'));

    final destination = await _newContainer();
    final ready = destination.coordinator.prepareJson(
      exposed.text,
    ) as SettingsImportReady;
    expect(
      ready.batch.summaryItems.map((item) => item.key),
      expectedSectionKeys,
    );
    expect(
      await ready.batch.execute(confirmedSensitive: false),
      isA<SettingsImportSensitiveConfirmationRequired>(),
    );
    expect(destination.container.read(llmProviderConfigsProvider), isEmpty);
    expect(destination.container.read(memoryPromptsProvider), isEmpty);
    expect(
      await ready.batch.execute(confirmedSensitive: true),
      isA<SettingsImportSuccess>(),
    );
    expect(
      await ready.batch.execute(confirmedSensitive: true),
      isA<SettingsImportAlreadyConsumed>(),
    );
    final reexported = destination.coordinator.exportGroups(
      SettingsTransferGroup.values.toSet(),
    ) as SettingsExportBatch;
    expect(destination.container.read(reduceMotionProvider), isFalse);
    expect(reexported.document.sections, document.sections);
  });

  test('空提示词集合省略，预览后本地新增同一项会刷新合并计数且不写入', () async {
    final (:coordinator, :container) = await _newContainer();
    expect(
      coordinator.exportGroups({SettingsTransferGroup.prompts}),
      isA<SettingsExportNoContent>(),
    );
    final first = _memoryFixture();
    final second = TestFixtures.memoryPrompt(id: 'another');
    final ready = coordinator.prepareDocument(
      SettingsTransferDocument(
        sections: {
          'memoryPrompts': [first.toJson(), second.toJson()],
        },
      ),
    ) as SettingsImportReady;
    await container.read(memoryPromptsProvider.notifier).upsert(first);
    final stale = await ready.batch.execute(
      confirmedSensitive: false,
    ) as SettingsImportStalePreview;
    expect(stale.refreshedBatch.summaryItems.single.count, 1);
    expect(container.read(memoryPromptsProvider), [first]);
  });

  test('服务商专用合并保留本地身份并追加新模型', () async {
    final (:coordinator, :container) = await _newContainer();
    final local = _providerFixture();
    final incoming = LlmProviderConfig(
      id: 'incoming-provider',
      name: '传入服务商',
      apiUrl: 'https://api.example.test',
      apiKey: local.apiKey,
      apiProtocol: local.apiProtocol,
      models: const [
        LlmProviderModelConfig(
          id: 'incoming-model',
          displayName: '新模型',
          modelName: 'new-model',
          supportsReasoning: false,
        ),
      ],
    );
    await container
        .read(llmProviderConfigsProvider.notifier)
        .replaceAllAfterImport([local]);

    final ready = coordinator.prepareDocument(
      SettingsTransferDocument(
        sections: {
          'modelProviders': [incoming.toJson()],
        },
      ),
    ) as SettingsImportReady;
    expect(
      '${ready.batch.summaryItems.single.label} '
      '${ready.batch.summaryItems.single.trailingText}',
      isNot(contains(local.apiKey)),
    );
    await ready.batch.execute(confirmedSensitive: true);

    final merged = container.read(llmProviderConfigsProvider).single;
    expect(merged.id, local.id);
    expect(merged.models.map((model) => model.modelName), [
      'snapshot-model-name',
      'new-model',
    ]);
  });

  test('宏预设交换保留语法、开关与注入排序，不与普通文本去重', () async {
    final (:coordinator, :container) = await _newContainer();
    final plain = _presetFixture();
    await container.read(presetPromptsProvider.notifier).upsert(plain);
    final incoming = plain.copyWith(
      id: 'incoming',
      syntax: PresetPromptSyntax.sillyTavernSubsetV1,
      randomHeader: true,
      customReasoningTag: 'thinking_diy',
      messages: [
        plain.messages.single.copyWith(
          sourceIdentifier: 'source',
          importInsertionOrder: 2,
          enabled: false,
        ),
      ],
    );
    final ready = coordinator.prepareDocument(
      SettingsTransferDocument(
        sections: {
          'presetPrompts': [incoming.toJson()],
        },
      ),
    ) as SettingsImportReady;
    await ready.batch.execute(confirmedSensitive: false);
    final saved = container
        .read(presetPromptsProvider)
        .singleWhere((p) => p.syntax == incoming.syntax);
    expect(saved.messages, incoming.messages);
    expect(saved.customReasoningTag, 'thinking_diy');
    expect(saved.randomHeader, isTrue);
    expect(
      coordinator.prepareDocument(
        SettingsTransferDocument(
          sections: {
            'presetPrompts': [saved.toJson()],
          },
        ),
      ),
      isA<SettingsImportNoChanges>(),
    );
  });

  test('仅随机头部开关不同的预设不会按内容去重', () async {
    final (:coordinator, :container) = await _newContainer();
    final plain = _presetFixture();
    await container.read(presetPromptsProvider.notifier).upsert(plain);
    final ready = coordinator.prepareDocument(
      SettingsTransferDocument(
        sections: {
          'presetPrompts': [
            plain.copyWith(id: 'incoming-header', randomHeader: true).toJson(),
          ],
        },
      ),
    ) as SettingsImportReady;
    await ready.batch.execute(confirmedSensitive: false);
    expect(
      container.read(presetPromptsProvider).map((p) => p.randomHeader),
      containsAll([true, false]),
    );
  });

  test('四类提示词按内容等价规则去重', () async {
    final (:coordinator, :container) = await _newContainer();
    final now = DateTime.utc(2026, 8, 19);
    final preset = _presetFixture();
    final memory = _memoryFixture();
    final template = _templateFixture();
    final sequence = _sequenceFixture();
    await container.read(presetPromptsProvider.notifier).upsert(preset);
    await container.read(memoryPromptsProvider.notifier).upsert(memory);
    await container.read(templatePromptsProvider.notifier).upsert(template);
    await container
        .read(fixedPromptSequencesProvider.notifier)
        .upsert(sequence);

    final result = coordinator.prepareDocument(
      SettingsTransferDocument(
        sections: {
          'presetPrompts': [
            preset
                .copyWith(
                  id: 'incoming-preset',
                  name: '另一个名字',
                  updatedAt: now.add(const Duration(days: 1)),
                  messages: [
                    preset.messages.single.copyWith(id: 'incoming-message'),
                  ],
                )
                .toJson(),
          ],
          'memoryPrompts': [
            memory
                .copyWith(
                  id: 'incoming-memory',
                  name: '另一个名字',
                  updatedAt: now.add(const Duration(days: 1)),
                )
                .toJson(),
          ],
          'templatePrompts': [
            template
                .copyWith(
                  id: 'incoming-template',
                  title: '另一个标题',
                  updatedAt: now.add(const Duration(days: 1)),
                )
                .toJson(),
          ],
          'fixedPromptSequences': [
            sequence
                .copyWith(
                  id: 'incoming-sequence',
                  name: '另一个名字',
                  updatedAt: now.add(const Duration(days: 1)),
                  steps: [sequence.steps.single.copyWith(id: 'incoming-step')],
                )
                .toJson(),
          ],
        },
      ),
    );

    expect(result, isA<SettingsImportNoChanges>());
  });

  test('模板编译失败、服务商缺少协议和错误 payload 形状均被拒绝', () async {
    final (:coordinator, :container) = await _newContainer();
    final provider = _providerFixture().toJson()..remove('apiProtocol');
    final invalidTemplate = _templateFixture()
        .copyWith(content: '{{#if 人称 == "一"}}\n未闭合内容')
        .toJson();
    final invalidDocuments = [
      SettingsTransferDocument(
        sections: {
          'modelProviders': [provider],
        },
      ),
      SettingsTransferDocument(
        sections: {
          'templatePrompts': [invalidTemplate],
        },
      ),
      SettingsTransferDocument(
        sections: {
          'presetPrompts': [1],
        },
      ),
      SettingsTransferDocument(sections: const {'customHeaders': []}),
    ];

    for (final document in invalidDocuments) {
      expect(
        coordinator.prepareDocument(document),
        isA<SettingsImportInvalidSectionPayload>(),
      );
    }
  });

  test('Header 与输出规则的空对象保留清空语义且摘要不泄露内容', () async {
    final (:coordinator, :container) = await _newContainer();
    final empty = coordinator.exportGroups({
      SettingsTransferGroup.network,
    }) as SettingsExportBatch;
    expect(
      empty.summaryItems.single.action,
      SettingsTransferSummaryAction.clear,
    );
    expect(empty.document.sections['customHeaders'], {'headers': <Object?>[]});
    await container
        .read(customHeadersProvider.notifier)
        .save(_headersFixture());
    await container
        .read(outputProcessingSettingsProvider.notifier)
        .save(_outputFixture());

    final ready = coordinator.prepareDocument(
      SettingsTransferDocument(
        sections: {
          'customHeaders': {'headers': <Object?>[]},
          'outputProcessing': {'rules': <Object?>[]},
        },
      ),
    ) as SettingsImportReady;

    expect(ready.batch.summaryItems.map((item) => item.action), [
      SettingsTransferSummaryAction.clear,
      SettingsTransferSummaryAction.clear,
    ]);
    expect(ready.batch.summaryItems.map((item) => item.trailingText), [
      '清空',
      '清空',
    ]);
    expect(
      ready.batch.summaryItems.join(),
      isNot(contains('test-header-secret')),
    );
  });

  test('v13 缺失界面缩放与基础字重的字体设置按默认值导入', () async {
    final (:coordinator, :container) = await _newContainer();
    const raw =
        '{"identifier":"${SettingsTransferDocument.identifier}",'
        '"formatVersion":13,'
        '"sections":{"fontSizeSettings":{"bodyFontSize":19}}}';
    final ready = coordinator.prepareJson(raw) as SettingsImportReady;
    expect(
      await ready.batch.execute(confirmedSensitive: false),
      isA<SettingsImportSuccess>(),
    );
    expect(
      container.read(fontSizeSettingsProvider),
      const FontSizeSettings(bodyFontSize: 19),
    );
  });
}

Future<void> _seedFixtures(ProviderContainer container) async {
  await container
      .read(llmProviderConfigsProvider.notifier)
      .replaceAllAfterImport([_providerFixture()]);
  await container.read(presetPromptsProvider.notifier).upsert(_presetFixture());
  await container.read(memoryPromptsProvider.notifier).upsert(_memoryFixture());
  await container
      .read(templatePromptsProvider.notifier)
      .upsert(_templateFixture());
  await container
      .read(fixedPromptSequencesProvider.notifier)
      .upsert(_sequenceFixture());
  await container.read(customHeadersProvider.notifier).save(_headersFixture());
  await container
      .read(outputProcessingSettingsProvider.notifier)
      .save(_outputFixture());
  await container
      .read(fontSizeSettingsProvider.notifier)
      .save(_fontSizeFixture());
  await container
      .read(autoRetrySettingsProvider.notifier)
      .save(_retryFixture());
  await container
      .read(trailingDirectiveSettingsProvider.notifier)
      .save(_trailingDirectiveFixture());
}

Object? _sanitize(Object? value, [List<String> path = const []]) {
  if (value is Map) {
    return <String, Object?>{
      for (final entry in value.entries)
        entry.key as String: _sanitize(entry.value, [
          ...path,
          entry.key as String,
        ]),
    };
  }
  if (value is List) {
    return [for (final item in value) _sanitize(item, path)];
  }
  if (path.lastOrNull == 'apiKey' ||
      (path.contains('headers') && path.lastOrNull == 'value')) {
    return '<secret>';
  }
  return value;
}

LlmProviderConfig _providerFixture() {
  return const LlmProviderConfig(
    id: 'snapshot-provider',
    name: '快照服务商',
    apiUrl: 'https://api.example.test/v1',
    apiKey: 'test-provider-secret',
    apiProtocol: LlmApiProtocol.responses,
    models: [
      LlmProviderModelConfig(
        id: 'snapshot-model',
        displayName: '快照模型',
        modelName: 'snapshot-model-name',
        supportsReasoning: true,
        supportsImageInput: true,
      ),
    ],
  );
}

PresetPrompt _presetFixture() {
  return PresetPrompt(
    id: 'snapshot-preset',
    name: '快照预设',
    messages: const [
      PromptMessage(
        id: 'snapshot-message',
        role: PromptMessageRole.system,
        title: '系统消息',
        content: '快照系统内容',
        placement: PromptMessagePlacement.before,
        enabled: true,
      ),
    ],
    updatedAt: DateTime.utc(2026, 8, 19),
  );
}

MemoryPrompt _memoryFixture() => MemoryPrompt(
  id: 'snapshot-memory',
  name: '快照记忆',
  content: '快照记忆内容',
  updatedAt: DateTime.utc(2026, 8, 19),
);

TemplatePrompt _templateFixture() => TemplatePrompt(
  id: 'snapshot-template',
  title: '快照模板',
  content: '固定模板正文',
  variables: const [],
  updatedAt: DateTime.utc(2026, 8, 19),
);

FixedPromptSequence _sequenceFixture() => FixedPromptSequence(
  id: 'snapshot-sequence',
  name: '快照序列',
  steps: const [
    FixedPromptSequenceStep(
      id: 'snapshot-step',
      title: '第一步',
      content: '快照步骤内容',
    ),
  ],
  updatedAt: DateTime.utc(2026, 8, 19),
);

CustomHeadersConfig _headersFixture() => const CustomHeadersConfig(
  headers: [
    CustomHeaderEntry(key: 'X-Test-Token', value: 'test-header-secret'),
  ],
);

OutputProcessingSettings _outputFixture() => const OutputProcessingSettings(
  rules: [
    OutputRegexRule(
      id: 'snapshot-rule',
      title: '快照规则',
      pattern: '秘密模式',
      replacement: '[已替换]',
      order: 2,
      enabled: true,
    ),
  ],
);

FontSizeSettings _fontSizeFixture() => const FontSizeSettings(
  bodyFontSize: 18.5,
  uiFontScale: 1.15,
  baseFontWeight: 500,
);

AutoRetrySettings _retryFixture() => const AutoRetrySettings(
  maxJitterSeconds: 7,
  maxRetryCount: 3,
  retryMode: RetryMode.fixedInterval,
  retryOnAbnormalFinishReason: true,
  retryOnTimeout: true,
  timeoutSeconds: 45,
);

TrailingDirectiveSettings _trailingDirectiveFixture() =>
    const TrailingDirectiveSettings(
      content: '请根据上一条消息作答',
      alternatingMode: true,
    );
