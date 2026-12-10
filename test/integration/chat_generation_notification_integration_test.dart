import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_llm/app/app.dart';
import 'package:oh_my_llm/app/platform/chat_generation_terminal_notification.dart';
import 'package:oh_my_llm/app/router/app_router.dart';
import 'package:oh_my_llm/core/llm/llm_event.dart';
import 'package:oh_my_llm/core/persistence/app_database.dart';
import 'package:oh_my_llm/features/chat/application/generation/chat_generation_lifecycle.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_conversation_repository.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_generation_client.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_generation_foreground_service.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_controller.dart';
import 'package:oh_my_llm/features/chat/domain/chat_error_messages.dart';
import 'package:oh_my_llm/features/chat/presentation/chat_screen.dart';
import 'package:oh_my_llm/features/media/presentation/pages/video_player_platform_bindings.dart';

import '../features/media/helpers/fake_video_player_platform_bindings.dart';
import '../helpers/async/async_test_signals.dart';
import '../helpers/chat/controllable_chat_conversation_repository.dart';
import '../helpers/chat/fake_chat_generation_client.dart';
import '../helpers/chat/fake_chat_generation_foreground_service.dart';
import '../helpers/integration_test_helpers.dart';
import '../helpers/test_harness.dart';

void main() {
  late FakeChatGenerationForegroundService port;
  late FakeChatGenerationClient client;
  late ControllableChatConversationRepository repository;
  late List<ChatGenerationForegroundPayload> notifications;

  Future<ProviderContainer> pumpRoot(WidgetTester tester) async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    port = FakeChatGenerationForegroundService();
    client = FakeChatGenerationClient();
    repository = ControllableChatConversationRepository(db);
    notifications = [];
    final router = createAppRouter(
      initialLocation: '/settings',
      videoPlayerBindingsFactory: () => MobileVideoPlayerBindings(
        systemUi: FakeMobileVideoSystemUiController(),
      ),
    );
    addTearDown(router.dispose);
    await pumpTestApp(
      tester,
      child: const OhMyLlmApp(),
      database: db,
      preferences: await createSeededPreferences(),
      extraOverrides: [
        appRouterProvider.overrideWithValue(router),
        chatConversationRepositoryProvider.overrideWithValue(repository),
        chatGenerationClientProvider.overrideWithValue(client.call),
        chatGenerationForegroundServiceProvider.overrideWith((ref) {
          ref.onDispose(port.dispose);
          return port;
        }),
        chatGenerationTerminalNotificationSenderProvider.overrideWithValue(
          (payload) async => notifications.add(payload),
        ),
      ],
    );
    return ProviderScope.containerOf(tester.element(find.byType(OhMyLlmApp)));
  }

  testWidgets('聊天页未挂载也启动通知，终态按投递时的会话可见性提醒', (tester) async {
    final container = await pumpRoot(tester);
    expect(find.byType(ChatScreen), findsNothing);
    final controlled = client.enqueueControlledStream();
    final sending = sendMsg(container, content: '前台提问');
    await controlled.listened;
    await tester.pump();
    expect(port.calls, contains('start'));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    container.read(appRouterProvider).go('/chat');
    await tester.pump();
    controlled.add(const LlmTextDelta(contentDelta: '前台回复'));
    await controlled.close();
    await sending;
    await tester.pump();
    expect(port.removals, hasLength(1));
    expect(notifications, isEmpty);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    try {
      port.queuedResults.add(
        Future.value(
          const ChatForegroundCommandResult.unavailable(
            ChatForegroundFailureCode.startNotAllowed,
          ),
        ),
      );
      client.enqueueChunks(['后台回复']);
      await sendMsg(container, content: '后台提问');
      await tester.pump();
    } finally {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    final state = container.read(chatSessionsProvider);
    expect(state.generation?.phase, ChatGenerationPhase.succeeded);
    expect(state.activeConversation.messages.last.content, '后台回复');
    expect(port.removals, hasLength(2));
    expect(
      notifications.single.conversationId,
      container.read(activeConversationIdProvider),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    expect(port.actionsController.isClosed, isTrue);
    expect(port.actionsController.hasListener, isFalse);
  });

  for (final fail in [false, true]) {
    testWidgets(fail ? '原生停止落盘失败只发送安全摘要' : '原生停止等待部分正文与推理落盘后再清理通知', (
      tester,
    ) async {
      final container = await pumpRoot(tester);
      final controlled = client.enqueueControlledStream();
      addTearDown(controlled.close);
      final sending = sendMsg(container, content: '新问题');
      await controlled.listened;
      controlled.add(
        const LlmTextDelta(contentDelta: '部分正文', reasoningDelta: '部分推理'),
      );
      final streaming = await waitForProviderState(
        container: container,
        provider: chatSessionsProvider,
        matches: (s) =>
            s.streamingReply?.content == '部分正文' &&
            s.streamingReply?.reasoningContent == '部分推理',
        description: '等待正文与推理增量进入流式状态',
      );
      final generation = streaming.generation!;
      final gate = repository.gateSave(repository.saveCallCount + 1);
      port.actionsController.add(
        ChatGenerationStopRequested(
          token: generation.generationId,
          conversationId: generation.conversationId,
        ),
      );
      await gate.reached.future;
      await tester.pump();
      expect(
        container.read(chatSessionsProvider).generation?.phase,
        ChatGenerationPhase.stopping,
      );
      expect(port.payloads.last.title, '正在停止');
      expect(port.removals, isEmpty);

      repository.releaseSave(
        gate.index,
        error: fail ? StateError('模拟 stop 落盘失败') : null,
      );
      await sending;
      await tester.pump();
      expect(port.removals, [
        (generation.generationId, generation.conversationId),
      ]);
      final state = container.read(chatSessionsProvider);
      if (fail) {
        expect(state.generation?.phase, ChatGenerationPhase.persistenceFailed);
        expect(
          state.generation?.outcome,
          isA<ChatGenerationPersistenceFailure>(),
        );
        expect(state.errorMessage, ChatErrorMessages.persistenceFailed);
        expect(notifications.single.title, '结果保存失败');
        expect(notifications.single.text, startsWith('回复结果未能保存，请打开应用查看 · 正文 '));
        expect(notifications.single.text, isNot(contains('模拟 stop 落盘失败')));
      } else {
        expect(state.generation?.phase, ChatGenerationPhase.cancelled);
        expect(state.generation?.cancelReason, ChatCancelReason.userStop);
        expect(state.generation?.outcome, isA<ChatGenerationCancelled>());
        expect(notifications, isEmpty);
        final saved = repository
            .loadConversation(generation.conversationId)!
            .messages
            .last;
        expect(saved.content, '部分正文');
        expect(saved.reasoningContent, '部分推理');
      }
    });
  }
}
