import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';

import 'identity_models.dart';
import 'key_storage.dart';

/// End-to-End Encryption & Cryptographic Identity Engine for DrimLink.
///
/// Primitives:
/// - 1-to-1 Key Agreement: X25519 (RFC 7748) + HKDF-SHA256 directional derivation
/// - Group Rooms: 256-bit CSPRNG Group Master Key + HKDF-SHA256 per-packet subkey
/// - Symmetric AEAD: ChaCha20-Poly1305 (RFC 8439) with header AAD binding
/// - Self-Certifying User ID: First 8 bytes (16 hex chars) of SHA-256(publicKey)
class CryptoService {
  static final Random _rng = Random.secure();

  final KeyStorage _keyStorage;
  final X25519 _x25519 = X25519();
  final Sha256 _sha256 = Sha256();
  final Hkdf _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  final Chacha20 _aead = Chacha20.poly1305Aead();

  LocalIdentity? _localIdentity;
  SimpleKeyPair? _cachedKeyPair;

  final Map<String, SecretKey> _sessionKeyCache = {};

  CryptoService({required KeyStorage keyStorage}) : _keyStorage = keyStorage;

  LocalIdentity? get currentIdentity => _localIdentity;
  bool get usingHardwareKeychain => _keyStorage.usingHardwareKeychain;

  Future<LocalIdentity?> initialize() async {
    final loaded = await _keyStorage.loadIdentity();
    if (loaded != null) {
      _localIdentity = loaded;
      _cachedKeyPair = await _x25519.newKeyPairFromSeed(loaded.privateKeySeed);
    }
    return loaded;
  }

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
    _signingKeyPair = null;
    _prekeys = null;
    return identity;
  }

  // MARK: - Group sender signatures (Ed25519)

  static final Ed25519 _ed25519 = Ed25519();
  static final RegExp _signatureTail =
      RegExp(r'^,"sp":"([\w-]{43})","sg":"([\w-]{86})"\}$');
  static const int _signatureTailLength = 146;

  SimpleKeyPair? _signingKeyPair;

  /// Derived from the identity seed, so it survives a backup and needs no storage.
  Future<SimpleKeyPair> _signingKeys() async {
    final me = _localIdentity;
    if (me == null) throw StateError('Local identity not initialized');
    final existing = _signingKeyPair;
    if (existing != null) return existing;
    final seed = await _hkdf.deriveKey(
      secretKey: SecretKey(me.privateKeySeed),
      nonce: me.userIdBytes,
      info: utf8.encode('drimlink-sign-v1'),
    );
    return _signingKeyPair =
        await _ed25519.newKeyPairFromSeed(await seed.extractBytes());
  }

  /// Protects the message database on this phone. Differs per identity.
  Future<List<int>> databaseKey(LocalIdentity identity) async {
    final key = await _hkdf.deriveKey(
      secretKey: SecretKey(identity.privateKeySeed),
      nonce: identity.userIdBytes,
      info: utf8.encode('drimlink-db-v1'),
    );
    return key.extractBytes();
  }

  Future<Uint8List> signingPublicKey() async => Uint8List.fromList(
        (await (await _signingKeys()).extractPublicKey()).bytes,
      );

  static Future<List<int>> _signedDigest(
    String body,
    String groupId,
    String msgIdHex,
    String senderUserId,
  ) async {
    final bodyHash = await Sha256().hash(utf8.encode(body));
    return [
      ...utf8.encode(
        'drimlink-group-sig-v1|${groupId.toLowerCase()}|'
        '${msgIdHex.toLowerCase()}|${senderUserId.toLowerCase()}|',
      ),
      ...bodyHash.bytes,
    ];
  }

  /// Appends the sender's signature as two extra JSON fields (ignored by old versions).
  Future<String> signGroupPayload({
    required String jsonBody,
    required String groupId,
    required String msgIdHex,
  }) async {
    final me = _localIdentity;
    if (me == null) throw StateError('Local identity not initialized');
    final signature = await _ed25519.sign(
      await _signedDigest(jsonBody, groupId, msgIdHex, me.userId),
      keyPair: await _signingKeys(),
    );
    final sp = ByteCodec.toBase64UrlNoPad(await signingPublicKey());
    final sg =
        ByteCodec.toBase64UrlNoPad(Uint8List.fromList(signature.bytes));
    return '${jsonBody.substring(0, jsonBody.length - 1)},"sp":"$sp","sg":"$sg"}';
  }

  /// Returns the key that signed [payload], or null when it carries no signature.
  /// Throws when a signature is present but wrong.
  Future<Uint8List?> verifyGroupPayload({
    required String payload,
    required String groupId,
    required String msgIdHex,
    required String senderUserId,
  }) async {
    if (payload.length <= _signatureTailLength) return null;
    final split = payload.length - _signatureTailLength;
    final match = _signatureTail.firstMatch(payload.substring(split));
    if (match == null) return null;
    final signer = ByteCodec.fromBase64Url(match.group(1)!);
    final valid = await _ed25519.verify(
      await _signedDigest(
        '${payload.substring(0, split)}}',
        groupId,
        msgIdHex,
        senderUserId,
      ),
      signature: Signature(
        ByteCodec.fromBase64Url(match.group(2)!),
        publicKey: SimplePublicKey(signer, type: KeyPairType.ed25519),
      ),
    );
    if (!valid) throw const FormatException('Bad group sender signature');
    return signer;
  }

  Uint8List generateGroupKey() =>
      Uint8List.fromList(List<int>.generate(32, (_) => _rng.nextInt(256)));

  // MARK: - Rotating 1-to-1 keys

  /// Friends encrypt to the newest key. A key's private half is erased after
  /// [prekeyLifetime], after which captured messages sealed to it stay unreadable
  /// even if the identity key leaks.
  static const Duration prekeyRotation = Duration(days: 1);
  static const Duration prekeyLifetime = Duration(days: 5);

  /// First byte is invalid UTF-8, so it can never be mistaken for a plain message.
  static const List<int> _sealedMagic = [0xFF, 0x44, 0x4C, 0x46, 0x53, 0x01];

  List<({PeerPrekey public, Uint8List seed})>? _prekeys;
  Future<void> _prekeyLock = Future<void>.value();

  Future<List<({PeerPrekey public, Uint8List seed})>> _loadPrekeys() async {
    final cached = _prekeys;
    if (cached != null) return cached;
    final out = <({PeerPrekey public, Uint8List seed})>[];
    final raw = await _keyStorage.loadPrekeys();
    if (raw != null) {
      try {
        for (final item in jsonDecode(raw) as List) {
          final map = item as Map<String, dynamic>;
          out.add((
            public: PeerPrekey.fromControl(map)!,
            seed: ByteCodec.fromBase64Url(map['s'] as String),
          ));
        }
      } catch (_) {
        out.clear();
      }
    }
    return _prekeys = out;
  }

  /// The key to hand to friends. Creates a new one daily and erases expired ones.
  Future<PeerPrekey> currentPrekey({DateTime? now}) {
    final result = _prekeyLock.then((_) => _rotatePrekeys(now));
    _prekeyLock = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<PeerPrekey> _rotatePrekeys(DateTime? now) async {
    final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final keys = await _loadPrekeys();
    final kept = keys
        .where((k) =>
            nowMs - k.public.createdAtMs < prekeyLifetime.inMilliseconds &&
            k.public.createdAtMs <= nowMs + prekeyRotation.inMilliseconds)
        .toList();
    var changed = kept.length != keys.length;
    if (kept.isEmpty ||
        nowMs - kept.last.public.createdAtMs >= prekeyRotation.inMilliseconds) {
      final seed = generateGroupKey();
      final pair = await _x25519.newKeyPairFromSeed(seed);
      kept.add((
        public: PeerPrekey(
          id: ByteCodec.toHex(generateGroupKey().sublist(0, 8)),
          publicKey:
              Uint8List.fromList((await pair.extractPublicKey()).bytes),
          createdAtMs: nowMs,
        ),
        seed: seed,
      ));
      changed = true;
    }
    if (changed) {
      await _keyStorage.savePrekeys(jsonEncode([
        for (final k in kept)
          {
            ...k.public.toControl(),
            's': ByteCodec.toBase64UrlNoPad(k.seed),
          },
      ]));
      _prekeys = kept;
    }
    return kept.last.public;
  }

  Future<SecretKey> _prekeySecret({
    required SimpleKeyPair mine,
    required List<int> theirs,
    required String prekeyId,
    required String senderUserId,
    required String recipientUserId,
  }) async {
    final shared = await _x25519.sharedSecretKey(
      keyPair: mine,
      remotePublicKey: SimplePublicKey(theirs, type: KeyPairType.x25519),
    );
    return _hkdf.deriveKey(
      secretKey: shared,
      nonce: ByteCodec.fromHex(prekeyId),
      info: utf8.encode('drimlink-fs-v1:$senderUserId->$recipientUserId'),
    );
  }

  Future<List<int>> _sealToPrekey(
    List<int> clear,
    PeerPrekey prekey,
    String recipientUserId,
    Uint8List aad,
  ) async {
    final ephemeral = await _x25519.newKeyPair();
    final ephemeralPub = (await ephemeral.extractPublicKey()).bytes;
    final box = await _aead.encrypt(
      clear,
      secretKey: await _prekeySecret(
        mine: ephemeral,
        theirs: prekey.publicKey,
        prekeyId: prekey.id,
        senderUserId: _localIdentity!.userId,
        recipientUserId: recipientUserId.toLowerCase(),
      ),
      nonce: _aead.newNonce(),
      aad: [...aad, ...ephemeralPub],
    );
    return [
      ..._sealedMagic,
      ...ByteCodec.fromHex(prekey.id),
      ...ephemeralPub,
      ...box.nonce,
      ...box.mac.bytes,
      ...box.cipherText,
    ];
  }

  Future<List<int>> _openPrekeySeal(
    List<int> data,
    String senderUserId,
    Uint8List aad,
  ) async {
    final idStart = _sealedMagic.length;
    final id =
        ByteCodec.toHex(Uint8List.fromList(data.sublist(idStart, idStart + 8)));
    final ephemeralPub = data.sublist(idStart + 8, idStart + 40);
    for (final key in await _loadPrekeys()) {
      if (key.public.id != id) continue;
      return _aead.decrypt(
        SecretBox(
          data.sublist(idStart + 68),
          nonce: data.sublist(idStart + 40, idStart + 52),
          mac: Mac(data.sublist(idStart + 52, idStart + 68)),
        ),
        secretKey: await _prekeySecret(
          mine: await _x25519.newKeyPairFromSeed(key.seed),
          theirs: ephemeralPub,
          prekeyId: id,
          senderUserId: senderUserId.toLowerCase(),
          recipientUserId: _localIdentity!.userId,
        ),
        aad: [...aad, ...ephemeralPub],
      );
    }
    throw const PrekeyMissingException();
  }

  Future<LocalIdentity> updateDisplayHandle(String nickname) async {
    final clean = nickname.trim();
    final cur = _localIdentity;
    if (cur == null || clean.isEmpty) {
      throw StateError('Identity not initialized');
    }
    final updated = LocalIdentity(
      userId: cur.userId,
      nickname: clean,
      publicKeyBytes: cur.publicKeyBytes,
      privateKeySeed: cur.privateKeySeed,
    );
    await _keyStorage.saveIdentity(updated);
    _localIdentity = updated;
    return updated;
  }

  /// Wipes local cryptographic identity and cached session keys (used by Panic Wipe).
  Future<void> clearIdentity() async {
    _localIdentity = null;
    _cachedKeyPair = null;
    _sessionKeyCache.clear();
    _signingKeyPair = null;
    _prekeys = null;
    await _keyStorage.deleteIdentity();
  }

  /// Restores a verified cryptographic identity from an offline encrypted `.drim` backup.
  Future<LocalIdentity> restoreIdentity(LocalIdentity identity) async {
    if (identity.publicKeyBytes.length != 32 ||
        identity.privateKeySeed.length != 32) {
      throw const FormatException('Invalid X25519 key length in backup');
    }
    final keyPair = await _x25519.newKeyPairFromSeed(identity.privateKeySeed);
    final extractedPub = Uint8List.fromList((await keyPair.extractPublicKey()).bytes);
    final derivedId = await deriveUserIdFromPublicKey(extractedPub);
    if (derivedId != identity.userId.toLowerCase()) {
      throw const FormatException('Backup private key does not match identity ID');
    }
    final verified = LocalIdentity(
      userId: derivedId,
      nickname: identity.nickname.trim().isEmpty ? 'DrimLink' : identity.nickname.trim(),
      publicKeyBytes: extractedPub,
      privateKeySeed: identity.privateKeySeed,
    );
    await _keyStorage.saveIdentity(verified);
    _localIdentity = verified;
    _cachedKeyPair = keyPair;
    _sessionKeyCache.clear();
    _signingKeyPair = null;
    _prekeys = null;
    return verified;
  }

  /// Generates a fresh 8-byte Group ID and 256-bit Symmetric Group Key for an offline room.
  GroupQrInvite generateGroupCredentials({
    required String groupName,
    String? creatorId,
  }) {
    final clean = groupName.trim();
    if (clean.isEmpty) {
      throw ArgumentError('Group name cannot be empty');
    }
    final gid = Uint8List(8);
    final gkey = Uint8List(32);
    for (var i = 0; i < 8; i++) {
      gid[i] = _rng.nextInt(256);
    }
    for (var i = 0; i < 32; i++) {
      gkey[i] = _rng.nextInt(256);
    }
    return GroupQrInvite(
      groupId: ByteCodec.toHex(gid),
      groupName: clean,
      secretKeyBytes: gkey,
      creatorId: creatorId ?? _localIdentity?.userId,
    );
  }

  Future<String> deriveUserIdFromPublicKey(Uint8List publicKeyBytes) async {
    if (publicKeyBytes.length != 32) {
      throw ArgumentError('X25519 public key must be 32 bytes');
    }
    final digest = await _sha256.hash(publicKeyBytes);
    final prefix8 = Uint8List.fromList(digest.bytes.sublist(0, 8));
    return ByteCodec.toHex(prefix8);
  }

  Future<bool> verifyInviteIntegrity(PeerQrInvite invite) async {
    if (invite.publicKeyBytes.length != 32) return false;
    final expectedId = await deriveUserIdFromPublicKey(invite.publicKeyBytes);
    return expectedId == invite.userId.toLowerCase();
  }

  /// Builds Additional Authenticated Data (AAD) binding immutable packet headers
  /// (excludes mutable TTL byte so multi-hop mesh relays can decrement TTL cleanly).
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
      throw ArgumentError(
        'msgId, senderId, and recipientId must each be 8 bytes',
      );
    }
    final aad = Uint8List(26);
    aad[0] = protocolVersion & 0xFF;
    aad[1] = packetType & 0xFF;
    aad.setRange(2, 10, msgIdBytes);
    aad.setRange(10, 18, senderIdBytes);
    aad.setRange(18, 26, recipientIdBytes);
    return aad;
  }

  /// Encrypts a UTF-8 payload for a 1-to-1 peer using X25519 + HKDF + ChaCha20-Poly1305.
  Future<EncryptedPayload> encryptForPeer({
    required String plaintext,
    required String recipientUserId,
    required Uint8List recipientPublicKeyBytes,
    required Uint8List aad,
    PeerPrekey? prekey,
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

    // The outer layer with the identity keys still proves who sent it.
    final encoded = utf8.encode(plaintext);
    final clearBytes = prekey == null
        ? encoded
        : await _sealToPrekey(encoded, prekey, recipientUserId, aad);
    final nonce = _aead.newNonce();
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

  /// Decrypts and authenticates an incoming 1-to-1 payload from [senderPublicKeyBytes].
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
    if (clearBytes.isNotEmpty && clearBytes.first == _sealedMagic.first) {
      return utf8.decode(await _openPrekeySeal(clearBytes, senderUserId, aad));
    }
    return utf8.decode(clearBytes);
  }

  /// Encrypts a broadcast payload for an Offline Group Room using 256-bit HKDF + ChaCha20-Poly1305.
  Future<EncryptedPayload> encryptForGroup({
    required String plaintext,
    required String groupId,
    required Uint8List groupSecretKeyBytes,
    required Uint8List msgIdBytes,
    required Uint8List aad,
  }) async {
    final me = _localIdentity;
    if (me == null) {
      throw StateError('Local identity not initialized');
    }
    final subKey = await _deriveGroupPacketKey(
      groupSecretKeyBytes: groupSecretKeyBytes,
      groupId: groupId.toLowerCase(),
      senderUserId: me.userId,
      msgIdBytes: msgIdBytes,
    );

    final nonce = _aead.newNonce();
    final box = await _aead.encrypt(
      utf8.encode(plaintext),
      secretKey: subKey,
      nonce: nonce,
      aad: aad,
    );

    return EncryptedPayload(
      nonce: Uint8List.fromList(box.nonce),
      mac: Uint8List.fromList(box.mac.bytes),
      ciphertext: Uint8List.fromList(box.cipherText),
    );
  }

  /// Authenticates and decrypts an incoming Offline Group Room packet.
  Future<String> decryptFromGroup({
    required EncryptedPayload payload,
    required String groupId,
    required String senderUserId,
    required Uint8List groupSecretKeyBytes,
    required Uint8List msgIdBytes,
    required Uint8List aad,
  }) async {
    final subKey = await _deriveGroupPacketKey(
      groupSecretKeyBytes: groupSecretKeyBytes,
      groupId: groupId.toLowerCase(),
      senderUserId: senderUserId.toLowerCase(),
      msgIdBytes: msgIdBytes,
    );

    final box = SecretBox(
      payload.ciphertext,
      nonce: payload.nonce,
      mac: Mac(payload.mac),
    );
    final clearBytes = await _aead.decrypt(
      box,
      secretKey: subKey,
      aad: aad,
    );
    return utf8.decode(clearBytes);
  }

  Future<SecretKey> _deriveGroupPacketKey({
    required Uint8List groupSecretKeyBytes,
    required String groupId,
    required String senderUserId,
    required Uint8List msgIdBytes,
  }) async {
    if (groupSecretKeyBytes.length != 32) {
      throw ArgumentError('Group secret key must be 32 bytes');
    }
    return _hkdf.deriveKey(
      secretKey: SecretKey(groupSecretKeyBytes),
      nonce: msgIdBytes,
      info: utf8.encode('drimlink-group-v1:$groupId:$senderUserId'),
    );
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

    final ids = [senderUserId, recipientUserId]..sort();
    final saltBytes = Uint8List(16)
      ..setRange(0, 8, ByteCodec.fromHex(ids[0]))
      ..setRange(8, 16, ByteCodec.fromHex(ids[1]));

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

/// Public half of a friend's rotating key.
class PeerPrekey {
  final String id;
  final Uint8List publicKey;
  final int createdAtMs;

  const PeerPrekey({
    required this.id,
    required this.publicKey,
    required this.createdAtMs,
  });

  Map<String, dynamic> toControl() => {
        'pi': id,
        'pk': ByteCodec.toBase64UrlNoPad(publicKey),
        'pt': createdAtMs,
      };

  static PeerPrekey? fromControl(Map<String, dynamic> map) {
    try {
      final id = map['pi'] as String;
      final key = ByteCodec.fromBase64Url(map['pk'] as String);
      if (ByteCodec.fromHex(id).length != 8 || key.length != 32) return null;
      return PeerPrekey(id: id, publicKey: key, createdAtMs: map['pt'] as int);
    } catch (_) {
      return null;
    }
  }
}

/// The message was sealed to a rotating key this device has erased or never had.
class PrekeyMissingException implements Exception {
  const PrekeyMissingException();
}
