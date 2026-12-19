import 'dart:convert';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';

import 'identity_models.dart';
import 'key_storage.dart';

/// End-to-End Encryption & Cryptographic Identity Engine for DrimLink.
///
/// Primitives:
/// - Key Agreement: X25519 (RFC 7748)
/// - Key Derivation: HKDF-SHA256 (RFC 5869) with directional context binding
/// - Symmetric AEAD: ChaCha20-Poly1305 (RFC 8439) with header AAD binding
/// - Self-Certifying User ID: First 8 bytes (16 hex chars) of SHA-256(publicKey)
class CryptoService {
  final KeyStorage _keyStorage;
  final X25519 _x25519 = X25519();
  final Sha256 _sha256 = Sha256();
  final Hkdf _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  final Chacha20 _aead = Chacha20.poly1305Aead();

  LocalIdentity? _localIdentity;
  SimpleKeyPair? _cachedKeyPair;

  /// Cache of derived directional 32-byte symmetric keys:
  /// key = "$peerPubHex|$senderId>$recipientId"
  final Map<String, SecretKey> _sessionKeyCache = {};

  CryptoService({required KeyStorage keyStorage}) : _keyStorage = keyStorage;

  LocalIdentity? get currentIdentity => _localIdentity;
  bool get usingHardwareKeychain => _keyStorage.usingHardwareKeychain;

  /// Loads existing identity from secure storage, if onboarded.
  Future<LocalIdentity?> initialize() async {
    final loaded = await _keyStorage.loadIdentity();
    if (loaded != null) {
      _localIdentity = loaded;
      _cachedKeyPair = await _x25519.newKeyPairFromSeed(loaded.privateKeySeed);
    }
    return loaded;
  }

  /// Generates a brand-new X25519 identity, derives its 8-byte self-certifying
  /// User ID, and persists it securely.
  Future<LocalIdentity> createIdentity({required String nickname}) async {
    final cleanNickname = nickname.trim();
    if (cleanNickname.isEmpty) {
      throw ArgumentError('Nickname cannot be empty');
    }

    final keyPair = await _x25519.newKeyPair();
    final seedBytes = Uint8List.fromList(await keyPair.extractPrivateKeyBytes());
    final pubKey = await keyPair.extractPublicKey();
    final pubBytes = Uint8List.fromList(pubKey.bytes);
    final userId = await deriveUserIdFromPublicKey(pubBytes);

    final identity = LocalIdentity(
      userId: userId,
      nickname: cleanNickname,
      publicKeyBytes: pubBytes,
      privateKeySeed: seedBytes,
    );

    await _keyStorage.saveIdentity(identity);
    _localIdentity = identity;
    _cachedKeyPair = keyPair;
    _sessionKeyCache.clear();
    return identity;
  }

  /// Derives the 16-char lowercase hex User ID from a 32-byte X25519 public key.
  Future<String> deriveUserIdFromPublicKey(Uint8List publicKeyBytes) async {
    if (publicKeyBytes.length != 32) {
      throw ArgumentError('X25519 public key must be 32 bytes');
    }
    final digest = await _sha256.hash(publicKeyBytes);
    final prefix8 = Uint8List.fromList(digest.bytes.sublist(0, 8));
    return ByteCodec.toHex(prefix8);
  }

  /// Cryptographically verifies that a scanned QR invite's User ID genuinely
  /// belongs to its embedded X25519 public key (prevents impersonation).
  Future<bool> verifyInviteIntegrity(PeerQrInvite invite) async {
    if (invite.publicKeyBytes.length != 32) return false;
    final expectedId = await deriveUserIdFromPublicKey(invite.publicKeyBytes);
    return expectedId == invite.userId.toLowerCase();
  }

  /// Builds Additional Authenticated Data (AAD) binding immutable packet headers
  /// (excludes TTL so Phase 2 mesh relays can decrement TTL without breaking MAC).
  static Uint8List buildPacketAad({
    required int protocolVersion,
    required int packetType,
    required Uint8List msgIdBytes,
    required Uint8List senderIdBytes,
    required Uint8List recipientIdBytes,
  }) {
    if (msgIdBytes.length != 8 ||
        senderIdBytes.length != 8 ||
        recipientIdBytes.length != 8) {
      throw ArgumentError('msgId, senderId, and recipientId must each be 8 bytes');
    }
    final aad = Uint8List(26);
    aad[0] = protocolVersion & 0xFF;
    aad[1] = packetType & 0xFF;
    aad.setRange(2, 10, msgIdBytes);
    aad.setRange(10, 18, senderIdBytes);
    aad.setRange(18, 26, recipientIdBytes);
    return aad;
  }

  /// Encrypts a UTF-8 message for [recipientPublicKeyBytes] using X25519 + HKDF + ChaCha20-Poly1305.
  Future<EncryptedPayload> encryptForPeer({
    required String plaintext,
    required String recipientUserId,
    required Uint8List recipientPublicKeyBytes,
    required Uint8List aad,
  }) async {
    final me = _localIdentity;
    if (me == null) {
      throw StateError('Local identity not initialized');
    }
    final secretKey = await _deriveDirectionalKey(
      peerPublicKeyBytes: recipientPublicKeyBytes,
      senderUserId: me.userId,
      recipientUserId: recipientUserId.toLowerCase(),
    );

    final clearBytes = utf8.encode(plaintext);
    final nonce = _aead.newNonce(); // 12-byte CSPRNG nonce
    final secretBox = await _aead.encrypt(
      clearBytes,
      secretKey: secretKey,
      nonce: nonce,
      aad: aad,
    );

    return EncryptedPayload(
      nonce: Uint8List.fromList(secretBox.nonce),
      mac: Uint8List.fromList(secretBox.mac.bytes),
      ciphertext: Uint8List.fromList(secretBox.cipherText),
    );
  }

  /// Decrypts and authenticates an incoming payload from [senderPublicKeyBytes].
  /// Throws [SecretBoxAuthenticationError] if ciphertext, MAC, or AAD header was tampered with.
  Future<String> decryptFromPeer({
    required EncryptedPayload payload,
    required String senderUserId,
    required Uint8List senderPublicKeyBytes,
    required Uint8List aad,
  }) async {
    final me = _localIdentity;
    if (me == null) {
      throw StateError('Local identity not initialized');
    }
    final secretKey = await _deriveDirectionalKey(
      peerPublicKeyBytes: senderPublicKeyBytes,
      senderUserId: senderUserId.toLowerCase(),
      recipientUserId: me.userId,
    );

    final box = SecretBox(
      payload.ciphertext,
      nonce: payload.nonce,
      mac: Mac(payload.mac),
    );

    final clearBytes = await _aead.decrypt(
      box,
      secretKey: secretKey,
      aad: aad,
    );
    return utf8.decode(clearBytes);
  }

  Future<SecretKey> _deriveDirectionalKey({
    required Uint8List peerPublicKeyBytes,
    required String senderUserId,
    required String recipientUserId,
  }) async {
    final me = _localIdentity;
    if (me == null) {
      throw StateError('Local identity not initialized');
    }
    final kp = _cachedKeyPair ??=
        await _x25519.newKeyPairFromSeed(me.privateKeySeed);

    final cacheKey =
        '${ByteCodec.toHex(peerPublicKeyBytes)}|$senderUserId>$recipientUserId';
    final existing = _sessionKeyCache[cacheKey];
    if (existing != null) return existing;

    final remotePubKey = SimplePublicKey(
      peerPublicKeyBytes,
      type: KeyPairType.x25519,
    );
    final sharedSecret = await _x25519.sharedSecretKey(
      keyPair: kp,
      remotePublicKey: remotePubKey,
    );

    // Canonical symmetric salt = sorted(userA_bytes, userB_bytes) (16 bytes)
    final ids = [senderUserId, recipientUserId]..sort();
    final saltBytes = Uint8List(16)
      ..setRange(0, 8, ByteCodec.fromHex(ids[0]))
      ..setRange(8, 16, ByteCodec.fromHex(ids[1]));

    // Directional info prevents key/nonce stream reuse between Alice->Bob and Bob->Alice
    final infoBytes =
        utf8.encode('drimlink-e2ee-v1:$senderUserId->$recipientUserId');

    final derived = await _hkdf.deriveKey(
      secretKey: sharedSecret,
      nonce: saltBytes,
      info: infoBytes,
    );

    _sessionKeyCache[cacheKey] = derived;
    return derived;
  }
}
