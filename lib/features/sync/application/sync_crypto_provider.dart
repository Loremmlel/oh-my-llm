import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/features/sync/data/security/cryptography_sync_crypto.dart';

final syncCryptoProvider = Provider<CryptographySyncCrypto>(
  (ref) => CryptographySyncCrypto(),
);
