import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:oh_my_llm/core/constants/app_layout_density.dart';
import 'package:oh_my_llm/core/http/http_route_handler.dart';
import 'package:oh_my_llm/features/chat/application/favorites/chat_favorites_facade.dart';
import 'package:oh_my_llm/features/favorites/application/collections_controller.dart';
import 'package:oh_my_llm/features/favorites/application/favorites_browse_preferences_controller.dart';
import 'package:oh_my_llm/features/favorites/application/favorites_controller.dart';
import 'package:oh_my_llm/features/favorites/domain/models/favorite.dart';
import 'package:oh_my_llm/features/media/application/media_grid_density_controller.dart';
import 'package:oh_my_llm/features/media/application/media_root_directory_controller.dart';
import 'package:oh_my_llm/features/media/data/http/media_http_handler.dart';
import 'package:oh_my_llm/features/media/data/http/media_image_http_handler.dart';
import 'package:oh_my_llm/features/media/data/http/media_recursive_videos_handler.dart';
import 'package:oh_my_llm/features/media/data/http/media_thumbnail_http_handler.dart';
import 'package:oh_my_llm/features/media/data/http/media_video_http_handler.dart';
import 'package:oh_my_llm/features/media/data/scanning/media_directory_scanner.dart';
import 'package:oh_my_llm/features/media/data/scanning/media_thumbnail_cache.dart';
import 'package:oh_my_llm/features/media/data/scanning/media_thumbnail_generator.dart';
import 'package:oh_my_llm/features/sync/application/ports/sync_media_route_factory.dart';

/// 仅组合跨功能依赖与宿主默认偏好。
List<Override> appCompositionOverrides({TargetPlatform? hostPlatform}) {
  final effectivePlatform = hostPlatform ?? defaultTargetPlatform;
  return [
    syncMediaRouteFactoryProvider.overrideWith(
      (ref) => _CompositionSyncMediaRouteFactory(ref),
    ),
    chatFavoritesFacadeProvider.overrideWith((ref) {
      ref.watch(favoritesLibraryProvider);
      return _CompositionChatFavoritesFacade(ref);
    }),
    mediaGridDensityDefaultProvider.overrideWithValue(
      effectivePlatform == TargetPlatform.windows
          ? AppLayoutDensity.compact
          : AppLayoutDensity.standard,
    ),
  ];
}

final class _CompositionChatFavoritesFacade implements ChatFavoritesFacade {
  const _CompositionChatFavoritesFacade(this._ref);

  final Ref _ref;

  @override
  int get revision => _ref.read(favoritesLibraryProvider);

  @override
  Set<String> favoritedAssistantContentsFor(Set<String> assistantContents) {
    return _ref
        .read(favoritesLibraryProvider.notifier)
        .loadFavoritedAssistantContents(assistantContents);
  }

  @override
  ChatFavoritesSnapshot snapshotFor(Set<String> assistantContents) {
    final favorites = _ref
        .read(favoritesLibraryProvider.notifier)
        .favoritesForContents(assistantContents);
    final entries = [
      for (final favorite in favorites)
        ChatFavoriteEntry(id: favorite.id, draft: _draftOf(favorite)),
    ];
    return ChatFavoritesSnapshot(
      entries: entries,
      collections: [
        for (final collection in _ref.read(collectionsProvider))
          ChatFavoriteCollectionOption(
            id: collection.id,
            name: collection.name,
            isSystem: collection.isSystem,
          ),
      ],
      defaultCollectionId: _ref.read(favoritesLastCollectionProvider),
    );
  }

  ChatFavoriteDraft _draftOf(Favorite favorite) {
    return ChatFavoriteDraft(
      userMessageContent: favorite.userMessageContent,
      assistantContent: favorite.assistantContent,
      assistantReasoningContent: favorite.assistantReasoningContent,
      assistantModelDisplayName: favorite.assistantModelDisplayName,
      collectionId: favorite.collectionId,
      sourceAssistantMessageId: favorite.sourceAssistantMessageId,
      sourceConversationId: favorite.sourceConversationId,
      sourceConversationTitle: favorite.sourceConversationTitle,
    );
  }

  @override
  void add(ChatFavoriteDraft draft) {
    _ref
        .read(favoritesLibraryProvider.notifier)
        .add(
          userMessageContent: draft.userMessageContent,
          assistantContent: draft.assistantContent,
          assistantReasoningContent: draft.assistantReasoningContent,
          assistantModelDisplayName: draft.assistantModelDisplayName,
          collectionId: draft.collectionId,
          sourceAssistantMessageId: draft.sourceAssistantMessageId,
          sourceConversationId: draft.sourceConversationId,
          sourceConversationTitle: draft.sourceConversationTitle,
        );
  }

  @override
  String createCollection(String name) {
    return _ref.read(favoritesLibraryProvider.notifier).createCollection(name);
  }

  @override
  void remove(String favoriteId) {
    _ref.read(favoritesLibraryProvider.notifier).remove(favoriteId);
  }
}

final class _CompositionSyncMediaRouteFactory implements SyncMediaRouteFactory {
  const _CompositionSyncMediaRouteFactory(this._ref);

  final Ref _ref;

  @override
  Future<List<HttpRouteHandler>> createRoutes() async {
    if (!Platform.isWindows) return const [];
    final rootDirectory = _ref.read(mediaRootDirectoryProvider);
    if (rootDirectory == null || rootDirectory.isEmpty) return const [];

    final scanner = MediaDirectoryScanner(rootDirectory);
    final cache = await MediaThumbnailCache.defaultLocation();
    return [
      MediaHttpHandler(scanner: scanner),
      MediaImageHttpHandler(scanner: scanner),
      MediaVideoHttpHandler(scanner: scanner),
      MediaRecursiveVideosHandler(scanner: scanner),
      MediaThumbnailHttpHandler(
        scanner: scanner,
        generator: MediaThumbnailGenerator(scanner: scanner),
        cache: cache,
      ),
    ];
  }
}
