import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'identity_models.dart';

/// Abstract secure storage for local X25519 identity material.
abstract class KeyStorage {
  Future<LocalIdentity?> loadIdentity();
  Future<void> saveIdentity(LocalIdentity identity);
  Future<void> updateNickname(String nickname);
  Future<void> deleteIdentity();

  /// Private halves of the rotating 1-to-1 keys, as one opaque string.
  Future<String?> loadPrekeys();
  Future<void> savePrekeys(String value);
  bool get usingHardwareKeychain;
}

/// iOS Keychain / Android Keystore storage with automatic resilient fallback
/// if a free-Apple-ID Sideloadly profile lacks Keychain group entitlements (-34018).
class SecureKeyStorage implements KeyStorage {
  static const _kUserId = 'drimlink_identity_uid_v1';
  static const _kNickname = 'drimlink_identity_nick_v1';
  static const _kPubKey = 'drimlink_identity_pub_v1';
  static const _kPrivSeed = 'drimlink_identity_seed_v1';
  static const _kPrekeys = 'drimlink_prekeys_v1';
  static const _fallbackFileName = '.drimlink_keystore_v1.json';
  static const _prekeysFallbackFileName = '.drimlink_prekeys_v1.json';

  final FlutterSecureStorage _secureStorage;
  bool _usingHardwareKeychain = true;

  SecureKeyStorage({FlutterSecureStorage? secureStorage})
      : _secureStorage = secureStorage ??
            const FlutterSecureStorage(
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  @override
  bool get usingHardwareKeychain => _usingHardwareKeychain;

  @override
  Future<LocalIdentity?> loadIdentity() async {
    try {
      final uid = await _secureStorage.read(key: _kUserId);
      final nick = await _secureStorage.read(key: _kNickname);
      final pub = await _secureStorage.read(key: _kPubKey);
      final seed = await _secureStorage.read(key: _kPrivSeed);

      if (uid != null && nick != null && pub != null && seed != null) {
        _usingHardwareKeychain = true;
        return LocalIdentity(
          userId: uid,
          nickname: nick,
          publicKeyBytes: ByteCodec.fromBase64Url(pub),
          privateKeySeed: ByteCodec.fromBase64Url(seed),
        );
      }
    } catch (e) {
      debugPrint('Keychain read unavailable, checking sandbox keystore: $e');
    }

    return _loadFromSandboxFallback();
  }

  @override
  Future<void> saveIdentity(LocalIdentity identity) async {
    final pubEncoded = ByteCodec.toBase64UrlNoPad(identity.publicKeyBytes);
    final seedEncoded = ByteCodec.toBase64UrlNoPad(identity.privateKeySeed);

    try {
      await _secureStorage.write(key: _kUserId, value: identity.userId);
      await _secureStorage.write(key: _kNickname, value: identity.nickname);
      await _secureStorage.write(key: _kPubKey, value: pubEncoded);
      await _secureStorage.write(key: _kPrivSeed, value: seedEncoded);
      _usingHardwareKeychain = true;
      return;
    } catch (e) {
      debugPrint('Keychain write failed (common on free Sideloadly -34018), using protected app container: $e');
      _usingHardwareKeychain = false;
      await _saveToSandboxFallback(identity);
    }
  }

  @override
  Future<void> updateNickname(String nickname) async {
    final current = await loadIdentity();
    if (current == null) return;
    await saveIdentity(
      LocalIdentity(
        userId: current.userId,
        nickname: nickname,
        publicKeyBytes: current.publicKeyBytes,
        privateKeySeed: current.privateKeySeed,
      ),
    );
  }

  @override
  Future<String?> loadPrekeys() async {
    try {
      final value = await _secureStorage.read(key: _kPrekeys);
      if (value != null) return value;
    } catch (_) {}
    try {
      final file = await _fallbackFile(_prekeysFallbackFileName);
      return await file.exists() ? await file.readAsString() : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> savePrekeys(String value) async {
    try {
      await _secureStorage.write(key: _kPrekeys, value: value);
    } catch (_) {
      final file = await _fallbackFile(_prekeysFallbackFileName);
      await file.writeAsString(value, flush: true);
    }
  }

  @override
  Future<void> deleteIdentity() async {
    try {
      await _secureStorage.delete(key: _kPrekeys);
      await _secureStorage.delete(key: _kUserId);
      await _secureStorage.delete(key: _kNickname);
      await _secureStorage.delete(key: _kPubKey);
      await _secureStorage.delete(key: _kPrivSeed);
    } catch (_) {}
    for (final name in [_fallbackFileName, _prekeysFallbackFileName]) {
      try {
        final file = await _fallbackFile(name);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {}
    }
    _usingHardwareKeychain = true;
  }

  Future<File> _fallbackFile([String name = _fallbackFileName]) async {
    final dbDir = await getDatabasesPath();
    final dir = Directory(dbDir);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dbDir, name));
  }

  Future<void> _saveToSandboxFallback(LocalIdentity identity) async {
    final file = await _fallbackFile();
    final payload = jsonEncode({
      'uid': identity.userId,
      'nick': identity.nickname,
      'pub': ByteCodec.toBase64UrlNoPad(identity.publicKeyBytes),
      'seed': ByteCodec.toBase64UrlNoPad(identity.privateKeySeed),
    });
    await file.writeAsString(payload, flush: true);
  }

  Future<LocalIdentity?> _loadFromSandboxFallback() async {
    try {
      final file = await _fallbackFile();
      if (!await file.exists()) return null;
      final map = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final uid = map['uid'] as String?;
      final nick = map['nick'] as String?;
      final pub = map['pub'] as String?;
      final seed = map['seed'] as String?;
      if (uid == null || nick == null || pub == null || seed == null) {
        return null;
      }
      _usingHardwareKeychain = false;
      return LocalIdentity(
        userId: uid,
        nickname: nick,
        publicKeyBytes: ByteCodec.fromBase64Url(pub),
        privateKeySeed: ByteCodec.fromBase64Url(seed),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Pure in-memory key storage for fast deterministic unit tests.
class InMemoryKeyStorage implements KeyStorage {
  LocalIdentity? _stored;
  String? _prekeys;

  @override
  Future<String?> loadPrekeys() async => _prekeys;

  @override
  Future<void> savePrekeys(String value) async => _prekeys = value;

  @override
  bool get usingHardwareKeychain => true;

  @override
  Future<LocalIdentity?> loadIdentity() async => _stored;

  @override
  Future<void> saveIdentity(LocalIdentity identity) async {
    _stored = identity;
  }

  @override
  Future<void> updateNickname(String nickname) async {
    final cur = _stored;
    if (cur == null) return;
    _stored = LocalIdentity(
      userId: cur.userId,
      nickname: nickname,
      publicKeyBytes: cur.publicKeyBytes,
      privateKeySeed: cur.privateKeySeed,
    );
  }

  @override
  Future<void> deleteIdentity() async {
    _prekeys = null;
    _stored = null;
  }
}
