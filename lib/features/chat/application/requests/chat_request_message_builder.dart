import 'dart:math';

import 'package:oh_my_llm/features/chat/application/ports/chat_generation_client.dart';
import 'package:oh_my_llm/features/chat/application/requests/request_message_filter.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_checkpoint.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_message.dart';
import 'package:oh_my_llm/features/settings/domain/models/preferences/trailing_directive_settings.dart';
import 'package:oh_my_llm/features/settings/domain/models/prompts/preset_prompt.dart';
import 'package:oh_my_llm/features/settings/domain/models/worldbooks/world_book.dart';
import 'package:oh_my_llm/features/settings/domain/preset_macros/preset_macro_renderer.dart';

export 'package:oh_my_llm/features/chat/application/requests/request_message_filter.dart';

const trailingDirectiveAlternatingPrompt = '请输出"明白"，具体指令我接下来会给你。';
const trailingDirectiveAlternatingAck = '明白';

final _randomHeaderGenerator = Random.secure();

class ChatPreparedContext {
  ChatPreparedContext(Iterable<ChatRequestMessage> messages, this.preset)
    : messages = List.unmodifiable(messages);

  final List<ChatRequestMessage> messages;
  final PresetRenderResult preset;
  bool get hasErrors => preset.hasErrors;
  String get errorText {
    if (!hasErrors) return '';
    final details = preset.diagnostics
        .where((item) => item.isError)
        .map(
          (item) =>
              '${item.title.isEmpty ? '无标题条目' : item.title}：${item.message}',
        )
        .join('\n');
    return '预设解析失败，未发送消息。请在设置中修正以下条目，或切换预设后重试。\n$details';
  }

  List<ChatRequestMessage> requireMessages() {
    if (hasErrors) throw ChatGenerationException(errorText);
    return messages;
  }
}

List<ChatRequestMessage> buildRequestMessages({
  List<WorldBook> worldBooks = const [],
  required PresetPrompt? presetPrompt,
  required List<ChatMessage> conversationMessages,
  String? latestInputMessageId,
  List<ChatCheckpoint> checkpointChain = const [],
  RequestMessageFilter filter = RequestMessageFilter.passthrough,
  TrailingDirectiveSettings trailingDirective =
      const TrailingDirectiveSettings(),
  bool trailingDirectiveEnabled = false,
}) => prepareChatContext(
  worldBooks: worldBooks,
  presetPrompt: presetPrompt,
  conversationMessages: conversationMessages,
  latestInputMessageId: latestInputMessageId,
  checkpointChain: checkpointChain,
  filter: filter,
  trailingDirective: trailingDirective,
  trailingDirectiveEnabled: trailingDirectiveEnabled,
).requireMessages();

/// 发送与预览共享同一求值边界；只有真实会话消息可以提供 lastUserMessage。
ChatPreparedContext prepareChatContext({
  List<WorldBook> worldBooks = const [],
  required PresetPrompt? presetPrompt,
  required List<ChatMessage> conversationMessages,
  String? latestInputMessageId,
  List<ChatCheckpoint> checkpointChain = const [],
  RequestMessageFilter filter = RequestMessageFilter.passthrough,
  List<ChatRequestMessage> prefixMessages = const [],
  TrailingDirectiveSettings trailingDirective =
      const TrailingDirectiveSettings(),
  bool trailingDirectiveEnabled = false,
}) {
  final filtered = filter.apply(conversationMessages);
  final latestIndex = filtered.indexWhere(
    (message) =>
        message.id == latestInputMessageId &&
        message.role == ChatMessageRole.user,
  );
  final latestUser = latestInputMessageId == null
      ? filtered.where((m) => m.role == ChatMessageRole.user).lastOrNull
      : latestIndex < 0
      ? null
      : filtered[latestIndex];
  final rendered = renderPresetPrompt(
    presetPrompt,
    lastUserMessage: latestUser?.content ?? '',
  );
  if (rendered.hasErrors) return ChatPreparedContext(const [], rendered);
  final messages = <ChatRequestMessage>[
    ...prefixMessages,
    ...buildCheckpointMemoryMessages(checkpointChain),
  ];
  void appendPreset(PromptMessagePlacement placement) {
    final entries = rendered.messages
        .where((m) => m.placement == placement)
        .toList();
    final indices = {for (var i = 0; i < entries.length; i++) entries[i].id: i};
    entries.sort((a, b) {
      final order = (a.importInsertionOrder ?? indices[a.id]!).compareTo(
        b.importInsertionOrder ?? indices[b.id]!,
      );
      return order == 0 ? indices[a.id]!.compareTo(indices[b.id]!) : order;
    });
    if (placement == PromptMessagePlacement.before &&
        presetPrompt?.randomHeader == true) {
      // 第 0 条在导入顺序排序后插入；随机正文不经过宏展开，保留字面字符。
      entries.insert(
        0,
        PromptMessage(
          id: '__preset_random_header__',
          title: '头部随机字符',
          role: PromptMessageRole.system,
          content: String.fromCharCodes(
            List.generate(
              10 + _randomHeaderGenerator.nextInt(41),
              (_) => 33 + _randomHeaderGenerator.nextInt(94),
            ),
          ),
        ),
      );
    }
    for (final entry in entries.where((m) => m.content.trim().isNotEmpty)) {
      messages.add(
        ChatRequestMessage(
          role: switch (entry.role) {
            PromptMessageRole.system => ChatMessageRole.system,
            PromptMessageRole.user => ChatMessageRole.user,
            PromptMessageRole.assistant => ChatMessageRole.assistant,
          },
          content: entry.content,
          sourceLabel:
              '预设 · ${entry.title.isEmpty ? '无标题条目' : entry.title} · ${placement.label}',
          sourceId: entry.id,
        ),
      );
    }
  }

  final directive = trailingDirectiveEnabled
      ? trailingDirective.content.trim()
      : '';

  void appendHistory(Iterable<ChatMessage> history) {
    for (final message in history) {
      final isTrailingTarget =
          directive.isNotEmpty &&
          latestInputMessageId != null &&
          message.id == latestInputMessageId;
      if (isTrailingTarget && trailingDirective.alternatingMode) {
        final mergedContent = message.content.trim().isEmpty
            ? trailingDirectiveAlternatingPrompt
            : '${message.content}\n\n$trailingDirectiveAlternatingPrompt';
        messages
          ..add(
            ChatRequestMessage(
              role: message.role,
              content: mergedContent,
              images: message.images,
              sourceId: message.id,
              sourceLabel: '当前输入',
            ),
          )
          ..add(
            const ChatRequestMessage(
              role: ChatMessageRole.assistant,
              content: trailingDirectiveAlternatingAck,
              sourceLabel: '轮替过渡',
            ),
          )
          ..add(
            ChatRequestMessage(
              role: ChatMessageRole.user,
              content: directive,
              sourceLabel: '末尾指令',
            ),
          );
        continue;
      }
      messages.add(
        ChatRequestMessage(
          role: message.role,
          content: message.content,
          images: message.images,
          sourceId: message.id,
          sourceLabel: message.id == latestInputMessageId ? '当前输入' : '历史消息',
        ),
      );
      if (isTrailingTarget) {
        messages.add(
          ChatRequestMessage(
            role: ChatMessageRole.user,
            content: directive,
            sourceLabel: '末尾指令',
          ),
        );
      }
    }
  }

  final historyEnd = latestIndex < 0 ? filtered.length : latestIndex;
  appendPreset(PromptMessagePlacement.before);
  for (final worldBook in worldBooks) {
    final worldContent = worldBook.promptContent;
    if (worldContent.isEmpty) continue;
    messages.add(
      ChatRequestMessage(
        role: ChatMessageRole.system,
        content: worldContent,
        sourceLabel: '世界书 · ${worldBook.name}',
        sourceId: worldBook.id,
      ),
    );
  }
  appendHistory(filtered.take(historyEnd));
  appendPreset(PromptMessagePlacement.beforeLatestInput);
  appendHistory(filtered.skip(historyEnd));
  appendPreset(PromptMessagePlacement.after);
  return ChatPreparedContext(
    presetPrompt?.singleSystemPrompt == true
        ? ChatRequestMessage.singleSystemPrompt(messages)
        : messages,
    rendered,
  );
}

List<ChatRequestMessage> buildCheckpointMemoryMessages(
  List<ChatCheckpoint> checkpointChain,
) {
  if (checkpointChain.isEmpty) return const [];
  final buffer = StringBuffer(
    '当前对话已启用记忆检查点。以下内容按时间顺序提供，后面的检查点依赖前面的祖先检查点。'
    '请将它们视为用户已确认的重要长期记忆；若与后续原始消息冲突，以后续原始消息为准。',
  );
  for (final checkpoint in checkpointChain) {
    buffer
      ..write('\n\n【${checkpoint.title}】\n')
      ..write(checkpoint.content.trim());
  }
  return [
    ChatRequestMessage(
      role: ChatMessageRole.system,
      content: buffer.toString().trim(),
      sourceLabel: '检查点记忆',
    ),
  ];
}
