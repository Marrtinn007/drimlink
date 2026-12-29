import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Encrypts single database values, so a copied database file shows no message text,
/// photos, voice notes or group keys. Who wrote when is not hidden.
///
/// Values written before encryption existed carry no marker and are returned as they are.
class FieldCipher {
  static const String _textMark = '\u0001e1:';
  static const List<int> _blobMark = [0x01, 0x65, 0x31, 0x3A, 0xD7, 0x4C, 0x9B, 0x02];
  static const int _nonceSize = 12;
  static const int _macSize = 16;

  static final Chacha20 _aead = Chacha20.poly1305Aead();

  final SecretKey _key;

  /// Chats are re-read on every change; this avoids decrypting the same values again.
  final LinkedHashMap<String, Object> _opened = LinkedHashMap();
  static const int _maxOpened = 1500;
  static const int _maxOpenedBytes = 24 * 1024 * 1024;
  int _openedBytes = 0;

  FieldCipher(List<int> keyBytes) : _key = SecretKey(keyBytes);

  static bool isSealedText(String value) => value.startsWith(_textMark);

  static bool isSealedBlob(Uint8List value) {
    if (value.length < _blobMark.length + _nonceSize + _macSize) return false;
    for (var i = 0; i < _blobMark.length; i++) {
      if (value[i] != _blobMark[i]) return false;
    }
    return true;
  }

  Future<Uint8List> _seal(List<int> clear, String place) async {
    final box = await _aead.encrypt(
      clear,
      secretKey: _key,
      aad: utf8.encode(place),
    );
    return box.concatenation();
  }

  Future<List<int>> _open(Uint8List sealed, String place) => _aead.decrypt(
        SecretBox.fromConcatenation(
          sealed,
          nonceLength: _nonceSize,
          macLength: _macSize,
        ),
        secretKey: _key,
        aad: utf8.encode(place),
      );

  /// [place] names the row and column, so sealed values cannot be swapped around.
  Future<String?> sealText(String? value, String place) async {
    if (value == null || value.isEmpty) return value;
    return '$_textMark${base64Encode(await _seal(utf8.encode(value), place))}';
  }

  Future<Uint8List?> sealBlob(Uint8List? value, String place) async {
    if (value == null || value.isEmpty) return value;
    return Uint8List.fromList([..._blobMark, ...await _seal(value, place)]);
  }

  /// Empty when the value was sealed with a key we do not have.
  Future<String?> openText(String? value, String place) async {
    if (value == null || !isSealedText(value)) return value;
    final cacheKey = '$place|$value';
    final known = _opened[cacheKey];
    if (known is String) return known;
    try {
      final clear = utf8.decode(
        await _open(base64Decode(value.substring(_textMark.length)), place),
      );
      _remember(cacheKey, clear, value.length + clear.length);
      return clear;
    } catch (_) {
      return '';
    }
  }

  /// Null when the value was sealed with a key we do not have.
  Future<Uint8List?> openBlob(Uint8List? value, String place) async {
    if (value == null || !isSealedBlob(value)) return value;
    // The authentication tag identifies the sealed value.
    final cacheKey =
        '$place|${base64Encode(Uint8List.sublistView(value, value.length - _macSize))}';
    final known = _opened[cacheKey];
    if (known is Uint8List) return known;
    try {
      final clear = Uint8List.fromList(
        await _open(Uint8List.sublistView(value, _blobMark.length), place),
      );
      _remember(cacheKey, clear, clear.length);
      return clear;
    } catch (_) {
      return null;
    }
  }

  void _remember(String key, Object value, int size) {
    _opened[key] = value;
    _openedBytes += size;
    if (_opened.length > _maxOpened || _openedBytes > _maxOpenedBytes) {
      _opened.clear();
      _openedBytes = 0;
    }
  }
}
