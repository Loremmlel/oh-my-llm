import 'dart:async';
import 'dart:collection';

import 'package:oh_my_llm/features/chat/application/ports/chat_generation_foreground_service.dart';

/// 确定性端口 fake：命令调用同步记录到 [calls]，结果按 [queuedResults] 顺序返回，
/// 队列为空时默认 accepted。
final class FakeChatGenerationForegroundService
    implements ChatGenerationForegroundServicePort {
  final actionsController =
      StreamController<ChatGenerationForegroundAction>.broadcast();
  final calls = <String>[];
  final payloads = <ChatGenerationForegroundPayload>[];
  final removals = <(int, String)>[];
  final queuedResults = Queue<Future<ChatForegroundCommandResult>>();

  /// 待打开的冷启动会话 ID；[takePendingOpenConversation] 返回它。
  String? pendingOpenConversationId;

  /// 非 null 时阻塞 [takePendingOpenConversation]，用于验证订阅先于第一个 await。
  Completer<void>? takePendingGate;

  @override
  Stream<ChatGenerationForegroundAction> get actions =>
      actionsController.stream;

  Future<ChatForegroundCommandResult> _record(
    String name,
    ChatGenerationForegroundPayload? payload,
  ) {
    calls.add(name);
    if (payload != null) payloads.add(payload);
    return queuedResults.isEmpty
        ? Future.value(const ChatForegroundCommandResult.accepted())
        : queuedResults.removeFirst();
  }

  @override
  Future<ChatNotificationPermissionStatus> ensureNotificationPermission() {
    calls.add('ensureNotificationPermission');
    return Future.value(ChatNotificationPermissionStatus.granted);
  }

  @override
  Future<ChatForegroundCommandResult> start(
    ChatGenerationForegroundPayload payload,
  ) => _record('start', payload);

  @override
  Future<ChatForegroundCommandResult> update(
    ChatGenerationForegroundPayload payload,
  ) => _record('update', payload);

  @override
  Future<ChatForegroundCommandResult> remove({
    required int token,
    required String conversationId,
  }) {
    removals.add((token, conversationId));
    return _record('remove', null);
  }

  @override
  Future<ChatForegroundCommandResult> fail(
    ChatGenerationForegroundPayload payload,
  ) => _record('fail', payload);

  @override
  Future<String?> takePendingOpenConversation() async {
    calls.add('takePendingOpenConversation');
    final gate = takePendingGate;
    if (gate != null) await gate.future;
    return pendingOpenConversationId;
  }

  @override
  void dispose() {
    // 动作流仅在测试 teardown 关闭，避免与协调器订阅取消的先后顺序耦合。
    if (!actionsController.isClosed) unawaited(actionsController.close());
  }
}
