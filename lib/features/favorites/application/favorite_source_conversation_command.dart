import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_controller.dart';

typedef FavoriteSourceConversationCommand = void Function({
  required String conversationId,
  String? assistantMessageId,
});

final favoriteSourceConversationCommandProvider =
    Provider<FavoriteSourceConversationCommand>(
      (ref) =>
          ({required conversationId, assistantMessageId}) => ref
              .read(chatSessionsProvider.notifier)
              .selectConversationAndNavigateToMessage(
                conversationId,
                messageId: assistantMessageId,
              ),
    );
