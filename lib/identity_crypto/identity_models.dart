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
  /// 16-char lowercase hex (8 bytes) derived from SHA-256(publicKeyBytes)[0..8].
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

  /// Compact offline QR invite URI (~95 chars -> fast low-density QR scan in dark venues).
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

/// Parsed friend invitation scanned from a DrimLink QR code.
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
      // Validate hex format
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
