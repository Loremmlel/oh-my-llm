import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/features/chat/application/workspace/chat_workspace_view_state.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/composer/chat_composer_card.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/messages/chat_messages_panel.dart';
import 'package:oh_my_llm/features/chat/presentation/widgets/workspace/chat_workspace_bindings.dart';

/// 聊天页主工作区，组合消息列表、锚点条和消息输入区。
class ChatWorkspace extends StatelessWidget {
  const ChatWorkspace({
    required this.composerState,
    required this.bindings,
    super.key,
  });

  final ChatWorkspaceComposerState composerState;
  final ChatWorkspaceBindings bindings;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _ChatWorkspaceMessages(bindings: bindings)),
          SizedBox(height: AppBreakpoints.isCompactShell(context) ? 8 : 12),
          // 图片与软键盘共同占用空间时，输入区自行滚动，仍给消息保留可见区域。
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: constraints.maxHeight * 0.75,
            ),
            child: SingleChildScrollView(
              child: ChatComposerCard(
                state: composerState,
                bindings: bindings.composer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 流式消息的独立重建边界；父级工作区和 composer 不监听消息正文。
class _ChatWorkspaceMessages extends ConsumerWidget {
  const _ChatWorkspaceMessages({required this.bindings});

  final ChatWorkspaceBindings bindings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(chatWorkspaceMessagesStateProvider);
    return ChatMessagesPanel(
      state: state,
      messageBindings: bindings.messages,
      scrollBindings: bindings.scroll,
    );
  }
}
