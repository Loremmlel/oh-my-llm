import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_llm/features/sync/application/sync_session_registry.dart';
import 'package:oh_my_llm/features/sync/domain/models/session/sync_session.dart';

void main() {
  test('nonce 仅可消费一次，session idle 过期后失效', () {
    var now = DateTime(2026);
    final registry = SyncSessionRegistry(() => now);
    registry.open(
      SyncSession(
        id: 'session',
        peerId: 'peer',
        token: const [1],
        key: const [2],
        createdAt: now,
        lastActivityAt: now,
      ),
    );

    expect(
      registry.consumeNonce(sessionId: 'session', nonce: const [9]),
      isTrue,
    );
    expect(
      registry.consumeNonce(sessionId: 'session', nonce: const [9]),
      isFalse,
    );
    now = now.add(const Duration(minutes: 11));
    expect(registry.lookup(sessionId: 'session', token: const [1]), isNull);
  });
}
