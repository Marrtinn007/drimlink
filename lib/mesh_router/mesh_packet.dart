import 'dart:math';
import 'dart:typed_data';

import '../identity_crypto/crypto_service.dart';
import '../identity_crypto/identity_models.dart';

/// Packet types in DrimLink's compact 55-byte binary wire protocol.
class MeshPacketType {
  /// 1-to-1 End-to-End Encrypted payload (text, image, pin, SOS, or avatar sync).
  static const int chat = 0x01;

  /// End-to-End Encrypted delivery confirmation receipt.
  static const int deliveryAck = 0x02;

  /// Offline Group Room E2EE broadcast (`recipientIdBytes` = 8-byte `groupId`).
  static const int groupChat = 0x03;
}

/// Compact 55-byte header + variable ciphertext binary wire packet.
///
/// Byte `[2]` packs `((initialTtl & 0x0F) << 4) | (ttl & 0x0F)` so recipients
/// can compute exact multi-hop distance (`hopCount`) with zero header bloat!
class MeshPacket {
  static const int currentVersion = 0x01;
  static const int headerSize = 55;
  static final Random _rng = Random.secure();

  final int version;
  final int packetType;
  final int ttl;
  final int initialTtl;
  final Uint8List msgIdBytes; // 8 bytes
  final Uint8List senderIdBytes; // 8 bytes
  final Uint8List recipientIdBytes; // 8 bytes (User ID or Group ID)
  final Uint8List nonce; // 12 bytes
  final Uint8List mac; // 16 bytes
  final Uint8List ciphertext;

  const MeshPacket({
    this.version = currentVersion,
    required this.packetType,
    required this.ttl,
    int? initialTtl,
    required this.msgIdBytes,
    required this.senderIdBytes,
    required this.recipientIdBytes,
    required this.nonce,
    required this.mac,
    required this.ciphertext,
  }) : initialTtl = initialTtl ?? ttl;

  static Uint8List generateRandomMsgId() {
    final out = Uint8List(8);
    for (var i = 0; i < 8; i++) {
      out[i] = _rng.nextInt(256);
    }
    return out;
  }

  String get msgIdHex => ByteCodec.toHex(msgIdBytes);
  String get senderIdHex => ByteCodec.toHex(senderIdBytes);
  String get recipientIdHex => ByteCodec.toHex(recipientIdBytes);

  /// Number of BLE hops traveled (`1` = direct neighbor, `2+` = bridged through mesh relays).
  int get hopCount {
    final top = initialTtl >= ttl ? initialTtl : ttl;
    return (top - ttl + 1).clamp(1, 15);
  }

  /// AAD bound into ChaCha20-Poly1305 (excludes mutable byte `[2]` TTL).
  Uint8List get aadBytes => CryptoService.buildPacketAad(
        protocolVersion: version,
        packetType: packetType,
        msgIdBytes: msgIdBytes,
        senderIdBytes: senderIdBytes,
        recipientIdBytes: recipientIdBytes,
      );

  /// Returns a copy with decremented TTL for Phase 2 multi-hop forwarding,
  /// preserving `initialTtl` so the destination knows total hops traversed.
  MeshPacket decrementTtl() {
    return MeshPacket(
      version: version,
      packetType: packetType,
      ttl: ttl > 0 ? ttl - 1 : 0,
      initialTtl: initialTtl,
      msgIdBytes: msgIdBytes,
      senderIdBytes: senderIdBytes,
      recipientIdBytes: recipientIdBytes,
      nonce: nonce,
      mac: mac,
      ciphertext: ciphertext,
    );
  }

  Uint8List encode() {
    if (msgIdBytes.length != 8 ||
        senderIdBytes.length != 8 ||
        recipientIdBytes.length != 8 ||
        nonce.length != 12 ||
        mac.length != 16) {
      throw StateError('Invalid MeshPacket field lengths');
    }

    final clampedTtl = ttl.clamp(0, 15);
    final clampedInit = initialTtl.clamp(clampedTtl, 15);

    final out = Uint8List(headerSize + ciphertext.length);
    out[0] = version & 0xFF;
    out[1] = packetType & 0xFF;
    out[2] = ((clampedInit << 4) | clampedTtl) & 0xFF;
    out.setRange(3, 11, msgIdBytes);
    out.setRange(11, 19, senderIdBytes);
    out.setRange(19, 27, recipientIdBytes);
    out.setRange(27, 39, nonce);
    out.setRange(39, 55, mac);
    out.setRange(55, out.length, ciphertext);
    return out;
  }

  static MeshPacket? tryDecode(Uint8List raw) {
    if (raw.length <= headerSize) return null;
    final ver = raw[0];
    if (ver != currentVersion) return null;
    final type = raw[1];
    if (type != MeshPacketType.chat &&
        type != MeshPacketType.deliveryAck &&
        type != MeshPacketType.groupChat) {
      return null;
    }
    final ttlByte = raw[2];
    final currentTtl = ttlByte & 0x0F;
    if (currentTtl == 0) return null;
    final highNibble = (ttlByte >> 4) & 0x0F;
    final initTtl = highNibble >= currentTtl ? highNibble : currentTtl;

    return MeshPacket(
      version: ver,
      packetType: type,
      ttl: currentTtl,
      initialTtl: initTtl,
      msgIdBytes: Uint8List.fromList(raw.sublist(3, 11)),
      senderIdBytes: Uint8List.fromList(raw.sublist(11, 19)),
      recipientIdBytes: Uint8List.fromList(raw.sublist(19, 27)),
      nonce: Uint8List.fromList(raw.sublist(27, 39)),
      mac: Uint8List.fromList(raw.sublist(39, 55)),
      ciphertext: Uint8List.fromList(raw.sublist(55)),
    );
  }
}
