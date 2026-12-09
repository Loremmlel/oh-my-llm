import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:oh_my_llm/app/composition/agent_bindings.dart';
import 'package:oh_my_llm/app/composition/chat_generation_foreground_service_bindings.dart';
import 'package:oh_my_llm/app/composition/llm_bindings.dart';
import 'package:oh_my_llm/core/constants/app_layout_density.dart';
import 'package:oh_my_llm/core/http/http_route_handler.dart';
import 'package:oh_my_llm/core/http/peer_http_client_provider.dart';
import 'package:oh_my_llm/core/persistence/app_database_provider.dart';
import 'package:oh_my_llm/core/persistence/shared_preferences_provider.dart';
import 'package:oh_my_llm/features/chat/application/favorites/chat_favorites_facade.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_conversation_repository.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_generation_client.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_generation_foreground_service.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_image_source.dart';
import 'package:oh_my_llm/features/chat/application/ports/chat_image_store.dart';
import 'package:oh_my_llm/features/chat/application/ports/history_page_query.dart';
import 'package:oh_my_llm/features/chat/application/sessions/chat_sessions_controller.dart';
import 'package:oh_my_llm/features/chat/data/generation/chat_text_generation_adapter.dart';
import 'package:oh_my_llm/features/chat/data/images/file_chat_image_store.dart';
import 'package:oh_my_llm/features/chat/data/images/platform_chat_image_source.dart';
import 'package:oh_my_llm/features/chat/data/persistence/background_chat_repository.dart';
import 'package:oh_my_llm/features/chat/data/persistence/history_page_query_adapter.dart';
import 'package:oh_my_llm/features/chat/data/persistence/sqlite_chat_conversation_repository.dart';
import 'package:oh_my_llm/features/favorites/application/collections_controller.dart';
import 'package:oh_my_llm/features/favorites/application/favorite_source_conversation_command.dart';
import 'package:oh_my_llm/features/favorites/application/favorites_browse_preferences_controller.dart';
import 'package:oh_my_llm/features/favorites/application/favorites_controller.dart';
import 'package:oh_my_llm/features/favorites/application/ports/collections_repository.dart';
import 'package:oh_my_llm/features/favorites/application/ports/favorites_repository.dart';
import 'package:oh_my_llm/features/favorites/data/sqlite_collections_repository.dart';
import 'package:oh_my_llm/features/favorites/data/sqlite_favorites_repository.dart';
import 'package:oh_my_llm/features/favorites/domain/models/favorite.dart';
import 'package:oh_my_llm/features/media/application/media_grid_density_controller.dart';
import 'package:oh_my_llm/features/media/application/media_root_directory_controller.dart';
import 'package:oh_my_llm/features/media/application/ports/media_library_factory.dart';
import 'package:oh_my_llm/features/media/data/http/media_http_handler.dart';
import 'package:oh_my_llm/features/media/data/http/media_image_http_handler.dart';
import 'package:oh_my_llm/features/media/data/http/media_recursive_videos_handler.dart';
import 'package:oh_my_llm/features/media/data/http/media_thumbnail_http_handler.dart';
import 'package:oh_my_llm/features/media/data/http/media_video_http_handler.dart';
import 'package:oh_my_llm/features/media/data/libraries/default_media_library_factory.dart';
import 'package:oh_my_llm/features/media/data/scanning/media_directory_scanner.dart';
import 'package:oh_my_llm/features/media/data/scanning/media_thumbnail_cache.dart';
import 'package:oh_my_llm/features/media/data/scanning/media_thumbnail_generator.dart';
import 'package:oh_my_llm/features/settings/application/ports/preset_import_source.dart';
import 'package:oh_my_llm/features/settings/application/transfer/settings_sync_facade.dart';
import 'package:oh_my_llm/features/settings/application/transfer/settings_transfer_coordinator_provider.dart';
import 'package:oh_my_llm/features/settings/application/worldbooks/world_books_controller.dart';
import 'package:oh_my_llm/features/settings/data/prompts/file_preset_import_source.dart';
import 'package:oh_my_llm/features/settings/data/worldbooks/sqlite_world_book_repository.dart';
import 'package:oh_my_llm/features/sync/application/ports/settings_sync_facade.dart';
import 'package:oh_my_llm/features/sync/application/ports/sync_client_transport.dart';
import 'package:oh_my_llm/features/sync/application/ports/sync_clock.dart';
import 'package:oh_my_llm/features/sync/application/ports/sync_crypto.dart';
import 'package:oh_my_llm/features/sync/application/ports/sync_media_route_factory.dart';
import 'package:oh_my_llm/features/sync/application/ports/sync_pairing_repository.dart';
import 'package:oh_my_llm/features/sync/application/ports/sync_server_transport.dart';
import 'package:oh_my_llm/features/sync/data/http/http_sync_client_transport.dart';
import 'package:oh_my_llm/features/sync/data/http/http_udp_sync_server_transport.dart';
import 'package:oh_my_llm/features/sync/data/security/cryptography_sync_crypto.dart';
import 'package:oh_my_llm/features/sync/data/security/secure_sync_pairing_repository.dart';

/// 组合跨 feature 的 concrete implementation。
///
/// 此处是 Sync transport、Settings snapshot 及媒体服务路由唯一的生产绑定点；
/// 外层可在该列表之后覆盖其余 port 以注入测试 fake；chat 两 port
/// （[chatGenerationClientProvider] / [chatConversationRepositoryProvider]）
/// 已被本函数绑定，需先以对应 bind 开关排除生产绑定后再覆盖。
///
/// [bindChatGenerationClient] / [bindChatConversationRepository]：测试 harness
/// 需要以 fake 覆盖对应 port 时传 false——Riverpod 不允许同一容器内重复
/// override 同一 provider，生产绑定与测试 fake 必须由调用方二选一。
List<Override> appCompositionOverrides({
  bool useInMemorySyncSecureStore = false,
  bool bindChatGenerationClient = true,
  bool bindChatImages = true,
  bool bindChatConversationRepository = true,
  bool bindHistoryPageQuery = true,
  bool bindMediaLibraryFactory = true,
  bool bindChatGenerationForegroundService = true,
  bool bindFavoritesRepositories = true,
  TargetPlatform? hostPlatform,
}) {
  // bootstrap 把既有 effectivePlatform 显式传入；测试 harness 固定传
  // TargetPlatform.windows，宿主 CI 绝不打开真实 Android MethodChannel。
  final effectivePlatform = hostPlatform ?? defaultTargetPlatform;
  return [
    worldBookRepositoryProvider.overrideWithValue(worldBookRepository),
    if (bindChatImages) ...[
      chatImageStoreProvider.overrideWith((ref) {
        final database = ref.watch(appDatabaseProvider);
        if (database.isInMemory) throw StateError('内存数据库的图片存储必须由测试显式注入');
        return FileChatImageStore(
          Directory(
            '${File(database.path).parent.path}${Platform.pathSeparator}chat_images',
          ),
        );
      }),
      chatImageSourceProvider.overrideWith((ref) => PlatformChatImageSource()),
    ],
    ...createAgentBindings(),
    presetImportSourceProvider.overrideWith((ref) => pickPresetImportFile),
    syncClientTransportProvider.overrideWith(
      (ref) => HttpSyncClientTransport(ref.watch(peerHttpClientProvider)),
    ),
    syncServerTransportProvider.overrideWith(
      (ref) => HttpUdpSyncServerTransport(),
    ),
    syncClockProvider.overrideWith((ref) => const SystemSyncClock()),
    syncCryptoProvider.overrideWith((ref) => CryptographySyncCrypto()),
    syncPairingRepositoryProvider.overrideWith(
      (ref) => SecureSyncPairingRepository(
        preferences: ref.watch(sharedPreferencesProvider),
        secureStore: useInMemorySyncSecureStore
            ? InMemorySyncSecureStore()
            : const FlutterSyncSecureStore(),
      ),
    ),
    settingsSyncFacadeProvider.overrideWith(
      (ref) => RiverpodSettingsSyncFacade(
        coordinator: ref.read(settingsTransferCoordinatorProvider),
      ),
    ),
    syncMediaRouteFactoryProvider.overrideWith(
      (ref) => _CompositionSyncMediaRouteFactory(ref),
    ),
    chatFavoritesFacadeProvider.overrideWith((ref) {
      // watch revision：任何成功 mutation 使本 provider 重建，
      // 从而让消费方重新执行定向查询；不加载全量收藏 catalog。
      ref.watch(favoritesLibraryProvider);
      return _CompositionChatFavoritesFacade(ref);
    }),
    favoriteSourceConversationCommandProvider.overrideWith(
      (ref) => _CompositionFavoriteSourceConversationCommand(ref),
    ),
    if (bindChatGenerationClient)
      // Chat generation：生产环境绑定按请求协议路由的唯一客户端；
      // 三个协议客户端共享同一个流式传输（HTTP 客户端 / 日志 / 自定义 header）。
      chatGenerationClientProvider.overrideWith(
        (ref) => ChatTextGenerationAdapter(
          ref.watch(llmClientProvider),
          imageStore: ref.watch(appDatabaseProvider).isInMemory
              ? null
              : ref.watch(chatImageStoreProvider),
        ),
      ),
    if (bindChatConversationRepository)
      // Chat conversation：SQLite inner + 后台 Isolate 写入代理，
      // 与迁移前的 data-owned factory 保持相同装配语义。
      chatConversationRepositoryProvider.overrideWith((ref) {
        final database = ref.watch(appDatabaseProvider);
        return BackgroundChatConversationRepository(
          SqliteChatConversationRepository(database),
          database.path,
        );
      }),
    if (bindHistoryPageQuery)
      // History page query：文件库走独立 read worker isolate（查询移出
      // UI isolate），内存库复用同一连接；测试以 controllable fake 覆盖时
      // 由开关排除本绑定。
      historyPageQueryProvider.overrideWith((ref) {
        final adapter = SqliteHistoryPageQueryAdapter(
          ref.watch(appDatabaseProvider),
        );
        ref.onDispose(() => unawaited(adapter.dispose()));
        return adapter;
      }),
    if (bindChatGenerationForegroundService)
      // 生成前台服务端口：Android 绑 MethodChannel adapter，其余平台绑 no-op；
      // 端口 dispose 随 provider 生命周期释放，测试注入 fake 时以开关排除本绑定。
      chatGenerationForegroundServiceProvider.overrideWith((ref) {
        final port = createChatGenerationForegroundService(
          platform: effectivePlatform,
        );
        ref.onDispose(port.dispose);
        return port;
      }),
    if (bindMediaLibraryFactory)
      // Media library：生产绑定默认工厂，peer HTTP 客户端走专用 provider，
      // 不继承 API key/自定义 Header；测试需要注入 fake 时由该开关排除本绑定。
      mediaLibraryFactoryProvider.overrideWith(
        (ref) => DefaultMediaLibraryFactory(
          peerHttpClient: ref.watch(peerHttpClientProvider),
        ),
      ),
    // 媒体网格密度是设备本地偏好：Windows 桌面默认紧凑，其余平台默认标准。
    mediaGridDensityDefaultProvider.overrideWithValue(
      defaultTargetPlatform == TargetPlatform.windows
          ? AppLayoutDensity.compact
          : AppLayoutDensity.standard,
    ),
    // 收藏仓库：测试需要以故障注入装饰器覆盖时由开关排除生产绑定。
    if (bindFavoritesRepositories) ...[
      favoritesRepositoryProvider.overrideWith(
        (ref) => SqliteFavoritesRepository(ref.watch(appDatabaseProvider)),
      ),
      collectionsRepositoryProvider.overrideWith(
        (ref) => SqliteCollectionsRepository(ref.watch(appDatabaseProvider)),
      ),
    ],
  ];
}

final class _CompositionChatFavoritesFacade implements ChatFavoritesFacade {
  const _CompositionChatFavoritesFacade(this._ref);

  final Ref _ref;

  @override
  int get revision => _ref.read(favoritesLibraryProvider);

  @override
  Set<String> favoritedAssistantContentsFor(Set<String> assistantContents) {
    // 仅查询已收藏正文集合：单次 IN 查询即可完成，不触发 N+1 全表反查与收藏夹订阅。
    return _ref
        .read(favoritesRepositoryProvider)
        .loadFavoritedAssistantContents(assistantContents);
  }

  @override
  ChatFavoritesSnapshot snapshotFor(Set<String> assistantContents) {
    // 定向查询：只解析当前会话消息命中的收藏，不加载全量 catalog。
    final favoritesRepository = _ref.read(favoritesRepositoryProvider);
    final targetContents = assistantContents.length <= 1
        ? assistantContents
        : favoritesRepository.loadFavoritedAssistantContents(assistantContents);
    final entries = <ChatFavoriteEntry>[];
    for (final content in targetContents) {
      final favorite = favoritesRepository.findByAssistantContent(content);
      if (favorite != null) {
        entries.add(
          ChatFavoriteEntry(id: favorite.id, draft: _draftOf(favorite)),
        );
      }
    }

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

final class _CompositionFavoriteSourceConversationCommand
    implements FavoriteSourceConversationCommand {
  const _CompositionFavoriteSourceConversationCommand(this._ref);

  final Ref _ref;

  @override
  void selectSourceConversation({
    required String conversationId,
    String? assistantMessageId,
  }) {
    _ref
        .read(chatSessionsProvider.notifier)
        .selectConversationAndNavigateToMessage(
          conversationId,
          messageId: assistantMessageId,
        );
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
