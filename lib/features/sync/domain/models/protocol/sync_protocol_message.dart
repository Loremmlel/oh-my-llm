import 'package:equatable/equatable.dart';

import 'package:oh_my_llm/features/settings/domain/models/transfer/settings_transfer_document.dart';

import 'package:oh_my_llm/features/sync/domain/models/protocol/sync_protocol_failure.dart';
import 'package:oh_my_llm/features/sync/domain/models/protocol/sync_protocol_version.dart';
import 'package:oh_my_llm/features/sync/domain/models/protocol/sync_types.dart';

export 'package:oh_my_llm/features/sync/domain/models/protocol/sync_protocol_codec.dart';

/// v4 wire message 的封闭类型集合。解析完成后不再向调用方暴露动态 Map。
sealed class SyncProtocolMessage extends Equatable {
  const SyncProtocolMessage({
    required this.requestId,
    this.protocolVersion = SyncProtocolVersionPolicy.current,
  });

  final int protocolVersion;
  final String requestId;
  String get kind;

  @override
  List<Object?> get props => [protocolVersion, requestId, kind];
}

final class PairingChallengeRequest extends SyncProtocolMessage {
  const PairingChallengeRequest({
    required super.requestId,
    required this.clientIdentity,
  });

  final String clientIdentity;
  @override
  String get kind => 'pairingChallengeRequest';

  @override
  List<Object?> get props => [...super.props, clientIdentity];
}

final class PairingChallengeResponse extends SyncProtocolMessage {
  const PairingChallengeResponse({
    required super.requestId,
    required this.pairingId,
    required this.challengeNonce,
    required this.serverIdentity,
    this.minimumProtocolVersion = SyncProtocolVersionPolicy.minimumSupported,
    this.maximumProtocolVersion = SyncProtocolVersionPolicy.maximumSupported,
  });

  final String pairingId;
  final String challengeNonce;
  final String serverIdentity;
  final int minimumProtocolVersion;
  final int maximumProtocolVersion;
  @override
  String get kind => 'pairingChallengeResponse';

  @override
  List<Object?> get props => [
    ...super.props,
    pairingId,
    challengeNonce,
    serverIdentity,
    minimumProtocolVersion,
    maximumProtocolVersion,
  ];
}

final class PairingProofRequest extends SyncProtocolMessage {
  const PairingProofRequest({
    required super.requestId,
    required this.pairingId,
    required this.clientIdentity,
    required this.clientDisplayName,
    required this.clientNonce,
    required this.proof,
  });

  final String pairingId;
  final String clientIdentity;
  final String clientDisplayName;
  final String clientNonce;
  final String proof;
  @override
  String get kind => 'pairingProofRequest';

  @override
  List<Object?> get props => [
    ...super.props,
    pairingId,
    clientIdentity,
    clientDisplayName,
    clientNonce,
    proof,
  ];
}

final class PairingProofResponse extends SyncProtocolMessage {
  const PairingProofResponse({
    required super.requestId,
    required this.serverIdentity,
    required this.proof,
  });

  final String serverIdentity;
  final String proof;
  @override
  String get kind => 'pairingProofResponse';

  @override
  List<Object?> get props => [...super.props, serverIdentity, proof];
}

final class SessionOpenRequest extends SyncProtocolMessage {
  const SessionOpenRequest({
    required super.requestId,
    required this.peerId,
    required this.clientNonce,
    required this.proof,
  });

  final String peerId;
  final String clientNonce;
  final String proof;
  @override
  String get kind => 'sessionOpenRequest';

  @override
  List<Object?> get props => [...super.props, peerId, clientNonce, proof];
}

final class SessionOpenResponse extends SyncProtocolMessage {
  const SessionOpenResponse({
    required super.requestId,
    required this.sessionId,
    required this.sessionToken,
    required this.serverNonce,
    required this.proof,
  });

  final String sessionId;
  final String sessionToken;
  final String serverNonce;
  final String proof;
  @override
  String get kind => 'sessionOpenResponse';

  @override
  List<Object?> get props => [
    ...super.props,
    sessionId,
    sessionToken,
    serverNonce,
    proof,
  ];
}

/// 已配对业务消息的共同外壳；密文的关联数据由所有这些公开字段组成。
sealed class EncryptedSyncMessage extends SyncProtocolMessage {
  const EncryptedSyncMessage({
    required super.requestId,
    required this.sessionId,
    required this.sessionToken,
    required this.issuedAtMs,
    required this.nonce,
    required this.ciphertext,
  });

  final String sessionId;
  final String sessionToken;
  final int issuedAtMs;
  final String nonce;
  final String ciphertext;

  @override
  List<Object?> get props => [
    ...super.props,
    sessionId,
    sessionToken,
    issuedAtMs,
    nonce,
    ciphertext,
  ];
}

final class EncryptedSyncRequest extends EncryptedSyncMessage {
  const EncryptedSyncRequest({
    required super.requestId,
    required super.sessionId,
    required super.sessionToken,
    required super.issuedAtMs,
    required super.nonce,
    required super.ciphertext,
  });

  @override
  String get kind => 'encryptedSyncRequest';
}

final class EncryptedSyncResponse extends EncryptedSyncMessage {
  const EncryptedSyncResponse({
    required super.requestId,
    required super.sessionId,
    required super.sessionToken,
    required super.issuedAtMs,
    required super.nonce,
    required super.ciphertext,
  });

  @override
  String get kind => 'encryptedSyncResponse';
}

/// 在认证前也可返回的最小公开错误，绝不带 payload、异常文本或秘密。
final class SyncProtocolError extends SyncProtocolMessage {
  const SyncProtocolError({required super.requestId, required this.failure});

  final SyncProtocolFailure failure;
  @override
  String get kind => 'error';

  @override
  List<Object?> get props => [...super.props, failure];
}

sealed class EncryptedSyncPayload extends Equatable {
  const EncryptedSyncPayload();
  String get kind;
}

final class SettingsSyncRequestPayload extends EncryptedSyncPayload {
  SettingsSyncRequestPayload(
    Set<SettingsSyncGroupId> groups, {
    required this.confirmedSensitive,
  }) : groups = Set.unmodifiable(groups);

  final Set<SettingsSyncGroupId> groups;
  final bool confirmedSensitive;
  @override
  String get kind => 'settingsSyncRequest';

  @override
  List<Object?> get props => [
    groups.map((group) => group.value).toList()..sort(),
    confirmedSensitive,
  ];
}

final class SettingsSyncResponsePayload extends EncryptedSyncPayload {
  const SettingsSyncResponsePayload(this.document);

  final SettingsTransferDocument document;
  @override
  String get kind => 'settingsSyncResponse';

  @override
  List<Object?> get props => [document];
}
