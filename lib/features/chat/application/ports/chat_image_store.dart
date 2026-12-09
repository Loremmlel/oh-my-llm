import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/core/persistence/app_database_provider.dart';
import 'package:oh_my_llm/features/chat/data/images/file_chat_image_store.dart';
import 'package:oh_my_llm/features/chat/domain/models/chat_image_attachment.dart';

abstract interface class ChatImageStore {
  Future<ChatImageAttachment> importImage(
    Uint8List bytes, {
    required String name,
  });
  Future<Uint8List> read(String id);
}

final chatImageStoreProvider = Provider<ChatImageStore>((ref) {
  final db = ref.watch(appDatabaseProvider);
  if (db.isInMemory) return MemoryChatImageStore();
  return FileChatImageStore(
    Directory(
      '${File(db.path).parent.path}${Platform.pathSeparator}chat_images',
    ),
  );
});

final chatImageBytesProvider = FutureProvider.autoDispose
    .family<Uint8List, String>((ref, id) {
      return ref.watch(chatImageStoreProvider).read(id);
    });
