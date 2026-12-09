import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/core/http/peer_http_client_provider.dart';
import 'package:oh_my_llm/features/sync/data/http/http_sync_client_transport.dart';
import 'package:oh_my_llm/features/sync/domain/models/discovery/discovered_server.dart';
import 'package:oh_my_llm/features/sync/domain/models/protocol/sync_protocol_message.dart';

/// Sync 客户端传输失败。
///
/// [userMessage] 已经过滤，可直接展示给用户；底层 HTTP、UDP 实现细节不应由
/// controller 重新解析。
final class SyncTransportException implements Exception {
  const SyncTransportException(this.userMessage, {this.cause});

  final String userMessage;
  final Object? cause;

  @override
  String toString() => userMessage;
}

/// 局域网 Sync 客户端的发现和请求传输边界。
abstract interface class SyncClientTransport {
  Stream<DiscoveredServer> discoverServers();

  Future<SyncProtocolMessage> send({
    required DiscoveredServer server,
    required SyncProtocolMessage request,
  });
}

final syncClientTransportProvider = Provider<SyncClientTransport>((ref) {
  return HttpSyncClientTransport(ref.watch(peerHttpClientProvider));
});
