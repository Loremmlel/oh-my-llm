import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/features/chat/application/composer/composer_draft_controller.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_image_source.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_image_store.dart';
import 'package:oh_my_llm/features/chat/application/requests/chat_image_input_policy.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_controller.dart';
import 'package:oh_my_llm/features/chat/application/workspace/chat_workspace_view_state.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_image_attachment.dart';

class ChatImageImportController {
  ChatImageImportController(
    this.ref, {
    required this.currentDraft,
    required this.setImages,
    required this.refresh,
    required this.focusAfterImport,
  });
  final WidgetRef ref;
  final ComposerDraft Function() currentDraft;
  final ValueChanged<List<ChatImageAttachment>> setImages;
  final VoidCallback refresh;
  final ValueChanged<bool> focusAfterImport;
  int generation = 0;
  bool busy = false;
  String? errorMessage;

  void invalidate() {
    generation++;
    busy = false;
    errorMessage = null;
  }

  Future<bool> importImages({bool clipboard = false}) async {
    if (busy) return true;
    bool supportsImages() =>
        ref
            .read(chatWorkspaceComposerReadModelProvider)
            .selectedModel
            ?.supportsImageInput ??
        false;
    if (!clipboard && !supportsImages()) {
      errorMessage = unsupportedChatImageInputMessage;
      refresh();
      return true;
    }
    final operation = ++generation;
    final conversationId = ref.read(activeConversationIdProvider);

    bool current() =>
        ref.context.mounted &&
        operation == generation &&
        conversationId == ref.read(activeConversationIdProvider);
    busy = true;
    errorMessage = null;
    refresh();
    try {
      final source = ref.read(chatImageSourceProvider);
      final List<SelectedChatImage> selected;
      if (clipboard) {
        final image = await source.readClipboardImage();
        if (image == null) return false;
        selected = [image];
      } else {
        selected = await source.pickImages();
      }
      if (!current() || selected.isEmpty) return true;
      if (!supportsImages()) {
        throw const FormatException(unsupportedChatImageInputMessage);
      }
      if (selected.length + currentDraft().images.length >
          ChatImageAttachment.maxPerMessage) {
        throw const FormatException('每条消息最多添加 8 张图片，请先移除部分图片');
      }
      final store = ref.read(chatImageStoreProvider);
      final imported = <ChatImageAttachment>[];
      for (final image in selected) {
        imported.add(await store.importImage(image.bytes, name: image.name));
        if (!current()) return true;
      }
      if (!supportsImages()) {
        throw const FormatException(unsupportedChatImageInputMessage);
      }
      // 重新添加同一图片可能修复缺失文件，让已显示的错误缩略图也重新读取。
      for (final image in imported) {
        ref.invalidate(chatImageBytesProvider(image.id));
      }
      final merged = {
        for (final image in [...currentDraft().images, ...imported])
          image.id: image,
      };
      setImages(merged.values.toList());
      // 移动端从相册选图后不主动拉起软键盘，避免遮挡刚添加的图片预览条。
      focusAfterImport(clipboard);
      return true;
    } catch (error) {
      if (current()) {
        errorMessage = error is FormatException
            ? error.message
            : '无法添加图片，请重新选择或粘贴。';
        refresh();
      }
      return true;
    } finally {
      if (current()) {
        busy = false;
        refresh();
      }
    }
  }
}
