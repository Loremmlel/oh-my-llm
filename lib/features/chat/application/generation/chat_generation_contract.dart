import 'package:equatable/equatable.dart';
import 'package:oh_my_llm/core/llm/llm_reasoning_effort.dart';
import 'package:oh_my_llm/core/llm/llm_usage.dart';
import 'package:oh_my_llm/features/chat/application/generation/chat_generation_lifecycle.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_generation_client.dart';
import 'package:oh_my_llm/features/chat/application/requests/checkpoint_request_context.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_state.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_conversation.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_message.dart';
import 'package:oh_my_llm/features/settings/domain/models/preferences/trailing_directive_settings.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/preset_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/models/providers/llm_model_config.dart';
import 'package:oh_my_llm/features/settings/domain/models/worldbooks/world_book.dart';

/// 一次 generation 的发送命令（immutable）。
///
/// controller 在 [ChatSessionsController.sendMessage] / [editMessage] /
/// [retryLatestAssistant] 时构造，携带构建请求所需的全部上下文与重试策略
/// 快照（从 settings 一次性读取，等待窗口期内用户改动设置不影响当前 generation）。
/// [ChatGenerationRun] 据此驱动完整生命周期，不回读 Riverpod state。
class ChatGenerationCommand extends Equatable {
  const ChatGenerationCommand({
    required this.conversation,
    required this.modelConfig,
    required this.presetPrompt,
    required this.requestContext,
    required this.parentMessageId,
    required this.reasoningEnabled,
    required this.reasoningEffort,
    required this.retryPolicy,
    this.trailingDirective = const TrailingDirectiveSettings(),
    this.retryDelay,
    this.worldBooks = const [],
  });

  /// 发起 generation 时的活动会话快照（含已追加的用户/编辑消息）。
  final ChatConversation conversation;

  final LlmModelConfig modelConfig;
  final PresetPrompt? presetPrompt;
  final List<WorldBook> worldBooks;

  /// 检查点链与尾部消息共享同一次解析结果，标题由该上下文派生。
  final CheckpointRequestContext requestContext;

  /// assistant 占位的父消息 ID。
  final String? parentMessageId;

  final bool reasoningEnabled;
  final ReasoningEffort reasoningEffort;

  /// 从会话开关 + 全局设置一次性读取的重试策略快照。
  final ChatRetryPolicy retryPolicy;

  /// 从全局设置一次性读取的末尾指令配置快照。
  final TrailingDirectiveSettings trailingDirective;

  /// 测试注入的重试等待时长；null 表示按 [retryPolicy] 计算。
  final Duration? retryDelay;

  @override
  List<Object?> get props => [
    conversation,
    modelConfig,
    presetPrompt,
    worldBooks,
    requestContext,
    parentMessageId,
    reasoningEnabled,
    reasoningEffort,
    retryPolicy,
    trailingDirective,
    retryDelay,
  ];
}

/// generation 时序的唯一消费方。controller 实现此接口。
///
/// [prepare] / [completeAttempt] / [stop] 返回的 Future 由 [ChatGenerationRun]
/// await，terminal decision 与 persistence 不脱离 run 的串行控制流（不变量 3）。
/// [projectProgress] 为同步 UI 投影，每个协议 chunk 都会调用，不入串行 queue。
///
/// host 不持 phase / token / completion--那些由 run 单一拥有。host 方法每次 await
/// 前后由实现方自行验证未 dispose 且 run 仍为当前 run（不变量 9）。
abstract interface class ChatGenerationHost {
  /// 创建占位 assistant、追加到树、写 preparing state、durable pending checkpoint。
  ///
  /// 返回 durable 后的 request snapshot + run context；失败返回
  /// [ChatPrepareFailure]，run 据此进入 persistenceFailed 终态、不启动网络。
  Future<ChatPrepareResult> prepare(ChatGenerationCommand command);

  /// attempt 终态决策：复用 finishGenerationSuccess/Error + durable save。
  ///
  /// 返回 success / outputRuleFailed（已 durable）/ retry（intermediate 已
  /// durable）/ giveUp（retry 耗尽，已 durable）/ persistenceFailed。
  Future<ChatAttemptDecision> completeAttempt(ChatAttemptSnapshot attempt);

  /// 构造 stopped conversation + durable save，返回 cancelled / persistenceFailed。
  /// preparing / streaming / retryWaiting 三种 phase 统一经此落盘。
  Future<ChatStopDecision> stop(ChatPartialSnapshot partial);

  /// chunk 与 phase 变化的同步 UI 投影。run 把 [ChatGenerationSnapshot]
  /// 与 [ChatGenerationProgress.streamingReply] 交给 host 写入 state。
  void projectProgress(ChatGenerationProgress progress);
}

/// [host.prepare] 的返回。
sealed class ChatPrepareResult extends Equatable {
  const ChatPrepareResult();
}

/// prepare 成功：已 durable pending checkpoint，返回构建好的 request + run context。
class ChatPrepareSuccess extends ChatPrepareResult {
  const ChatPrepareSuccess({
    required this.request,
    required this.streamingConversation,
    required this.assistantMessage,
    required this.streamingReply,
  });

  /// pending 占位落盘后构建的唯一协议中立网络请求。
  final ChatGenerationRequest request;

  /// 含占位 assistant 的会话快照（isStreaming=true）。
  final ChatConversation streamingConversation;
  final ChatMessage assistantMessage;
  final ChatStreamingReply streamingReply;

  @override
  List<Object?> get props => [
    request,
    streamingConversation,
    assistantMessage,
    streamingReply,
  ];
}

/// prepare 失败：pending checkpoint durable save 失败。run 据此进入 persistenceFailed。
class ChatPrepareFailure extends ChatPrepareResult {
  const ChatPrepareFailure(this.error);

  final Object error;

  @override
  List<Object?> get props => [error];
}

/// 传给 [host.completeAttempt] 的 attempt 终态快照。
class ChatAttemptSnapshot extends Equatable {
  const ChatAttemptSnapshot({
    required this.generationId,
    required this.attempt,
    required this.attemptOutcome,
    required this.streamingConversation,
    required this.assistantMessage,
    required this.streamingReply,
    required this.usage,
    required this.retryPolicy,
  });

  final int generationId;
  final int attempt;

  /// 本次 attempt 的终态结果（[ChatGenerationSuccess] /
  /// [ChatGenerationEmptyReply] / [ChatGenerationFailure]）。
  final ChatGenerationOutcome attemptOutcome;

  final ChatConversation streamingConversation;
  final ChatMessage assistantMessage;
  final ChatStreamingReply streamingReply;
  final LlmUsage? usage;
  final ChatRetryPolicy retryPolicy;

  @override
  List<Object?> get props => [
    generationId,
    attempt,
    attemptOutcome,
    streamingConversation,
    assistantMessage,
    streamingReply,
    usage,
    retryPolicy,
  ];
}

/// [host.completeAttempt] 的返回决策。
sealed class ChatAttemptDecision extends Equatable {
  const ChatAttemptDecision();
}

/// 成功终态：已 durable，conversation 为最终会话。run 进 succeeded。
class ChatAttemptSucceed extends ChatAttemptDecision {
  const ChatAttemptSucceed(this.conversation);

  final ChatConversation conversation;

  @override
  List<Object?> get props => [conversation];
}

/// 输出规则清空正文：已 durable，终态 failed。outcome 为 Failure（outputRule）。
class ChatAttemptOutputRuleFailed extends ChatAttemptDecision {
  const ChatAttemptOutputRuleFailed(this.conversation, this.outcome);

  final ChatConversation conversation;
  final ChatGenerationFailure outcome;

  @override
  List<Object?> get props => [conversation, outcome];
}

/// 重试信号：intermediate 已 durable，等待下一 attempt。run 调度 retry timer。
class ChatAttemptRetry extends ChatAttemptDecision {
  const ChatAttemptRetry();

  @override
  List<Object?> get props => const [];
}

/// retry 耗尽：已 durable intermediate，终态为 [terminalOutcome]。
/// host 负责异常 finish（Success）-> Failure 的转换。
class ChatAttemptGiveUp extends ChatAttemptDecision {
  const ChatAttemptGiveUp(this.terminalOutcome);

  final ChatGenerationOutcome terminalOutcome;

  @override
  List<Object?> get props => [terminalOutcome];
}

/// attempt 关键 durable save 失败。run 进 persistenceFailed。
class ChatAttemptPersistenceFailed extends ChatAttemptDecision {
  const ChatAttemptPersistenceFailed(this.error);

  final Object error;

  @override
  List<Object?> get props => [error];
}

/// 传给 [host.stop] 的中断快照。
class ChatPartialSnapshot extends Equatable {
  const ChatPartialSnapshot({
    required this.generationId,
    required this.attempt,
    required this.content,
    required this.reasoning,
    required this.finishReason,
    required this.usage,
    required this.streamingConversation,
    required this.assistantMessage,
    required this.streamingReply,
    required this.phase,
  });

  final int generationId;
  final int attempt;
  final String content;
  final String reasoning;
  final String? finishReason;
  final LlmUsage? usage;
  final ChatConversation streamingConversation;
  final ChatMessage assistantMessage;
  final ChatStreamingReply? streamingReply;

  /// 发起 stop 时的 phase（preparing / streaming / retryWaiting）。
  final ChatGenerationPhase phase;

  @override
  List<Object?> get props => [
    generationId,
    attempt,
    content,
    reasoning,
    finishReason,
    usage,
    streamingConversation,
    assistantMessage,
    streamingReply,
    phase,
  ];
}

/// [host.stop] 的返回决策。
sealed class ChatStopDecision extends Equatable {
  const ChatStopDecision();
}

/// stop 成功：已 durable stopped conversation。run 进 cancelled。
class ChatStopCancelled extends ChatStopDecision {
  const ChatStopCancelled(this.conversation);

  final ChatConversation conversation;

  @override
  List<Object?> get props => [conversation];
}

/// stop 落盘失败。run 进 persistenceFailed。
class ChatStopPersistenceFailed extends ChatStopDecision {
  const ChatStopPersistenceFailed(this.error);

  final Object error;

  @override
  List<Object?> get props => [error];
}

/// run 投递给 host 的 UI 投影数据。
///
/// [snapshot] 为当前 generation 生命周期快照（phase / attempt / outcome），
/// [streamingReply] 为 null 时表示清空流式增量。host 据此写入 state.generation 与
/// streamingReply；presentation 所需布尔/计数由 [ChatSessionsState] 从 phase 单向
/// 派生，不再由 host 维护兼容字段。
class ChatGenerationProgress extends Equatable {
  const ChatGenerationProgress({required this.snapshot, this.streamingReply});

  final ChatGenerationSnapshot snapshot;
  final ChatStreamingReply? streamingReply;

  @override
  List<Object?> get props => [snapshot, streamingReply];
}
