import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/features/chat/data/images/platform_chat_image_source.dart';

typedef SelectedChatImage = ({String name, Uint8List bytes});

abstract interface class ChatImageSource {
  Future<List<SelectedChatImage>> pickImages();
  Future<SelectedChatImage?> readClipboardImage();
}

final chatImageSourceProvider = Provider<ChatImageSource>((ref) {
  return PlatformChatImageSource();
});
