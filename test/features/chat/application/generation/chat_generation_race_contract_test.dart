import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_llm/core/llm/llm_api_protocol.dart';
import 'package:oh_my_llm/core/llm/llm_event.dart';
import 'package:oh_my_llm/core/llm/llm_reasoning_effort.dart';
import 'package:oh_my_llm/core/persistence/app_database.dart';
import 'package:oh_my_llm/core/persistence/app_database_provider.dart';
import 'package:oh_my_llm/core/persistence/shared_preferences_provider.dart';
import 'package:oh_my_llm/core/persistence/versioned_json_storage.dart';
import 'package:oh_my_llm/features/chat/application/generation/chat_generation_lifecycle.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_conversation_repository.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_generation_client.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_controller.dart';
import 'package:oh_my_llm/features/chat/domain/chat_error_messages.dart';
import 'package:oh_my_llm/features/settings/data/providers/llm_model_config_repository.dart';
import 'package:oh_my_llm/features/settings/domain/models/providers/llm_model_config.dart';
import 'package:oh_my_llm/features/settings/domain/models/providers/llm_provider_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/async/async_test_signals.dart';
import '../../../../helpers/chat/controllable_chat_conversation_repository.dart';
import '../../../../helpers/chat/fake_chat_generation_client.dart';
import '../../../../helpers/fixtures.dart';

/// generation 生命周期的串行化竞态契约。
///
/// 这些测试用 [ControllableChatConversationRepository] 的 gate 在 generation
/// 关键 checkpoint（pending / terminal / stop save）真正写入前精确同步，
/// 验证串行 run 的竞态不变量：并发 command / stop 收敛到单一既定的结果。
/// 不依赖毫秒级 timing：所有时序由 gate 的 reached / release 决定。
///
void main() {
  late AppDatabase database;
  late ControllableChatConversationRepository repository;
  late FakeChatGenerationClient fakeClient;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      llmModelConfigsStorageKey: VersionedJsonStorage.encodeObjectList(
        items: const [
          LlmProviderConfig(
            id: 'provider-1',
            name: 'Test Provider',
            apiUrl: 'https://api.example.com/v1/chat/completions',
            apiKey: 'sk-test',
            apiProtocol: LlmApiProtocol.chatCompletions,
            models: [
              LlmProviderModelConfig(
                id: 'model-1',
                displayName: 'Test Model',
                modelName: 'test-model',
                supportsReasoning: false,
              ),
            ],
          ),
        ],
        toJson: (provider) => provider.toJson(),
      ),
    });
    database = AppDatabase.inMemory();
    repository = ControllableChatConversationRepository(database);
    fakeClient = FakeChatGenerationClient();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        chatGenerationClientProvider.overrideWithValue(fakeClient.call),
        chatConversationRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(() {
      container.dispose();
      database.close();
    });
  });

  Future<void> sendMsg(String content, {Duration? retryDelay}) => container
      .read(chatSessionsProvider.notifier)
      .sendMessage(
        content: content,
        modelConfig: _testModel,
        presetPrompt: null,
        reasoningEnabled: false,
        reasoningEffort: ReasoningEffort.medium,
        retryDelay: retryDelay,
      );

  const defaultTimeout = Duration(seconds: 5);

  test('检查点写入期间保持忙碌，落盘失败后保留原会话与历史版本', () async {
    fakeClient.enqueueChunks(['首轮回复']);
    await sendMsg('用于总结的消息');
    final before = container.read(chatSessionsProvider);
    final gate = repository.gateSave(repository.saveCallCount + 1);
    fakeClient.enqueueChunks(['检查点总结']);
    final pending = container
        .read(chatSessionsProvider.notifier)
        .createCheckpoint(
          modelConfig: _testModel,
          memoryPrompt: TestFixtures.memoryPrompt(id: 'memory'),
          reasoningEnabled: false,
          reasoningEffort: ReasoningEffort.medium,
        );

    await gate.reached.future.timeout(defaultTimeout);
    expect(container.read(isChatBusyProvider), isTrue);
    expect(
      container.read(activeChatConversationProvider),
      before.activeConversation,
    );

    final error = StateError('模拟检查点落盘失败');
    repository.releaseSave(gate.index, error: error);
    await expectLater(pending, throwsA(same(error)));
    final after = container.read(chatSessionsProvider);
    expect(container.read(isChatBusyProvider), isFalse);
    expect(after.activeConversation, before.activeConversation);
    expect(after.conversationSummaries, before.conversationSummaries);
    expect(after.historyRevision, before.historyRevision);
  });

  group('serialized generation run contract', () {
    test('同一事件循环并发发送只接纳第一个 command', () async {
      repository.gateSave(1);
      fakeClient.enqueueChunks(['A-reply']);

      final sendA = sendMsg('AAA');
      final sendB = sendMsg('BBB');
      await sendB.timeout(defaultTimeout);
      await repository.awaitReached(1);

      var state = container.read(chatSessionsProvider);
      expect(fakeClient.requestHistory, isEmpty);
      expect(
        state.activeConversation.messages.any((m) => m.content == 'BBB'),
        isFalse,
      );

      repository.releaseSave(1);
      await sendA.timeout(defaultTimeout);

      state = container.read(chatSessionsProvider);
      expect(fakeClient.requestHistory, hasLength(1));
      expect(
        state.activeConversation.messages.any((m) => m.content == 'AAA'),
        isTrue,
      );
      expect(
        state.activeConversation.messages.any((m) => m.content == 'BBB'),
        isFalse,
      );
      expect(state.activeConversation.messages.last.content, 'A-reply');
    });

    // ── 旧 run terminal durable 完成前新 command 被拒 ────────────────────────
    test('A preparing stop 的 stop save 期间保持 busy，新 command 被拒', () async {
      repository.gateSave(1); // A pending save
      repository.gateSave(2); // A stop save
      final streamController = StreamController<LlmTextDelta>();
      // preparing stop 路径下 streamController 不会被 listen，单订阅 controller 无
      // 消费者时 close 的 done future 不完成；用 void lambda 避免 tearDown await 它。
      addTearDown(() {
        unawaited(streamController.close());
      });
      fakeClient.enqueueStream(streamController.stream);

      final sendAFuture = sendMsg('AAA');
      await repository.awaitReached(1); // A 停在 preparing（pending save）

      // preparing stop：记录停止意图，等待 pending save 后串行写 stop save。
      final stopAFuture = container
          .read(chatSessionsProvider.notifier)
          .stopStreaming();
      repository.releaseSave(1); // pending 完成，run 检测 stopIntent -> stop save
      await repository.awaitReached(2); // A 正在写 stop save，仍 busy

      // stop save 期间 busy 为 true，新 generation command 必须被拒。
      expect(container.read(isChatBusyProvider), isTrue);
      await sendMsg('BBB'); // 被 busy guard 拒绝，立即返回
      expect(fakeClient.requestHistory, isEmpty); // B 未发起网络请求
      expect(
        container
            .read(chatSessionsProvider)
            .activeConversation
            .messages
            .any((m) => m.content == 'BBB'),
        isFalse,
      ); // B 的 user message 未追加

      repository.releaseSave(2); // stop save 完成
      await stopAFuture.timeout(defaultTimeout);
      await sendAFuture.timeout(defaultTimeout);

      expect(
        container.read(chatSessionsProvider).generation?.phase,
        ChatGenerationPhase.cancelled,
      );
    });

    // ── concurrent stop 返回同一 completion，不重复保存 ───────────────────────
    test(
      'streaming stop save 被 gate 阻塞时并发两次 stop：只发生一次 terminal save',
      () async {
        repository.gateSave(1); // pending
        repository.gateSave(2); // stop save
        final controlled = fakeClient.enqueueControlledStream();
        addTearDown(controlled.close);

        final sendFuture = sendMsg('hello');
        await repository.awaitReached(1);
        repository.releaseSave(1); // pending 完成，进入 streaming
        await controlled.listened; // 等待 run 开始监听受控流
        controlled.add(const LlmTextDelta(contentDelta: '部分'));
        await waitForProviderState(
          container: container,
          provider: chatSessionsProvider,
          matches: (s) => s.streamingReply?.content.contains('部分') ?? false,
          description: 'chunk 增量写入 streamingReply',
        );

        final stop1 = container
            .read(chatSessionsProvider.notifier)
            .stopStreaming();
        await repository.awaitReached(2); // 第一次 stop 的 save 进入 gate

        final saveCountBefore = repository.saveCallCount;
        // 第二次 stop：幂等。requestStop 的 _stopIntent guard 同步短路，不向串行
        // 通道入队任何动作，save 计数可同步断言，无需任何让路。
        final stop2 = container
            .read(chatSessionsProvider.notifier)
            .stopStreaming();
        expect(repository.saveCallCount, saveCountBefore); // 无新 save

        repository.releaseSave(2);
        await stop1.timeout(defaultTimeout);
        await stop2.timeout(defaultTimeout);
        await sendFuture.timeout(defaultTimeout);

        // pending(1) + 一次 stop save(2)，无第二次 stop save。
        expect(repository.saveCallCount, 2);
      },
    );

    // ── finalizing 不可取消，stop 不覆盖既定 outcome ─────────────────────────
    test(
      'attempt completed 到 terminal projection 间 stop：无 cancelled save',
      () async {
        repository.gateSave(1); // pending
        repository.gateSave(2); // terminal success save
        final controlled = fakeClient.enqueueControlledStream();
        addTearDown(controlled.close);

        final sendFuture = sendMsg('hello');
        await repository.awaitReached(1);
        repository.releaseSave(1);
        await controlled.listened; // 等待 run 开始监听受控流
        controlled.add(const LlmTextDelta(contentDelta: '回复'));
        await controlled
            .close(); // onDone -> attempt completed -> terminal save
        await repository.awaitReached(2); // terminal save 进入（finalizing）

        // finalizing 期间 stop：stop action 入队后在 completeAttempt 返回、终态
        // 提交之后执行，被 _outcome guard 短路——不改 outcome、不写 cancelled save。
        final saveBefore = repository.saveCallCount;
        final stopFuture = container
            .read(chatSessionsProvider.notifier)
            .stopStreaming();
        expect(repository.saveCallCount, saveBefore); // 无 cancelled save

        repository.releaseSave(2);
        await stopFuture.timeout(defaultTimeout);
        await sendFuture.timeout(defaultTimeout);
        expect(
          container.read(chatSessionsProvider).generation?.phase,
          ChatGenerationPhase.succeeded,
        );
        expect(
          container.read(chatSessionsProvider).generation?.outcome,
          isA<ChatGenerationSuccess>(),
        );
      },
    );

    // ── persistence 失败只得到一次 persistenceFailed ─────────────────────────
    test('pending save 失败：只得到一次 persistenceFailed，不重试不发请求', () async {
      repository.gateSave(1); // pending save
      fakeClient.enqueueChunks(['回复']); // 不应被消费
      final sendFuture = sendMsg('hello');
      await repository.awaitReached(1);
      repository.releaseSave(1, error: Exception('pending 失败'));
      await sendFuture.timeout(defaultTimeout);

      final state = container.read(chatSessionsProvider);
      expect(state.generation?.phase, ChatGenerationPhase.persistenceFailed);
      expect(state.errorMessage, ChatErrorMessages.persistenceFailed);
      expect(fakeClient.requestHistory, isEmpty); // 未发起网络请求
      expect(repository.saveCallCount, 1); // 只一次 save（pending），无重试
    });

    test('重试中间落盘失败时终止重试，不发出下一请求', () async {
      container
          .read(chatSessionsProvider.notifier)
          .updateActiveConversationPreferences(autoRetryEnabled: true);
      // 跳过偏好更新与 pending 写入，拦截空回复后的中间保存。
      final save = repository.gateSave(repository.saveCallCount + 2);
      fakeClient.enqueueChunks(['']);
      fakeClient.enqueueChunks(['成功']);

      final sending = sendMsg('测试重试中间持久化失败', retryDelay: Duration.zero);
      await save.reached.future;
      repository.releaseSave(save.index, error: StateError('中间保存失败'));
      await sending.timeout(defaultTimeout);

      final state = container.read(chatSessionsProvider);
      expect(fakeClient.requestHistory, hasLength(1));
      expect(state.generation?.phase, ChatGenerationPhase.persistenceFailed);
      expect(state.errorMessage, ChatErrorMessages.persistenceFailed);
      expect(state.isStreaming, isFalse);
      expect(state.isAutoRetryWaiting, isFalse);
    });

    test('terminal success save 失败：不假成功、不重试', () async {
      repository.gateSave(1);
      repository.gateSave(2); // terminal save
      fakeClient.enqueueChunks(['回复内容']);
      final sendFuture = sendMsg('hello');
      await repository.awaitReached(1);
      repository.releaseSave(1);
      await repository.awaitReached(2);
      repository.releaseSave(2, error: Exception('terminal 失败'));
      await sendFuture.timeout(defaultTimeout);

      final state = container.read(chatSessionsProvider);
      expect(state.generation?.phase, ChatGenerationPhase.persistenceFailed);
      expect(state.errorMessage, ChatErrorMessages.persistenceFailed);
      expect(fakeClient.requestHistory.length, 1); // 只一次请求，未重试
    });

    // ── 旧 run 迟到回调不写新 run state ───────────────────────────────────
    test('A stop 后迟到 chunk/error/done 不写 B state 或完成 B Future', () async {
      repository.gateSave(1);
      final controlledA = fakeClient.enqueueControlledStream();
      addTearDown(controlledA.close);
      final sendAFuture = sendMsg('AAA');
      await repository.awaitReached(1);
      repository.releaseSave(1);
      await controlledA.listened; // 等待 A 的 run 开始监听
      controlledA.add(const LlmTextDelta(contentDelta: 'A1'));
      await waitForProviderState(
        container: container,
        provider: chatSessionsProvider,
        matches: (s) => s.streamingReply?.content.contains('A1') ?? false,
        description: 'A 的 chunk 增量写入 streamingReply',
      );

      // A stop。
      await container.read(chatSessionsProvider.notifier).stopStreaming();
      await sendAFuture;

      // B 发送。
      final controlledB = fakeClient.enqueueControlledStream();
      addTearDown(controlledB.close);
      final sendBFuture = sendMsg('BBB');
      await controlledB.listened; // B 开始监听后 A 的迟到回调才可能干扰 B

      // A 的迟到回调：token 失效后必须被丢弃，不污染 B。
      controlledA.add(const LlmTextDelta(contentDelta: 'A-late'));
      controlledA.addError(StateError('A late error'));
      await controlledA.close();

      // B 正常完成。
      controlledB.add(const LlmTextDelta(contentDelta: 'B-reply'));
      await controlledB.close();
      await sendBFuture.timeout(defaultTimeout);

      final state = container.read(chatSessionsProvider);
      expect(
        state.activeConversation.messages.last.content,
        'B-reply',
      ); // 不含 A-late
      expect(state.generation?.phase, ChatGenerationPhase.succeeded);
    });

    // ── token 全程稳定，attempt 从 1 开始 ──────────────────────────────────
    test(
      'preparing/streaming/terminal snapshot 与 outcome identity 一致',
      () async {
        fakeClient.enqueueChunks(['回复']);
        int? preparingId;
        int? preparingAttempt;
        int? streamingId;
        final sub = container.listen<ChatSessionsState>(chatSessionsProvider, (
          previous,
          next,
        ) {
          final phase = next.generation?.phase;
          if (phase == ChatGenerationPhase.preparing && preparingId == null) {
            preparingId = next.generation?.generationId;
            preparingAttempt = next.generation?.attempt;
          } else if (phase == ChatGenerationPhase.streaming &&
              streamingId == null) {
            streamingId = next.generation?.generationId;
          }
        });
        addTearDown(sub.close);

        await sendMsg('hello');

        final state = container.read(chatSessionsProvider);
        expect(preparingId, isNonZero);
        expect(preparingAttempt, 1);
        expect(preparingId, streamingId); // preparing 与 streaming 同一 token
        expect(
          state.generation?.generationId,
          preparingId,
        ); // terminal 仍同一 token
        expect(state.generation?.outcome?.generationId, preparingId);
        expect(state.generation?.attempt, 1); // attempt 从 1 开始
        expect(state.generation?.outcome?.attempt, 1);
      },
    );
  });
}

final _testModel = LlmModelConfig(
  id: 'model-1',
  displayName: 'Test Model',
  apiUrl: 'https://api.example.com/v1/chat/completions',
  apiKey: 'sk-test',
  modelName: 'test-model',
  supportsReasoning: false,
);
