import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';

import 'identity_models.dart';

/// Snapshot of user identity, paired friends, E2EE groups, Spark balance, and unlocked cosmetics
/// packaged inside a passphrase-encrypted offline `.drim` backup.
class DrimBackupPayload {
  final LocalIdentity identity;
  final Uint8List? localAvatarBytes;
  final List<DrimBackupPeer> peers;
  final List<DrimBackupGroup> groups;
  final int sparkBalance;
  final int relayedCount;
  final String finishId;
  final String qrStyleId;
  final String avatarFrameId;
  final String bubbleStyleId;
  final String wallpaperId;
  final bool wallpaperBlur;
  final double wallpaperDim;
  final String statusText;
  final Map<String, Map<String, dynamic>> chatStyles;
  final List<String> unlockedItemIds;

  const DrimBackupPayload({
    required this.identity,
    this.localAvatarBytes,
    required this.peers,
    required this.groups,
    required this.sparkBalance,
    required this.relayedCount,
    required this.finishId,
    required this.qrStyleId,
    required this.avatarFrameId,
    this.bubbleStyleId = 'classic',
    this.wallpaperId = 'oled_void',
    this.wallpaperBlur = false,
    this.wallpaperDim = 0.0,
    this.statusText = '',
    this.chatStyles = const {},
    required this.unlockedItemIds,
  });

  Map<String, dynamic> toJson() => {
        'v': 1,
        'id': {
          'uid': identity.userId,
          'nick': identity.nickname,
          'pk': base64Encode(identity.publicKeyBytes),
          'sk': base64Encode(identity.privateKeySeed),
          if (localAvatarBytes != null && localAvatarBytes!.isNotEmpty)
            'av': base64Encode(localAvatarBytes!),
        },
        'peers': peers.map((p) => p.toJson()).toList(),
        'groups': groups.map((g) => g.toJson()).toList(),
        'spark': sparkBalance,
        'relayed': relayedCount,
        'finish': finishId,
        'qrStyle': qrStyleId,
        'frame': avatarFrameId,
        'bubble': bubbleStyleId,
        'wallpaper': wallpaperId,
        if (wallpaperBlur) 'wallBlur': 1,
        if (wallpaperDim > 0) 'wallDim': wallpaperDim,
        if (statusText.isNotEmpty) 'status': statusText,
        if (chatStyles.isNotEmpty) 'chatStyles': chatStyles,
        'unlocked': unlockedItemIds,
      };

  static DrimBackupPayload fromJson(Map<String, dynamic> map) {
    final idMap = map['id'] as Map<String, dynamic>;
    final avRaw = idMap['av'] as String?;
    final identity = LocalIdentity(
      userId: (idMap['uid'] as String).toLowerCase(),
      nickname: (idMap['nick'] as String?) ?? 'DrimLink',
      publicKeyBytes: Uint8List.fromList(base64Decode(idMap['pk'] as String)),
      privateKeySeed: Uint8List.fromList(base64Decode(idMap['sk'] as String)),
    );

    final peersRaw = (map['peers'] as List?) ?? const [];
    final peers = peersRaw
        .whereType<Map>()
        .map((e) => DrimBackupPeer.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    final groupsRaw = (map['groups'] as List?) ?? const [];
    final groups = groupsRaw
        .whereType<Map>()
        .map((e) => DrimBackupGroup.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    final unlockedRaw = (map['unlocked'] as List?) ?? const [];
    final chatStylesRaw = map['chatStyles'];
    final parsedChatStyles = <String, Map<String, dynamic>>{};
    if (chatStylesRaw is Map) {
      for (final entry in chatStylesRaw.entries) {
        if (entry.key is String && entry.value is Map) {
          parsedChatStyles[entry.key as String] =
              Map<String, dynamic>.from(entry.value as Map)..remove('cw');
        }
      }
    }
    return DrimBackupPayload(
      identity: identity,
      localAvatarBytes:
          avRaw != null && avRaw.isNotEmpty ? Uint8List.fromList(base64Decode(avRaw)) : null,
      peers: peers,
      groups: groups,
      sparkBalance: (map['spark'] as num?)?.toInt() ?? 25,
      relayedCount: (map['relayed'] as num?)?.toInt() ?? 0,
      finishId: (map['finish'] as String?) ?? 'volt',
      qrStyleId: (map['qrStyle'] as String?) ?? 'obsidian',
      avatarFrameId: (map['frame'] as String?) ?? 'none',
      bubbleStyleId: (map['bubble'] as String?) ?? 'classic',
      wallpaperId: (map['wallpaper'] as String?) ?? 'oled_void',
      wallpaperBlur: (map['wallBlur'] as num?)?.toInt() == 1 || map['wallBlur'] == true,
      wallpaperDim: ((map['wallDim'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 0.7),
      statusText: (map['status'] as String?) ?? '',
      chatStyles: parsedChatStyles,
      unlockedItemIds: unlockedRaw.map((e) => e.toString()).toList(),
    );
  }
}

class DrimBackupPeer {
  final String userId;
  final String nickname;
  final Uint8List publicKeyBytes;
  final Uint8List? avatarBytes;
  final String? avatarFrameId;
  final bool isMutual;
  final bool isBlocked;
  final bool isPinned;

  const DrimBackupPeer({
    required this.userId,
    required this.nickname,
    required this.publicKeyBytes,
    this.avatarBytes,
    this.avatarFrameId,
    this.isMutual = false,
    this.isBlocked = false,
    this.isPinned = false,
  });

  Map<String, dynamic> toJson() => {
        'uid': userId,
        'nick': nickname,
        'pk': base64Encode(publicKeyBytes),
        if (avatarBytes != null && avatarBytes!.isNotEmpty)
          'av': base64Encode(avatarBytes!),
        if (avatarFrameId != null && avatarFrameId!.isNotEmpty)
          'af': avatarFrameId,
        if (isMutual) 'm': 1,
        if (isBlocked) 'b': 1,
        if (isPinned) 'p': 1,
      };

  static DrimBackupPeer fromJson(Map<String, dynamic> map) {
    final avRaw = map['av'] as String?;
    return DrimBackupPeer(
      userId: (map['uid'] as String).toLowerCase(),
      nickname: (map['nick'] as String?) ?? 'Friend',
      publicKeyBytes: Uint8List.fromList(base64Decode(map['pk'] as String)),
      avatarBytes: avRaw != null && avRaw.isNotEmpty
          ? Uint8List.fromList(base64Decode(avRaw))
          : null,
      avatarFrameId: map['af'] as String?,
      isMutual: (map['m'] as num?)?.toInt() == 1,
      isBlocked: (map['b'] as num?)?.toInt() == 1,
      isPinned: (map['p'] as num?)?.toInt() == 1,
    );
  }
}

class DrimBackupGroup {
  final String groupId;
  final String name;
  final Uint8List secretKeyBytes;
  final String? creatorId;
  final Uint8List? creatorSignKey;
  final int keyEpoch;
  final bool isPinned;

  const DrimBackupGroup({
    required this.groupId,
    required this.name,
    required this.secretKeyBytes,
    this.creatorId,
    this.creatorSignKey,
    this.keyEpoch = 0,
    this.isPinned = false,
  });

  Map<String, dynamic> toJson() => {
        'gid': groupId,
        'name': name,
        'sk': base64Encode(secretKeyBytes),
        if (creatorId != null && creatorId!.isNotEmpty) 'cid': creatorId,
        if (creatorSignKey != null && creatorSignKey!.length == 32)
          'csk': base64Encode(creatorSignKey!),
        if (keyEpoch > 0) 'ep': keyEpoch,
        if (isPinned) 'p': 1,
      };

  static DrimBackupGroup fromJson(Map<String, dynamic> map) {
    final cskRaw = map['csk'] as String?;
    Uint8List? parsedCsk;
    if (cskRaw != null && cskRaw.isNotEmpty) {
      final decoded = Uint8List.fromList(base64Decode(cskRaw));
      if (decoded.length == 32) parsedCsk = decoded;
    }
    return DrimBackupGroup(
      groupId: (map['gid'] as String).toLowerCase(),
      name: (map['name'] as String?) ?? 'Group',
      secretKeyBytes: Uint8List.fromList(base64Decode(map['sk'] as String)),
      creatorId: map['cid'] as String?,
      creatorSignKey: parsedCsk,
      keyEpoch: (map['ep'] as num?)?.toInt() ?? 0,
      isPinned: (map['p'] as num?)?.toInt() == 1,
    );
  }
}

/// Offline passphrase-encrypted `.drim` Backup Engine (PBKDF2-HMAC-SHA256 + ChaCha20-Poly1305 AEAD).
/// 100% local, zero cloud servers required — ideal for device migration & Sideloadly reinstalls.
class DrimBackupService {
  static const String prefix = 'DRIMBACKUP1:';
  static final Random _rng = Random.secure();
  static final Chacha20 _aead = Chacha20.poly1305Aead();
  static final Uint8List _aad = Uint8List.fromList(utf8.encode('drimlink-offline-backup-v1'));

  static Future<SecretKey> _deriveKey(String passphrase, List<int> salt, {int iterations = 60000}) {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    return pbkdf2.deriveKey(
      secretKey: SecretKey(utf8.encode(passphrase)),
      nonce: salt,
    );
  }

  /// Encrypts [payload] with [passphrase] into a portable `DRIMBACKUP1:...` string.
  static Future<String> encryptBackup({
    required DrimBackupPayload payload,
    required String passphrase,
    int iterations = 60000,
  }) async {
    final cleanPass = passphrase.trim();
    if (cleanPass.length < 4) {
      throw ArgumentError('Passphrase must be at least 4 characters');
    }

    final salt = Uint8List.fromList(List<int>.generate(16, (_) => _rng.nextInt(256)));
    final key = await _deriveKey(cleanPass, salt, iterations: iterations);
    final clear = utf8.encode(jsonEncode(payload.toJson()));
    final nonce = _aead.newNonce();

    final box = await _aead.encrypt(
      clear,
      secretKey: key,
      nonce: nonce,
      aad: _aad,
    );

    final packed = BytesBuilder(copy: false)
      ..add(salt) // 16 bytes
      ..add(box.nonce) // 12 bytes
      ..add(box.mac.bytes) // 16 bytes
      ..add(box.cipherText);
    return '$prefix${ByteCodec.toBase64UrlNoPad(packed.toBytes())}';
  }

  /// Authenticates and decrypts an offline `DRIMBACKUP1:...` string with [passphrase].
  static Future<DrimBackupPayload> decryptBackup({
    required String encoded,
    required String passphrase,
    int iterations = 60000,
  }) async {
    final trimmed = encoded.trim();
    if (!trimmed.startsWith(prefix)) {
      throw const FormatException('Not a valid DrimLink backup');
    }
    final raw = ByteCodec.fromBase64Url(trimmed.substring(prefix.length));
    if (raw.length <= 44) {
      throw const FormatException('Backup data is truncated');
    }

    final salt = raw.sublist(0, 16);
    final nonce = raw.sublist(16, 28);
    final mac = raw.sublist(28, 44);
    final cipher = raw.sublist(44);

    final key = await _deriveKey(passphrase.trim(), salt, iterations: iterations);
    try {
      final clear = await _aead.decrypt(
        SecretBox(cipher, nonce: nonce, mac: Mac(mac)),
        secretKey: key,
        aad: _aad,
      );
      final map = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
      return DrimBackupPayload.fromJson(map);
    } on SecretBoxAuthenticationError {
      throw const FormatException('Incorrect passphrase or corrupted backup');
    }
  }
}
