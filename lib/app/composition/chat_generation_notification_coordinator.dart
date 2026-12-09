import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/app/navigation/app_destination.dart';
import 'package:oh_my_llm/app/platform/chat_generation_terminal_notification.dart';
import 'package:oh_my_llm/app/router/app_router.dart';
import 'package:oh_my_llm/features/chat/application/generation/chat_generation_notification_coordinator.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_generation_foreground_service.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_controller.dart';

/// 应用根部的生成通知协调器 Provider。
///
/// 被 [OhMyLlmApp] eager watch：生命周期不依赖 ChatScreen 是否挂载。读取平台
/// 端口、启动 coordinator（同步订阅动作流后再取走冷启动待打开会话）、观察
/// generation 窄投影，并把 stop/open 动作接到既有业务路径；dispose 时释放。
final chatGenerationNotificationCoordinatorProvider =
    Provider<ChatGenerationNotificationCoordinator>((ref) {
      final sendTerminalNotification = ref.watch(
        chatGenerationTerminalNotificationSenderProvider,
      );
      final coordinator = ChatGenerationNotificationCoordinator(
        port: ref.watch(chatGenerationForegroundServiceProvider),
        sendTerminalNotification: (payload) async {
          // 投递时读取当前页面和焦点，避免生成期间切换会话后沿用旧状态。
          if (WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed &&
              ref
                      .read(appRouterProvider)
                      .routeInformationProvider
                      .value
                      .uri
                      .path ==
                  AppDestination.chat.path &&
              ref.read(activeConversationIdProvider) ==
                  payload.conversationId) {
            return;
          }
          await sendTerminalNotification(payload);
        },
        // 复用既有 durable stop：phase 停止性由 ChatSessionsController.stopStreaming
        // 强制，coordinator 与绑定均不重复检查阶段。
        stopGeneration: () async {
          await ref.read(chatSessionsProvider.notifier).stopStreaming();
        },
        openConversation: (conversationId) {
          ref
              .read(appRouterProvider)
              .goNamed(
                AppDestination.chat.name,
                queryParameters: {
                  AppRouteParameter.conversationId: conversationId,
                },
              );
        },
        logDiagnostic: (category) {
          debugPrint('[chat-generation-fgs] $category');
        },
      );
      unawaited(coordinator.start());
      ref.listen(
        chatSessionsProvider.select(
          (state) => (state.generation, state.streamingReply),
        ),
        (previous, next) => coordinator.onStateChanged(
          snapshot: next.$1,
          streamingReply: next.$2,
        ),
        fireImmediately: true,
      );
      ref.onDispose(coordinator.dispose);
      return coordinator;
    });
