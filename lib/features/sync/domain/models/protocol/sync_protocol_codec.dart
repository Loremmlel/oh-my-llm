import 'dart:convert';

import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_document_codec.dart';
import 'package:oh_my_llm/features/sync/domain/models/protocol/sync_protocol_failure.dart';
import 'package:oh_my_llm/features/sync/domain/models/protocol/sync_protocol_message.dart';
import 'package:oh_my_llm/features/sync/domain/models/protocol/sync_protocol_version.dart';
import 'package:oh_my_llm/features/sync/domain/models/protocol/sync_types.dart';

/// Codec 的错误不会泄漏原始 JSON；handler 可直接映射到 public error。
sealed class SyncProtocolDecodeResult {
  const SyncProtocolDecodeResult();
}

final class SyncProtocolDecodeSuccess extends SyncProtocolDecodeResult {
  const SyncProtocolDecodeSuccess(this.message);
  final SyncProtocolMessage message;
}

final class SyncProtocolDecodeFailure extends SyncProtocolDecodeResult {
  const SyncProtocolDecodeFailure(this.failure);
  final SyncProtocolFailure failure;
}

/// Sync v4 唯一 JSON 边界。字段类型、ID、base64 和 group/document 均严格验证。
final class SyncProtocolCodec {
  const SyncProtocolCodec._();

  static String encode(SyncProtocolMessage message) =>
      jsonEncode(_messageJson(message));

  static SyncProtocolDecodeResult decode(String raw) {
    try {
      final value = jsonDecode(raw);
      if (value is! Map) return _malformed();
      return decodeObject(Map<String, Object?>.from(value));
    } catch (_) {
      return _malformed();
    }
  }

  static SyncProtocolDecodeResult decodeObject(Map<String, Object?> raw) {
    try {
      final version = _int(raw, 'protocolVersion');
      final compatible = SyncProtocolVersionPolicy.check(version);
      if (!compatible.isSupported) {
        return SyncProtocolDecodeFailure(
          SyncProtocolFailure(
            SyncProtocolErrorCode.unsupportedProtocol,
            minimumProtocolVersion: SyncProtocolVersionPolicy.minimumSupported,
            maximumProtocolVersion: SyncProtocolVersionPolicy.maximumSupported,
          ),
        );
      }
      final requestId = _id(raw, 'requestId');
      final kind = _id(raw, 'kind');
      return SyncProtocolDecodeSuccess(
        _readMessage(raw, kind, requestId, version),
      );
    } catch (_) {
      return _malformed();
    }
  }

  static Map<String, Object?> payloadToJson(EncryptedSyncPayload payload) =>
      switch (payload) {
        SettingsSyncRequestPayload(:final groups, :final confirmedSensitive) =>
          {
            'kind': payload.kind,
            'groups': groups.map((group) => group.value).toList()..sort(),
            'confirmedSensitive': confirmedSensitive,
          },
        SettingsSyncResponsePayload(:final document) => {
          'kind': payload.kind,
          'document': document.toJson(),
        },
      };

  static EncryptedSyncPayload? tryDecodePayload(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return _readPayload(Map<String, Object?>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  static String encodePayload(EncryptedSyncPayload payload) =>
      jsonEncode(payloadToJson(payload));

  static Map<String, Object?> aadJson(EncryptedSyncMessage message) => {
    'protocolVersion': message.protocolVersion,
    'kind': message.kind,
    'requestId': message.requestId,
    'sessionId': message.sessionId,
    'sessionToken': message.sessionToken,
    'issuedAtMs': message.issuedAtMs,
    'nonce': message.nonce,
  };

  static String canonicalAad(EncryptedSyncMessage message) =>
      jsonEncode(aadJson(message));

  static SyncProtocolDecodeFailure _malformed() =>
      const SyncProtocolDecodeFailure(
        SyncProtocolFailure(SyncProtocolErrorCode.malformedMessage),
      );

  static SyncProtocolMessage _readMessage(
    Map<String, Object?> raw,
    String kind,
    String requestId,
    int version,
  ) {
    switch (kind) {
      case 'pairingChallengeRequest':
        return PairingChallengeRequest(
          requestId: requestId,
          clientIdentity: _id(raw, 'clientIdentity'),
        );
      case 'pairingChallengeResponse':
        return PairingChallengeResponse(
          requestId: requestId,
          pairingId: _id(raw, 'pairingId'),
          challengeNonce: _base64(raw, 'challengeNonce'),
          serverIdentity: _id(raw, 'serverIdentity'),
          minimumProtocolVersion: _int(raw, 'minimumProtocolVersion'),
          maximumProtocolVersion: _int(raw, 'maximumProtocolVersion'),
        );
      case 'pairingProofRequest':
        return PairingProofRequest(
          requestId: requestId,
          pairingId: _id(raw, 'pairingId'),
          clientIdentity: _id(raw, 'clientIdentity'),
          clientDisplayName: _id(raw, 'clientDisplayName'),
          clientNonce: _base64(raw, 'clientNonce'),
          proof: _base64(raw, 'proof'),
        );
      case 'pairingProofResponse':
        return PairingProofResponse(
          requestId: requestId,
          serverIdentity: _id(raw, 'serverIdentity'),
          proof: _base64(raw, 'proof'),
        );
      case 'sessionOpenRequest':
        return SessionOpenRequest(
          requestId: requestId,
          peerId: _id(raw, 'peerId'),
          clientNonce: _base64(raw, 'clientNonce'),
          proof: _base64(raw, 'proof'),
        );
      case 'sessionOpenResponse':
        return SessionOpenResponse(
          requestId: requestId,
          sessionId: _id(raw, 'sessionId'),
          sessionToken: _base64(raw, 'sessionToken'),
          serverNonce: _base64(raw, 'serverNonce'),
          proof: _base64(raw, 'proof'),
        );
      case 'encryptedSyncRequest':
        return EncryptedSyncRequest(
          requestId: requestId,
          sessionId: _id(raw, 'sessionId'),
          sessionToken: _base64(raw, 'sessionToken'),
          issuedAtMs: _int(raw, 'issuedAtMs'),
          nonce: _base64(raw, 'nonce'),
          ciphertext: _base64(raw, 'ciphertext'),
        );
      case 'encryptedSyncResponse':
        return EncryptedSyncResponse(
          requestId: requestId,
          sessionId: _id(raw, 'sessionId'),
          sessionToken: _base64(raw, 'sessionToken'),
          issuedAtMs: _int(raw, 'issuedAtMs'),
          nonce: _base64(raw, 'nonce'),
          ciphertext: _base64(raw, 'ciphertext'),
        );
      case 'error':
        return SyncProtocolError(
          requestId: requestId,
          failure: _readFailure(raw),
        );
      default:
        throw const FormatException();
    }
  }

  static EncryptedSyncPayload _readPayload(Map<String, Object?> raw) {
    switch (_id(raw, 'kind')) {
      case 'settingsSyncRequest':
        if (!_hasExactKeys(raw, {'kind', 'groups', 'confirmedSensitive'})) {
          throw const FormatException();
        }
        final list = raw['groups'];
        if (list is! List || list.isEmpty) throw const FormatException();
        final groups = <SettingsSyncGroupId>{};
        for (final value in list) {
          if (value is! String || !_isValidGroupId(value)) {
            throw const FormatException();
          }
          if (!groups.add(SettingsSyncGroupId(value))) {
            throw const FormatException();
          }
        }
        final rawConfirmedSensitive = raw['confirmedSensitive'];
        if (rawConfirmedSensitive is! bool) {
          throw const FormatException();
        }
        return SettingsSyncRequestPayload(
          groups,
          confirmedSensitive: rawConfirmedSensitive,
        );
      case 'settingsSyncResponse':
        if (!_hasExactKeys(raw, {'kind', 'document'})) {
          throw const FormatException();
        }
        final document = raw['document'];
        if (document is! Map) throw const FormatException();
        final decoded = SettingsTransferDocumentCodec.decodeObject(
          Map<String, Object?>.from(document),
        );
        if (decoded is! SettingsTransferDocumentDecodeSuccess) {
          throw const FormatException();
        }
        return SettingsSyncResponsePayload(decoded.document);
      default:
        throw const FormatException();
    }
  }

  static Map<String, Object?> _messageJson(SyncProtocolMessage message) {
    final map = <String, Object?>{
      'protocolVersion': message.protocolVersion,
      'kind': message.kind,
      'requestId': message.requestId,
    };
    switch (message) {
      case PairingChallengeRequest(:final clientIdentity):
        map['clientIdentity'] = clientIdentity;
      case PairingChallengeResponse(
        :final pairingId,
        :final challengeNonce,
        :final serverIdentity,
        :final minimumProtocolVersion,
        :final maximumProtocolVersion,
      ):
        map.addAll({
          'pairingId': pairingId,
          'challengeNonce': challengeNonce,
          'serverIdentity': serverIdentity,
          'minimumProtocolVersion': minimumProtocolVersion,
          'maximumProtocolVersion': maximumProtocolVersion,
        });
      case PairingProofRequest(
        :final pairingId,
        :final clientIdentity,
        :final clientDisplayName,
        :final clientNonce,
        :final proof,
      ):
        map.addAll({
          'pairingId': pairingId,
          'clientIdentity': clientIdentity,
          'clientDisplayName': clientDisplayName,
          'clientNonce': clientNonce,
          'proof': proof,
        });
      case PairingProofResponse(:final serverIdentity, :final proof):
        map.addAll({'serverIdentity': serverIdentity, 'proof': proof});
      case SessionOpenRequest(:final peerId, :final clientNonce, :final proof):
        map.addAll({
          'peerId': peerId,
          'clientNonce': clientNonce,
          'proof': proof,
        });
      case SessionOpenResponse(
        :final sessionId,
        :final sessionToken,
        :final serverNonce,
        :final proof,
      ):
        map.addAll({
          'sessionId': sessionId,
          'sessionToken': sessionToken,
          'serverNonce': serverNonce,
          'proof': proof,
        });
      case EncryptedSyncMessage():
        map.addAll({
          'sessionId': message.sessionId,
          'sessionToken': message.sessionToken,
          'issuedAtMs': message.issuedAtMs,
          'nonce': message.nonce,
          'ciphertext': message.ciphertext,
        });
      case SyncProtocolError(:final failure):
        map.addAll({
          'code': failure.code.name,
          if (failure.minimumProtocolVersion != null)
            'minimumProtocolVersion': failure.minimumProtocolVersion,
          if (failure.maximumProtocolVersion != null)
            'maximumProtocolVersion': failure.maximumProtocolVersion,
        });
    }
    return map;
  }

  static SyncProtocolFailure _readFailure(Map<String, Object?> raw) {
    final code = _id(raw, 'code');
    final match = SyncProtocolErrorCode.values.where(
      (item) => item.name == code,
    );
    if (match.isEmpty) throw const FormatException();
    final minimum = raw['minimumProtocolVersion'];
    final maximum = raw['maximumProtocolVersion'];
    if ((minimum != null && minimum is! int) ||
        (maximum != null && maximum is! int)) {
      throw const FormatException();
    }
    return SyncProtocolFailure(
      match.single,
      minimumProtocolVersion: minimum as int?,
      maximumProtocolVersion: maximum as int?,
    );
  }

  static String _id(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is! String || value.trim().isEmpty) throw const FormatException();
    return value;
  }

  static int _int(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is! int) throw const FormatException();
    return value;
  }

  static String _base64(Map<String, Object?> map, String key) {
    final value = _id(map, key);
    try {
      if (base64Encode(base64Decode(value)) != value) {
        throw const FormatException();
      }
      return value;
    } catch (_) {
      throw const FormatException();
    }
  }
}

bool _isValidGroupId(String value) =>
    RegExp(r'^[a-z][A-Za-z0-9]*$').hasMatch(value);

bool _hasExactKeys(Map<String, Object?> raw, Set<String> expected) =>
    raw.length == expected.length && raw.keys.every(expected.contains);
