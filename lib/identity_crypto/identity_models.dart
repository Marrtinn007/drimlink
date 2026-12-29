import 'dart:convert';
import 'dart:typed_data';

/// Utilities for hex and URL-safe Base64 encoding used across DrimLink.
class ByteCodec {
  static String toHex(Uint8List bytes) {
    final sb = StringBuffer();
    for (final b in bytes) {
      sb.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  static Uint8List fromHex(String hex) {
    final clean = hex.trim().toLowerCase();
    if (clean.length.isOdd) {
      throw FormatException('Invalid hex length: ${clean.length}');
    }
    final out = Uint8List(clean.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  static String toBase64UrlNoPad(Uint8List bytes) {
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  static Uint8List fromBase64Url(String encoded) {
    var normalized = encoded.trim();
    final mod = normalized.length % 4;
    if (mod == 2) {
      normalized += '==';
    } else if (mod == 3) {
      normalized += '=';
    } else if (mod == 1) {
      throw const FormatException('Invalid Base64URL string length');
    }
    return Uint8List.fromList(base64Url.decode(normalized));
  }
}

/// The local user's cryptographic identity (stored offline on device).
class LocalIdentity {
  final String userId;
  final String nickname;
  final Uint8List publicKeyBytes;
  final Uint8List privateKeySeed;

  const LocalIdentity({
    required this.userId,
    required this.nickname,
    required this.publicKeyBytes,
    required this.privateKeySeed,
  });

  Uint8List get userIdBytes => ByteCodec.fromHex(userId);
  String get publicKeyBase64Url => ByteCodec.toBase64UrlNoPad(publicKeyBytes);
  String get shortTag => '#${userId.substring(0, 6).toUpperCase()}';

  String toQrInviteUri() {
    return Uri(
      scheme: 'drimlink',
      host: 'pair',
      queryParameters: {
        'v': '1',
        'id': userId,
        'name': nickname,
        'pk': publicKeyBase64Url,
      },
    ).toString();
  }
}

/// Parsed 1-to-1 friend invitation scanned from a DrimLink QR pass.
class PeerQrInvite {
  final String userId;
  final String nickname;
  final Uint8List publicKeyBytes;

  const PeerQrInvite({
    required this.userId,
    required this.nickname,
    required this.publicKeyBytes,
  });

  String get publicKeyBase64Url => ByteCodec.toBase64UrlNoPad(publicKeyBytes);

  static PeerQrInvite? tryParse(String raw) {
    try {
      final uri = Uri.parse(raw.trim());
      if (uri.scheme != 'drimlink' || uri.host != 'pair') {
        return null;
      }
      final id = (uri.queryParameters['id'] ?? '').trim().toLowerCase();
      final name = (uri.queryParameters['name'] ?? '').trim();
      final pkRaw = (uri.queryParameters['pk'] ?? '').trim();

      if (id.length != 16 || name.isEmpty || pkRaw.isEmpty) {
        return null;
      }
      final idBytes = ByteCodec.fromHex(id);
      if (idBytes.length != 8) return null;

      final pkBytes = ByteCodec.fromBase64Url(pkRaw);
      if (pkBytes.length != 32) return null;

      final safeName = name.length > 32 ? name.substring(0, 32) : name;
      return PeerQrInvite(
        userId: id,
        nickname: safeName,
        publicKeyBytes: pkBytes,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Offline E2EE Group Pass containing an 8-byte Group ID, 256-bit Symmetric Key,
/// and optional creator user ID for group disband permissions.
class GroupQrInvite {
  /// 16-char lowercase hex (8 bytes — maps cleanly into MeshPacket's 8-byte recipient slot).
  final String groupId;
  final String groupName;

  /// 32-byte (256-bit) symmetric group master key.
  final Uint8List secretKeyBytes;

  /// Optional 16-char hex userId of the group creator (disband owner).
  final String? creatorId;

  /// Creator's Ed25519 key, so a new member can verify owner commands from the start.
  final Uint8List? creatorSignKey;

  /// Which generation of the group key this pass holds (0 = never changed).
  final int keyEpoch;

  const GroupQrInvite({
    required this.groupId,
    required this.groupName,
    required this.secretKeyBytes,
    this.creatorId,
    this.creatorSignKey,
    this.keyEpoch = 0,
  });

  Uint8List get groupIdBytes => ByteCodec.fromHex(groupId);
  String get shortTag => '#G-${groupId.substring(0, 4).toUpperCase()}';

  String toQrInviteUri() {
    final params = <String, String>{
      'v': '1',
      'gid': groupId,
      'name': groupName,
      'gk': ByteCodec.toBase64UrlNoPad(secretKeyBytes),
      if (creatorId != null && creatorId!.isNotEmpty)
        'cid': creatorId!.toLowerCase(),
      if (creatorSignKey != null)
        'csk': ByteCodec.toBase64UrlNoPad(creatorSignKey!),
      if (keyEpoch > 0) 'ep': '$keyEpoch',
    };
    return Uri(
      scheme: 'drimlink',
      host: 'group',
      queryParameters: params,
    ).toString();
  }

  static GroupQrInvite? tryParse(String raw) {
    try {
      final uri = Uri.parse(raw.trim());
      if (uri.scheme != 'drimlink' || uri.host != 'group') {
        return null;
      }
      final gid = (uri.queryParameters['gid'] ?? '').trim().toLowerCase();
      final name = (uri.queryParameters['name'] ?? '').trim();
      final gkRaw = (uri.queryParameters['gk'] ?? '').trim();
      final cidRaw = (uri.queryParameters['cid'] ?? '').trim().toLowerCase();

      if (gid.length != 16 || name.isEmpty || gkRaw.isEmpty) {
        return null;
      }
      final gidBytes = ByteCodec.fromHex(gid);
      if (gidBytes.length != 8) return null;

      final gkBytes = ByteCodec.fromBase64Url(gkRaw);
      if (gkBytes.length != 32) return null;

      String? validCreatorId;
      if (cidRaw.length == 16) {
        try {
          if (ByteCodec.fromHex(cidRaw).length == 8) {
            validCreatorId = cidRaw;
          }
        } catch (_) {}
      }

      Uint8List? creatorSignKey;
      final cskRaw = (uri.queryParameters['csk'] ?? '').trim();
      if (cskRaw.isNotEmpty) {
        creatorSignKey = ByteCodec.fromBase64Url(cskRaw);
        if (creatorSignKey.length != 32) return null;
      }

      final safeName = name.length > 36 ? name.substring(0, 36) : name;
      return GroupQrInvite(
        groupId: gid,
        groupName: safeName,
        secretKeyBytes: gkBytes,
        creatorId: validCreatorId,
        creatorSignKey: creatorSignKey,
        keyEpoch: int.tryParse(uri.queryParameters['ep'] ?? '') ?? 0,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Content kinds carried inside E2EE encrypted payloads.
enum RichMessageKind {
  text,
  image,
  voice,
  pin,
  sos,
  profile,
  unsend,
  groupJoin,
  groupHello,
  groupDisband,
  groupRename,
  reaction,
  nudge,
  system,
  readReceipt;

  static RichMessageKind fromWire(String? raw) {
    for (final k in RichMessageKind.values) {
      if (k.name == raw) return k;
    }
    return RichMessageKind.text;
  }
}

/// Structured inner payload encrypted inside ChaCha20-Poly1305 ciphertext.
/// Backwards-compatible with plain UTF-8 text strings sent by v1 nodes.
class RichPayloadEnvelope {
  static const String _magicPrefix = '{"dl2":1,';

  final RichMessageKind kind;
  final String text;
  final String? senderName;
  final Uint8List? imageBytes;
  final Uint8List? audioBytes;
  final int? audioDurationMs;
  final String? spotLabel;
  final Uint8List? avatarBytes;
  final String? avatarFrameId;
  final String? bubbleStyleId;
  final String? statusText;
  final String? replyToMsgId;
  final String? replyToPreview;
  final String? replyToSenderName;

  /// Room theme shared by everyone in a chat. Carried on `profile` / `groupHello`
  /// packets because older app versions ignore unknown fields on those kinds.
  final Map<String, dynamic>? chatTheme;

  /// Machine-to-machine data (group receipts, public keys, new group keys).
  /// Travels as an extra field on existing kinds, because older app versions ignore
  /// unknown fields but would show an unknown kind as a text message.
  final Map<String, dynamic>? control;

  const RichPayloadEnvelope({
    required this.kind,
    this.text = '',
    this.senderName,
    this.imageBytes,
    this.audioBytes,
    this.audioDurationMs,
    this.spotLabel,
    this.avatarBytes,
    this.avatarFrameId,
    this.bubbleStyleId,
    this.statusText,
    this.replyToMsgId,
    this.replyToPreview,
    this.replyToSenderName,
    this.chatTheme,
    this.control,
  });

  String encodeToPlaintext({bool forceJson = false}) {
    // Keep pure 1-to-1 text compact if no extra metadata is attached
    if (!forceJson &&
        kind == RichMessageKind.text &&
        control == null &&
        senderName == null &&
        imageBytes == null &&
        audioBytes == null &&
        audioDurationMs == null &&
        spotLabel == null &&
        avatarBytes == null &&
        avatarFrameId == null &&
        (bubbleStyleId == null ||
            bubbleStyleId!.isEmpty ||
            bubbleStyleId == 'classic') &&
        statusText == null &&
        replyToMsgId == null &&
        replyToPreview == null &&
        replyToSenderName == null &&
        chatTheme == null) {
      return text;
    }
    final map = <String, dynamic>{
      'dl2': 1,
      'k': kind.name,
      if (text.isNotEmpty) 't': text,
      if (senderName != null && senderName!.isNotEmpty) 'n': senderName,
      if (spotLabel != null && spotLabel!.isNotEmpty) 's': spotLabel,
      if (imageBytes != null) 'img': base64Encode(imageBytes!),
      if (audioBytes != null) 'aud': base64Encode(audioBytes!),
      if (audioDurationMs != null) 'adur': audioDurationMs,
      if (avatarBytes != null) 'av': base64Encode(avatarBytes!),
      if (avatarFrameId != null && avatarFrameId!.isNotEmpty)
        'af': avatarFrameId,
      if (bubbleStyleId != null &&
          bubbleStyleId!.isNotEmpty &&
          bubbleStyleId != 'classic')
        'bs': bubbleStyleId,
      if (statusText != null) 'st': statusText,
      if (replyToMsgId != null && replyToMsgId!.isNotEmpty) 'rid': replyToMsgId,
      if (replyToPreview != null && replyToPreview!.isNotEmpty)
        'rtx': replyToPreview,
      if (replyToSenderName != null && replyToSenderName!.isNotEmpty)
        'rsn': replyToSenderName,
      if (chatTheme != null) 'th': chatTheme,
      if (control != null) 'c': control,
    };
    return jsonEncode(map);
  }

  static RichPayloadEnvelope decodeFromPlaintext(String clearText) {
    if (clearText.startsWith(_magicPrefix) ||
        (clearText.startsWith('{') && clearText.contains('"dl2":1'))) {
      try {
        final map = jsonDecode(clearText) as Map<String, dynamic>;
        if (map['dl2'] == 1) {
          final imgB64 = map['img'] as String?;
          final audB64 = map['aud'] as String?;
          final avB64 = map['av'] as String?;
          return RichPayloadEnvelope(
            kind: RichMessageKind.fromWire(map['k'] as String?),
            text: (map['t'] as String?) ?? '',
            senderName: map['n'] as String?,
            spotLabel: map['s'] as String?,
            imageBytes:
                imgB64 != null ? Uint8List.fromList(base64Decode(imgB64)) : null,
            audioBytes:
                audB64 != null ? Uint8List.fromList(base64Decode(audB64)) : null,
            audioDurationMs: (map['adur'] as num?)?.toInt(),
            avatarBytes:
                avB64 != null ? Uint8List.fromList(base64Decode(avB64)) : null,
            avatarFrameId: map['af'] as String?,
            bubbleStyleId: map['bs'] as String?,
            statusText: map['st'] as String?,
            replyToMsgId: map['rid'] as String?,
            replyToPreview: map['rtx'] as String?,
            replyToSenderName: map['rsn'] as String?,
            chatTheme: map['th'] is Map
                ? Map<String, dynamic>.from(map['th'] as Map)
                : null,
            control: map['c'] is Map
                ? Map<String, dynamic>.from(map['c'] as Map)
                : null,
          );
        }
      } catch (_) {
        // Fallback to plain text
      }
    }
    return RichPayloadEnvelope(
      kind: RichMessageKind.text,
      text: clearText,
    );
  }
}

/// Result of AEAD encryption (ChaCha20-Poly1305).
class EncryptedPayload {
  final Uint8List nonce; // 12 bytes
  final Uint8List mac; // 16 bytes
  final Uint8List ciphertext;

  const EncryptedPayload({
    required this.nonce,
    required this.mac,
    required this.ciphertext,
  });
}
