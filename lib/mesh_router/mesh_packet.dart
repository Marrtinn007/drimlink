import 'dart:math';
import 'dart:typed_data';

import '../identity_crypto/crypto_service.dart';
import '../identity_crypto/identity_models.dart';

/// Packet types in DrimLink's compact binary wire protocol.
class MeshPacketType {
  /// End-to-End Encrypted chat message.
  static const int chat = 0x01;

  /// End-to-End Encrypted delivery confirmation receipt (ciphertext = 8-byte acked msgId).
  static const int deliveryAck = 0x02;
}

/// Compact 55-byte header + variable ciphertext binary wire packet.
///
/// Layout:
/// - `[0]`      : `version`     (1 byte, `0x01`)
/// - `[1]`      : `packetType`  (1 byte, `0x01` chat | `0x02` ack)
/// - `[2]`      : `ttl`         (1 byte, `1` in Phase 1; `5..7` in Phase 2)
/// - `[3..11]`  : `msgId`       (8 bytes)
/// - `[11..19]` : `senderId`    (8 bytes)
/// - `[19..27]` : `recipientId` (8 bytes)
/// - `[27..39]` : `nonce`       (12 bytes ChaCha20-Poly1305 nonce)
/// - `[39..55]` : `mac`         (16 bytes Poly1305 authentication tag)
/// - `[55..N]`  : `ciphertext`  (variable length)
class MeshPacket {
  static const int currentVersion = 0x01;
  static const int headerSize = 55;
  static final Random _rng = Random.secure();

  final int version;
  final int packetType;
  final int ttl;
  final Uint8List msgIdBytes; // 8 bytes
  final Uint8List senderIdBytes; // 8 bytes
  final Uint8List recipientIdBytes; // 8 bytes
  final Uint8List nonce; // 12 bytes
  final Uint8List mac; // 16 bytes
  final Uint8List ciphertext;

  const MeshPacket({
    this.version = currentVersion,
    required this.packetType,
    required this.ttl,
    required this.msgIdBytes,
    required this.senderIdBytes,
    required this.recipientIdBytes,
    required this.nonce,
    required this.mac,
    required this.ciphertext,
  });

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

  /// AAD bound into ChaCha20-Poly1305 (excludes mutable TTL).
  Uint8List get aadBytes => CryptoService.buildPacketAad(
        protocolVersion: version,
        packetType: packetType,
        msgIdBytes: msgIdBytes,
        senderIdBytes: senderIdBytes,
        recipientIdBytes: recipientIdBytes,
      );

  /// Returns a copy with decremented TTL for Phase 2 multi-hop forwarding.
  MeshPacket decrementTtl() {
    return MeshPacket(
      version: version,
      packetType: packetType,
      ttl: ttl > 0 ? ttl - 1 : 0,
      msgIdBytes: msgIdBytes,
      senderIdBytes: senderIdBytes,
      recipientIdBytes: recipientIdBytes,
      nonce: nonce,
      mac: mac,
      ciphertext: ciphertext,
    );
  }

  /// Serializes this packet into compact binary bytes for BLE transport.
  Uint8List encode() {
    if (msgIdBytes.length != 8 ||
        senderIdBytes.length != 8 ||
        recipientIdBytes.length != 8 ||
        nonce.length != 12 ||
        mac.length != 16) {
      throw StateError('Invalid MeshPacket field lengths');
    }

    final out = Uint8List(headerSize + ciphertext.length);
    out[0] = version & 0xFF;
    out[1] = packetType & 0xFF;
    out[2] = ttl & 0xFF;
    out.setRange(3, 11, msgIdBytes);
    out.setRange(11, 19, senderIdBytes);
    out.setRange(19, 27, recipientIdBytes);
    out.setRange(27, 39, nonce);
    out.setRange(39, 55, mac);
    out.setRange(55, out.length, ciphertext);
    return out;
  }

  /// Parses raw binary bytes into a [MeshPacket], or returns `null` if malformed.
  static MeshPacket? tryDecode(Uint8List raw) {
    if (raw.length <= headerSize) return null;
    final ver = raw[0];
    if (ver != currentVersion) return null;
    final type = raw[1];
    if (type != MeshPacketType.chat && type != MeshPacketType.deliveryAck) {
      return null;
    }
    final ttl = raw[2];
    if (ttl == 0) return null;

    return MeshPacket(
      version: ver,
      packetType: type,
      ttl: ttl,
      msgIdBytes: Uint8List.fromList(raw.sublist(3, 11)),
      senderIdBytes: Uint8List.fromList(raw.sublist(11, 19)),
      recipientIdBytes: Uint8List.fromList(raw.sublist(19, 27)),
      nonce: Uint8List.fromList(raw.sublist(27, 39)),
      mac: Uint8List.fromList(raw.sublist(39, 55)),
      ciphertext: Uint8List.fromList(raw.sublist(55)),
    );
  }
}
