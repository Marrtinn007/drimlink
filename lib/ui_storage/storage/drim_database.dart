import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../identity_crypto/identity_models.dart';
import '../../identity_crypto/crypto_service.dart';
import 'field_cipher.dart';
import 'models.dart';

/// Local SQLite storage v9: paired friends + avatars + frames + pin + mutual QR + block list,
/// E2EE groups + members + pin, rich media (image/voice) messages, emoji reactions, outbox queue,
/// Data Mule custody buffer, read receipts, and replies (100% Offline).
class DrimDatabase {
  static const _dbName = 'drimlink_offline_v1.db';
  static const _dbVersion = 11;

  Database? _db;

  /// Null until [unlock]; values are then stored and read as they are.
  FieldCipher? _cipher;
  List<int>? _fieldKey;

  static const _kPrefFieldKeys = 'field_keys_v1';
  static const _kPrefFieldsSealed = 'fields_sealed_v1';
  static const _keyPlace = 'field_key';

  Future<void> initialize() async {
    if (_db != null) return;
    final dbFolder = await getDatabasesPath();
    final fullPath = p.join(dbFolder, _dbName);

    _db = await openDatabase(
      fullPath,
      version: _dbVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE peers (
            user_id TEXT PRIMARY KEY,
            nickname TEXT NOT NULL,
            public_key BLOB NOT NULL,
            avatar_bytes BLOB,
            added_at INTEGER NOT NULL,
            unread_count INTEGER NOT NULL DEFAULT 0,
            is_mutual INTEGER NOT NULL DEFAULT 0,
            is_blocked INTEGER NOT NULL DEFAULT 0,
            is_pinned INTEGER NOT NULL DEFAULT 0,
            avatar_frame TEXT
          )
        ''');

        await _createGroupsTable(db);
        await _createGroupMembersTable(db);
        await _createCustodyTable(db);
        await _createMessageReadsTable(db);
        await _createMessageReactionsTable(db);

        await db.execute('''
          CREATE TABLE messages (
            msg_id TEXT PRIMARY KEY,
            peer_user_id TEXT NOT NULL,
            is_group INTEGER NOT NULL DEFAULT 0,
            is_outgoing INTEGER NOT NULL,
            msg_kind TEXT NOT NULL DEFAULT 'text',
            body TEXT NOT NULL,
            image_bytes BLOB,
            audio_bytes BLOB,
            audio_duration_ms INTEGER,
            spot_label TEXT,
            sender_id TEXT,
            sender_name TEXT,
            reply_to_msg_id TEXT,
            reply_to_preview TEXT,
            reply_to_sender_name TEXT,
            bubble_style_id TEXT,
            hop_count INTEGER NOT NULL DEFAULT 1,
            created_at INTEGER NOT NULL,
            delivered_at INTEGER,
            status TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE INDEX idx_messages_peer_time
          ON messages (peer_user_id, created_at ASC)
        ''');

        await _createPrefsTable(db);
        await _createDeliveryAndKeyTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createPrefsTable(db);
        }
        if (oldVersion < 3) {
          await _createGroupsTable(db);
          await _tryAlter(db, 'ALTER TABLE peers ADD COLUMN avatar_bytes BLOB');
          await _tryAlter(
            db,
            'ALTER TABLE messages ADD COLUMN is_group INTEGER NOT NULL DEFAULT 0',
          );
          await _tryAlter(
            db,
            "ALTER TABLE messages ADD COLUMN msg_kind TEXT NOT NULL DEFAULT 'text'",
          );
          await _tryAlter(
            db,
            'ALTER TABLE messages ADD COLUMN image_bytes BLOB',
          );
          await _tryAlter(
            db,
            'ALTER TABLE messages ADD COLUMN spot_label TEXT',
          );
          await _tryAlter(
            db,
            'ALTER TABLE messages ADD COLUMN sender_id TEXT',
          );
          await _tryAlter(
            db,
            'ALTER TABLE messages ADD COLUMN sender_name TEXT',
          );
          await _tryAlter(
            db,
            'ALTER TABLE messages ADD COLUMN hop_count INTEGER NOT NULL DEFAULT 1',
          );
        }
        if (oldVersion < 4) {
          await _tryAlter(db, 'ALTER TABLE groups ADD COLUMN creator_id TEXT');
          await _createGroupMembersTable(db);
          await _createCustodyTable(db);
        }
        if (oldVersion < 5) {
          await _createMessageReadsTable(db);
        }
        if (oldVersion < 6) {
          await _tryAlter(
            db,
            'ALTER TABLE messages ADD COLUMN reply_to_msg_id TEXT',
          );
          await _tryAlter(
            db,
            'ALTER TABLE messages ADD COLUMN reply_to_preview TEXT',
          );
          await _tryAlter(
            db,
            'ALTER TABLE messages ADD COLUMN reply_to_sender_name TEXT',
          );
        }
        if (oldVersion < 7) {
          await _tryAlter(
            db,
            'ALTER TABLE peers ADD COLUMN is_mutual INTEGER NOT NULL DEFAULT 0',
          );
          await _tryAlter(
            db,
            'ALTER TABLE peers ADD COLUMN is_blocked INTEGER NOT NULL DEFAULT 0',
          );
          await _tryAlter(
            db,
            'ALTER TABLE messages ADD COLUMN audio_bytes BLOB',
          );
          await _tryAlter(
            db,
            'ALTER TABLE messages ADD COLUMN audio_duration_ms INTEGER',
          );
        }
        if (oldVersion < 8) {
          await db.execute('DROP TABLE IF EXISTS zk_outbox_packets');
        }
        if (oldVersion < 9) {
          await _tryAlter(
            db,
            'ALTER TABLE peers ADD COLUMN is_pinned INTEGER NOT NULL DEFAULT 0',
          );
          await _tryAlter(
            db,
            'ALTER TABLE peers ADD COLUMN avatar_frame TEXT',
          );
          await _tryAlter(
            db,
            'ALTER TABLE groups ADD COLUMN is_pinned INTEGER NOT NULL DEFAULT 0',
          );
          await _createMessageReactionsTable(db);
        }
        if (oldVersion < 10) {
          await _tryAlter(
            db,
            'ALTER TABLE messages ADD COLUMN bubble_style_id TEXT',
          );
        }
        if (oldVersion < 11) {
          await _tryAlter(
            db,
            'ALTER TABLE messages ADD COLUMN delivered_at INTEGER',
          );
          await _tryAlter(
            db,
            'ALTER TABLE groups ADD COLUMN key_epoch INTEGER NOT NULL DEFAULT 0',
          );
          await _tryAlter(
            db,
            'ALTER TABLE group_members ADD COLUMN public_key BLOB',
          );
          await _createDeliveryAndKeyTables(db);
        }
      },
    );
  }

  Future<void> _tryAlter(Database db, String sql) async {
    try {
      await db.execute(sql);
    } catch (_) {
      // Column already exists
    }
  }

  Future<void> _createDeliveryAndKeyTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS message_acks (
        conversation_id TEXT NOT NULL,
        msg_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        acked_at INTEGER NOT NULL,
        PRIMARY KEY (msg_id, user_id)
      )
    ''');
    // scope is a group id, or '*' for a key learned from a paired friend.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS signing_keys (
        scope TEXT NOT NULL,
        user_id TEXT NOT NULL,
        public_key BLOB NOT NULL,
        PRIMARY KEY (scope, user_id)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS peer_prekeys (
        user_id TEXT PRIMARY KEY,
        prekey_id TEXT NOT NULL,
        public_key BLOB NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
    // One row per person who still has to be told about a new group key.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS group_key_notices (
        group_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        msg_id TEXT NOT NULL,
        public_key BLOB NOT NULL,
        is_removed INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        PRIMARY KEY (group_id, user_id)
      )
    ''');
  }

  Future<void> _createPrefsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_prefs (
        pref_key TEXT PRIMARY KEY,
        pref_val TEXT NOT NULL
      )
    ''');
  }

  Future<void> _createGroupsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS groups (
        group_id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        secret_key BLOB NOT NULL,
        creator_id TEXT,
        created_at INTEGER NOT NULL,
        unread_count INTEGER NOT NULL DEFAULT 0,
        is_pinned INTEGER NOT NULL DEFAULT 0,
        key_epoch INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  Future<void> _createGroupMembersTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS group_members (
        group_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        nickname TEXT NOT NULL,
        avatar_bytes BLOB,
        public_key BLOB,
        joined_at INTEGER NOT NULL,
        last_seen_at INTEGER NOT NULL,
        PRIMARY KEY (group_id, user_id)
      )
    ''');
  }

  Future<void> _createCustodyTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS custody_packets (
        msg_id TEXT PRIMARY KEY,
        packet_type INTEGER NOT NULL,
        sender_id TEXT NOT NULL,
        recipient_id TEXT NOT NULL,
        raw_bytes BLOB NOT NULL,
        byte_size INTEGER NOT NULL,
        remaining_copies INTEGER NOT NULL DEFAULT 3,
        created_at INTEGER NOT NULL,
        expires_at INTEGER NOT NULL,
        last_forwarded_at INTEGER
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_custody_expires
      ON custody_packets (expires_at ASC)
    ''');
  }

  Future<void> _createMessageReadsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS message_reads (
        conversation_id TEXT NOT NULL,
        msg_id TEXT NOT NULL,
        reader_user_id TEXT NOT NULL,
        read_at INTEGER NOT NULL,
        PRIMARY KEY (msg_id, reader_user_id)
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_message_reads_conv
      ON message_reads (conversation_id)
    ''');
  }

  Future<void> _createMessageReactionsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS message_reactions (
        conversation_id TEXT NOT NULL,
        msg_id TEXT NOT NULL,
        reactor_user_id TEXT NOT NULL,
        emoji TEXT NOT NULL,
        updated_at INTEGER NOT NULL,
        PRIMARY KEY (msg_id, reactor_user_id)
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_message_reactions_conv
      ON message_reactions (conversation_id)
    ''');
  }

  Database get _requireDb {
    final d = _db;
    if (d == null) {
      throw StateError('DrimDatabase has not been initialized');
    }
    return d;
  }

  // MARK: - Encryption of stored messages

  /// Turns on encryption. The key for the data is random and kept in the database, itself
  /// encrypted with [identityKey], which lives in the phone's secure storage.
  Future<void> unlock(List<int> identityKey) async {
    if (_cipher != null) return;
    final wrapper = FieldCipher(identityKey);
    final wraps = await _wrappedKeys();
    List<int>? key;
    for (final wrap in wraps) {
      key = await wrapper.openBlob(base64Decode(wrap), _keyPlace);
      if (key != null) break;
    }
    if (key == null) {
      final random = Random.secure();
      key = List<int>.generate(32, (_) => random.nextInt(256));
      await _saveWrappedKey(key, wrapper, wraps);
    }
    _fieldKey = key;
    _cipher = FieldCipher(key);
    if (await getPref(_kPrefFieldsSealed) != '1') await _sealExistingRows();
  }

  /// Lets [identityKey] open the current data too. Call before switching identity.
  Future<void> allowIdentityKey(List<int> identityKey) async {
    final key = _fieldKey;
    if (key == null) return;
    await _saveWrappedKey(key, FieldCipher(identityKey), await _wrappedKeys());
  }

  Future<List<String>> _wrappedKeys() async {
    final raw = await getPref(_kPrefFieldKeys);
    return raw == null ? const [] : List<String>.from(jsonDecode(raw) as List);
  }

  /// Older entries stay: they open again if that identity is restored from a backup.
  Future<void> _saveWrappedKey(
    List<int> key,
    FieldCipher wrapper,
    List<String> others,
  ) async {
    final wrap = await wrapper.sealBlob(Uint8List.fromList(key), _keyPlace);
    await setPref(_kPrefFieldKeys, jsonEncode([base64Encode(wrap!), ...others]));
  }

  /// Encrypts what older app versions stored openly. Safe to interrupt and repeat.
  Future<void> _sealExistingRows() async {
    final db = _requireDb;
    final ids = await db.query('messages', columns: ['msg_id']);
    for (final row in ids) {
      final id = row['msg_id'] as String;
      final rows = await db.query(
        'messages',
        columns: ['msg_id', ..._sealedTexts, ..._sealedBlobs],
        where: 'msg_id = ?',
        whereArgs: [id],
      );
      final open = await _openMessageRow(rows.first);
      await db.update(
        'messages',
        await _sealMessageValues(id, open),
        where: 'msg_id = ?',
        whereArgs: [id],
      );
    }
    for (final g in await db.query('groups', columns: ['group_id', 'secret_key'])) {
      final id = g['group_id'] as String;
      final key = await _openGroupKey(id, g['secret_key']);
      if (key == null) continue;
      await db.update(
        'groups',
        {'secret_key': await _sealGroupKey(id, key)},
        where: 'group_id = ?',
        whereArgs: [id],
      );
    }
    // Rewrites the file, otherwise the old open values stay in its unused parts.
    try {
      await db.execute('VACUUM');
    } catch (_) {}
    await setPref(_kPrefFieldsSealed, '1');
  }

  static const _sealedTexts = ['body', 'spot_label', 'reply_to_preview'];
  static const _sealedBlobs = ['image_bytes', 'audio_bytes'];

  Future<Map<String, Object?>> _sealMessageValues(
    String msgId,
    Map<String, Object?> values,
  ) async {
    final cipher = _cipher;
    return {
      for (final c in _sealedTexts)
        c: cipher == null
            ? values[c]
            : await cipher.sealText(values[c] as String?, '$msgId.$c'),
      for (final c in _sealedBlobs)
        c: cipher == null
            ? values[c]
            : await cipher.sealBlob(_asBytes(values[c]), '$msgId.$c'),
    };
  }

  /// [row] with its message columns readable; needs `msg_id` in it.
  Future<Map<String, Object?>> _openMessageRow(Map<String, Object?> row) async {
    final cipher = _cipher;
    final id = row['msg_id'];
    if (cipher == null || id == null) return row;
    return {
      ...row,
      for (final c in _sealedTexts)
        if (row.containsKey(c))
          c: await cipher.openText(row[c] as String?, '$id.$c'),
      for (final c in _sealedBlobs)
        if (row.containsKey(c))
          c: await cipher.openBlob(_asBytes(row[c]), '$id.$c'),
    };
  }

  Future<Uint8List> _sealGroupKey(String groupId, Uint8List key) async =>
      await _cipher?.sealBlob(key, '$groupId.secret_key') ?? key;

  Future<Uint8List?> _openGroupKey(String groupId, Object? stored) async {
    final bytes = _asBytes(stored);
    final cipher = _cipher;
    return cipher == null
        ? bytes
        : cipher.openBlob(bytes, '$groupId.secret_key');
  }

  Future<List<ChatMessage>> _toMessages(List<Map<String, Object?>> rows) async =>
      [for (final r in rows) _rowToMessage(await _openMessageRow(r))];

  Future<String?> getPref(String key) async {
    final rows = await _requireDb.query(
      'app_prefs',
      columns: ['pref_val'],
      where: 'pref_key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['pref_val'] as String?;
  }

  Future<void> setPref(String key, String value) async {
    await _requireDb.insert(
      'app_prefs',
      {'pref_key': key, 'pref_val': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // MARK: - 1-to-1 Peers & Avatars

  Future<void> upsertPeer({
    required String userId,
    required String nickname,
    required Uint8List publicKeyBytes,
    Uint8List? avatarBytes,
    String? avatarFrameId,
  }) async {
    final db = _requireDb;
    final cleanId = userId.toLowerCase();
    final existing = await db.query(
      'peers',
      columns: [
        'added_at',
        'unread_count',
        'avatar_bytes',
        'is_mutual',
        'is_blocked',
        'is_pinned',
        'avatar_frame',
      ],
      where: 'user_id = ?',
      whereArgs: [cleanId],
      limit: 1,
    );

    final addedAt = existing.isNotEmpty
        ? (existing.first['added_at'] as int)
        : DateTime.now().millisecondsSinceEpoch;
    final unread = existing.isNotEmpty
        ? (existing.first['unread_count'] as int)
        : 0;
    final preservedAvatar = avatarBytes ??
        (existing.isNotEmpty ? _asBytes(existing.first['avatar_bytes']) : null);
    final isMutual = existing.isNotEmpty
        ? ((existing.first['is_mutual'] as int?) ?? 0)
        : 0;
    final isBlocked = existing.isNotEmpty
        ? ((existing.first['is_blocked'] as int?) ?? 0)
        : 0;
    final isPinned = existing.isNotEmpty
        ? ((existing.first['is_pinned'] as int?) ?? 0)
        : 0;
    final preservedFrame = avatarFrameId ??
        (existing.isNotEmpty ? existing.first['avatar_frame'] as String? : null);

    await db.insert(
      'peers',
      {
        'user_id': cleanId,
        'nickname': nickname.trim(),
        'public_key': publicKeyBytes,
        'avatar_bytes': preservedAvatar,
        'added_at': addedAt,
        'unread_count': unread,
        'is_mutual': isMutual,
        'is_blocked': isBlocked,
        'is_pinned': isPinned,
        'avatar_frame': preservedFrame,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> setPeerPinned(String userId, {required bool pinned}) async {
    await _requireDb.update(
      'peers',
      {'is_pinned': pinned ? 1 : 0},
      where: 'user_id = ?',
      whereArgs: [userId.toLowerCase()],
    );
  }

  Future<void> setGroupPinned(String groupId, {required bool pinned}) async {
    await _requireDb.update(
      'groups',
      {'is_pinned': pinned ? 1 : 0},
      where: 'group_id = ?',
      whereArgs: [groupId.toLowerCase()],
    );
  }

  Future<void> renameGroup(String groupId, String newName) async {
    final clean = newName.trim();
    if (clean.isEmpty) return;
    await _requireDb.update(
      'groups',
      {'name': clean},
      where: 'group_id = ?',
      whereArgs: [groupId.toLowerCase()],
    );
  }

  Future<void> markPeerMutual(String userId) async {
    await _requireDb.update(
      'peers',
      {'is_mutual': 1},
      where: 'user_id = ? AND is_mutual = 0',
      whereArgs: [userId.toLowerCase()],
    );
  }

  Future<void> setPeerBlocked(String userId, {required bool blocked}) async {
    await _requireDb.update(
      'peers',
      {
        'is_blocked': blocked ? 1 : 0,
        if (blocked) 'unread_count': 0,
      },
      where: 'user_id = ?',
      whereArgs: [userId.toLowerCase()],
    );
  }

  Future<bool> isPeerBlocked(String userId) async {
    final rows = await _requireDb.query(
      'peers',
      columns: ['is_blocked'],
      where: 'user_id = ?',
      whereArgs: [userId.toLowerCase()],
      limit: 1,
    );
    if (rows.isEmpty) return false;
    return ((rows.first['is_blocked'] as int?) ?? 0) == 1;
  }

  Future<List<PeerContact>> getBlockedPeers() async {
    final rows = await _requireDb.query(
      'peers',
      where: 'is_blocked = 1',
      orderBy: 'nickname ASC',
    );
    return rows.map((r) {
      return PeerContact(
        userId: r['user_id'] as String,
        nickname: r['nickname'] as String,
        publicKeyBytes: _asBytes(r['public_key'])!,
        avatarBytes: _asBytes(r['avatar_bytes']),
        addedAt: DateTime.fromMillisecondsSinceEpoch(r['added_at'] as int),
        unreadCount: (r['unread_count'] as int?) ?? 0,
        isMutual: ((r['is_mutual'] as int?) ?? 0) == 1,
        isBlocked: true,
      );
    }).toList();
  }

  Future<void> wipeAllData() async {
    await _requireDb.transaction((txn) async {
      await txn.delete('messages');
      await txn.delete('message_reads');
      await txn.delete('message_reactions');
      await txn.delete('group_members');
      await txn.delete('groups');
      await txn.delete('peers');
      await txn.delete('custody_packets');
      await txn.delete('app_prefs');
      await txn.delete('message_acks');
      await txn.delete('signing_keys');
      await txn.delete('peer_prekeys');
      await txn.delete('group_key_notices');
    });
    _cipher = null;
    _fieldKey = null;
    try {
      await _requireDb.execute('VACUUM');
    } catch (_) {}
  }

  /// Measures on-device SQLite storage broken down by photos, voice notes, and relay custody.
  Future<DrimStorageStats> getStorageStats() async {
    var dbFileBytes = 0;
    try {
      final dbFolder = await getDatabasesPath();
      final f = File(p.join(dbFolder, _dbName));
      if (await f.exists()) {
        dbFileBytes = await f.length();
      }
    } catch (_) {}

    final msgRows = await _requireDb.rawQuery('''
      SELECT
        COUNT(*) AS msg_cnt,
        COALESCE(SUM(CASE WHEN image_bytes IS NOT NULL THEN 1 ELSE 0 END), 0) AS img_cnt,
        COALESCE(SUM(CASE WHEN image_bytes IS NOT NULL THEN LENGTH(image_bytes) ELSE 0 END), 0) AS img_bytes,
        COALESCE(SUM(CASE WHEN audio_bytes IS NOT NULL THEN 1 ELSE 0 END), 0) AS aud_cnt,
        COALESCE(SUM(CASE WHEN audio_bytes IS NOT NULL THEN LENGTH(audio_bytes) ELSE 0 END), 0) AS aud_bytes
      FROM messages
    ''');

    final custody = await getCustodyStats();
    if (msgRows.isEmpty) {
      return DrimStorageStats(
        dbFileBytes: dbFileBytes,
        custodyBytes: custody.totalBytes,
        custodyCount: custody.count,
      );
    }
    final r = msgRows.first;
    return DrimStorageStats(
      dbFileBytes: dbFileBytes,
      messageCount: (r['msg_cnt'] as int?) ?? 0,
      photoCount: (r['img_cnt'] as int?) ?? 0,
      photoBytes: (r['img_bytes'] as int?) ?? 0,
      voiceCount: (r['aud_cnt'] as int?) ?? 0,
      voiceBytes: (r['aud_bytes'] as int?) ?? 0,
      custodyBytes: custody.totalBytes,
      custodyCount: custody.count,
    );
  }

  /// Deletes messages (and embedded photos/voice notes) older than [retentionDays] and compacts SQLite.
  Future<int> pruneExpiredMessages({required int retentionDays}) async {
    if (retentionDays <= 0) return 0;
    final cutoffMs = DateTime.now()
        .subtract(Duration(days: retentionDays))
        .millisecondsSinceEpoch;
    final deleted = await _requireDb.delete(
      'messages',
      where: 'created_at < ?',
      whereArgs: [cutoffMs],
    );
    await _requireDb.delete(
      'message_reads',
      where: 'read_at < ?',
      whereArgs: [cutoffMs],
    );
    if (deleted > 0) {
      try {
        await _requireDb.execute('VACUUM');
      } catch (_) {}
    }
    return deleted;
  }

  /// Removes all stored photos & voice notes while preserving friends, groups, and text chats.
  Future<int> clearAllMediaBlobs() async {
    final deleted = await _requireDb.delete(
      'messages',
      where: 'image_bytes IS NOT NULL OR audio_bytes IS NOT NULL',
    );
    if (deleted > 0) {
      try {
        await _requireDb.execute('VACUUM');
      } catch (_) {}
    }
    return deleted;
  }

  Future<void> updatePeerProfile({
    required String userId,
    String? nickname,
    Uint8List? avatarBytes,
    String? avatarFrameId,
  }) async {
    final updates = <String, Object?>{};
    if (nickname != null && nickname.trim().isNotEmpty) {
      updates['nickname'] = nickname.trim();
    }
    if (avatarBytes != null) {
      updates['avatar_bytes'] = avatarBytes;
    }
    if (avatarFrameId != null) {
      updates['avatar_frame'] = avatarFrameId;
    }
    if (updates.isEmpty) return;
    await _requireDb.update(
      'peers',
      updates,
      where: 'user_id = ?',
      whereArgs: [userId.toLowerCase()],
    );
  }

  Future<Uint8List?> getPeerPublicKey(String userId) async {
    final rows = await _requireDb.query(
      'peers',
      columns: ['public_key'],
      where: 'user_id = ?',
      whereArgs: [userId.toLowerCase()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _asBytes(rows.first['public_key']);
  }

  static const _silentKinds =
      "'unsend', 'groupHello', 'profile', 'readReceipt', 'reaction', 'groupRename'";

  /// One line for the chat list, from the columns of an opened message row.
  static String? _previewOf(Map<String, Object?> r) {
    if (r['msg_id'] == null) return null;
    final body = r['body'] as String;
    final kind = r['msg_kind'];
    if (kind == 'system') return body;
    final recalled = r['status'] == ChatMessageStatus.recalled.name;
    final sender = r['sender_name'] as String?;
    final text = switch (kind) {
      _ when recalled => 'ยกเลิกข้อความแล้ว',
      'image' when body.isNotEmpty && sender == null => '[รูปภาพ] $body',
      'image' => '[รูปภาพ]',
      'voice' => '[ข้อความเสียง]',
      'pin' => '[หมุดนัดพบ] ${r['spot_label'] ?? 'จุดนัดพบ'}',
      'sos' => '[SOS] ${r['spot_label'] ?? 'แจ้งฉุกเฉิน'}',
      _ => body,
    };
    return sender == null ? text : '$sender: $text';
  }

  Future<PeerContact?> getPeerById(String userId) async {
    final all = await getPeersWithLatestMessage(includeBlocked: true);
    final target = userId.toLowerCase();
    for (final peer in all) {
      if (peer.userId == target) return peer;
    }
    return null;
  }

  Future<List<PeerContact>> getPeersWithLatestMessage({
    bool includeBlocked = false,
  }) async {
    final whereClause = includeBlocked ? '' : 'WHERE p.is_blocked = 0';
    final rows = await _requireDb.rawQuery('''
      SELECT
        p.user_id,
        p.nickname,
        p.public_key,
        p.avatar_bytes,
        p.added_at,
        p.unread_count,
        p.is_mutual,
        p.is_blocked,
        p.is_pinned,
        p.avatar_frame,
        m.msg_id, m.status, m.msg_kind, m.body, m.spot_label,
        m.created_at AS last_time
      FROM peers p
      LEFT JOIN messages m ON m.msg_id = (
        SELECT x.msg_id FROM messages x
        WHERE x.peer_user_id = p.user_id AND x.is_group = 0
          AND x.msg_kind NOT IN ($_silentKinds)
        ORDER BY x.created_at DESC
        LIMIT 1
      )
      $whereClause
      ORDER BY p.is_pinned DESC, COALESCE(last_time, p.added_at) DESC
    ''');

    final peers = <PeerContact>[];
    for (final sealed in rows) {
      final r = await _openMessageRow(sealed);
      final pubBytes = _asBytes(r['public_key'])!;
      final avatar = _asBytes(r['avatar_bytes']);
      final lastTimeMs = r['last_time'] as int?;
      peers.add(PeerContact(
        userId: r['user_id'] as String,
        nickname: r['nickname'] as String,
        publicKeyBytes: pubBytes,
        avatarBytes: avatar,
        addedAt: DateTime.fromMillisecondsSinceEpoch(r['added_at'] as int),
        unreadCount: (r['unread_count'] as int?) ?? 0,
        lastMessagePreview: _previewOf(r),
        lastMessageAt: lastTimeMs != null
            ? DateTime.fromMillisecondsSinceEpoch(lastTimeMs)
            : null,
        isMutual: ((r['is_mutual'] as int?) ?? 0) == 1,
        isBlocked: ((r['is_blocked'] as int?) ?? 0) == 1,
        isPinned: ((r['is_pinned'] as int?) ?? 0) == 1,
        avatarFrameId: r['avatar_frame'] as String?,
      ));
    }
    return peers;
  }

  // MARK: - Offline E2EE Groups

  Future<void> upsertGroup({
    required String groupId,
    required String name,
    required Uint8List secretKeyBytes,
    String? creatorId,
    int keyEpoch = 0,
  }) async {
    final db = _requireDb;
    final cleanId = groupId.toLowerCase();
    final existing = await db.query(
      'groups',
      columns: [
        'created_at',
        'unread_count',
        'creator_id',
        'is_pinned',
        'key_epoch',
        'secret_key',
      ],
      where: 'group_id = ?',
      whereArgs: [cleanId],
      limit: 1,
    );

    final createdAt = existing.isNotEmpty
        ? (existing.first['created_at'] as int)
        : DateTime.now().millisecondsSinceEpoch;
    final unread = existing.isNotEmpty
        ? (existing.first['unread_count'] as int)
        : 0;
    final preservedCreator = (creatorId != null && creatorId.isNotEmpty)
        ? creatorId.toLowerCase()
        : (existing.isNotEmpty ? existing.first['creator_id'] as String? : null);
    final isPinned = existing.isNotEmpty
        ? ((existing.first['is_pinned'] as int?) ?? 0)
        : 0;

    // An old pass scanned again must not bring back a replaced key.
    final knownEpoch = existing.isNotEmpty
        ? ((existing.first['key_epoch'] as int?) ?? 0)
        : 0;
    final keepKnownKey = knownEpoch > keyEpoch;

    await db.insert(
      'groups',
      {
        'group_id': cleanId,
        'name': name.trim(),
        'secret_key':
            keepKnownKey
                ? existing.first['secret_key']
                : await _sealGroupKey(cleanId, secretKeyBytes),
        'key_epoch': keepKnownKey ? knownEpoch : keyEpoch,
        'creator_id': preservedCreator,
        'created_at': createdAt,
        'unread_count': unread,
        'is_pinned': isPinned,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Uint8List?> getGroupSecretKey(String groupId) async {
    final rows = await _requireDb.query(
      'groups',
      columns: ['secret_key'],
      where: 'group_id = ?',
      whereArgs: [groupId.toLowerCase()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _openGroupKey(groupId.toLowerCase(), rows.first['secret_key']);
  }

  Future<GroupRoom?> getGroupById(String groupId) async {
    final all = await getGroupsWithLatestMessage();
    final target = groupId.toLowerCase();
    for (final g in all) {
      if (g.groupId == target) return g;
    }
    return null;
  }

  Future<List<GroupRoom>> getGroupsWithLatestMessage() async {
    final rows = await _requireDb.rawQuery('''
      SELECT
        g.group_id,
        g.name,
        g.secret_key,
        g.creator_id,
        g.created_at,
        g.unread_count,
        g.is_pinned,
        g.key_epoch,
        (
          SELECT k.public_key FROM signing_keys k
          WHERE k.user_id = g.creator_id AND k.scope IN ('*', g.group_id)
          ORDER BY k.scope = '*' DESC
          LIMIT 1
        ) AS creator_sign_key,
        m.msg_id, m.status, m.msg_kind, m.body, m.spot_label, m.sender_name,
        m.created_at AS last_time
      FROM groups g
      LEFT JOIN messages m ON m.msg_id = (
        SELECT x.msg_id FROM messages x
        WHERE x.peer_user_id = g.group_id AND x.is_group = 1
          AND x.msg_kind NOT IN ($_silentKinds)
        ORDER BY x.created_at DESC
        LIMIT 1
      )
      ORDER BY g.is_pinned DESC, COALESCE(last_time, g.created_at) DESC
    ''');

    final groups = <GroupRoom>[];
    for (final sealed in rows) {
      final r = await _openMessageRow(sealed);
      final keyBytes =
          await _openGroupKey(r['group_id'] as String, r['secret_key']);
      if (keyBytes == null) continue;
      final lastTimeMs = r['last_time'] as int?;
      groups.add(GroupRoom(
        groupId: r['group_id'] as String,
        name: r['name'] as String,
        secretKeyBytes: keyBytes,
        creatorId: r['creator_id'] as String?,
        creatorSignKey: _asBytes(r['creator_sign_key']),
        keyEpoch: (r['key_epoch'] as int?) ?? 0,
        createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
        unreadCount: (r['unread_count'] as int?) ?? 0,
        lastMessagePreview: _previewOf(r),
        lastMessageAt: lastTimeMs != null
            ? DateTime.fromMillisecondsSinceEpoch(lastTimeMs)
            : null,
        isPinned: ((r['is_pinned'] as int?) ?? 0) == 1,
      ));
    }
    return groups;
  }

  Future<void> upsertGroupMember({
    required String groupId,
    required String userId,
    required String nickname,
    Uint8List? avatarBytes,
    Uint8List? publicKeyBytes,
    DateTime? joinedAt,
    DateTime? seenAt,
  }) async {
    final db = _requireDb;
    final gId = groupId.toLowerCase();
    final uId = userId.toLowerCase();
    final nowMs = (seenAt ?? DateTime.now()).millisecondsSinceEpoch;
    final existing = await db.query(
      'group_members',
      columns: ['joined_at', 'avatar_bytes', 'nickname', 'public_key'],
      where: 'group_id = ? AND user_id = ?',
      whereArgs: [gId, uId],
      limit: 1,
    );

    // We may hear of someone long after they joined; keep the earliest known time.
    final knownJoinMs = existing.isNotEmpty
        ? (existing.first['joined_at'] as int)
        : nowMs;
    final claimedJoinMs = joinedAt?.millisecondsSinceEpoch ?? knownJoinMs;
    final joinedAtMs =
        claimedJoinMs < knownJoinMs ? claimedJoinMs : knownJoinMs;
    final resolvedName = nickname.trim().isNotEmpty
        ? nickname.trim()
        : (existing.isNotEmpty
            ? (existing.first['nickname'] as String)
            : '#${uId.substring(0, 6).toUpperCase()}');
    final preservedAvatar = avatarBytes ??
        (existing.isNotEmpty ? _asBytes(existing.first['avatar_bytes']) : null);

    await db.insert(
      'group_members',
      {
        'group_id': gId,
        'user_id': uId,
        'nickname': resolvedName,
        'avatar_bytes': preservedAvatar,
        'public_key': publicKeyBytes ??
            (existing.isNotEmpty ? _asBytes(existing.first['public_key']) : null),
        'joined_at': joinedAtMs,
        'last_seen_at': nowMs,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<GroupMember>> getGroupMembers(String groupId) async {
    final rows = await _requireDb.query(
      'group_members',
      where: 'group_id = ?',
      whereArgs: [groupId.toLowerCase()],
      orderBy: 'joined_at ASC',
    );
    return rows.map((r) {
      return GroupMember(
        groupId: r['group_id'] as String,
        userId: r['user_id'] as String,
        nickname: r['nickname'] as String,
        avatarBytes: _asBytes(r['avatar_bytes']),
        publicKeyBytes: _asBytes(r['public_key']),
        joinedAt: DateTime.fromMillisecondsSinceEpoch(r['joined_at'] as int),
        lastSeenAt:
            DateTime.fromMillisecondsSinceEpoch(r['last_seen_at'] as int),
      );
    }).toList();
  }

  // MARK: - Messages & Store-and-Forward Outbox

  Future<void> insertMessage(ChatMessage msg) async {
    final msgId = msg.msgId.toLowerCase();
    final content = await _sealMessageValues(msgId, {
      'body': msg.body,
      'image_bytes': msg.imageBytes,
      'audio_bytes': msg.audioBytes,
      'spot_label': msg.spotLabel,
      'reply_to_preview': msg.replyToPreview,
    });
    await _requireDb.insert(
      'messages',
      {
        ...content,
        'msg_id': msgId,
        'peer_user_id': msg.conversationId.toLowerCase(),
        'is_group': msg.isGroup ? 1 : 0,
        'is_outgoing': msg.isOutgoing ? 1 : 0,
        'msg_kind': msg.kind.name,
        'audio_duration_ms': msg.audioDurationMs,
        'sender_id': msg.senderUserId,
        'sender_name': msg.senderName,
        'reply_to_msg_id': msg.replyToMsgId,
        'reply_to_sender_name': msg.replyToSenderName,
        'bubble_style_id': msg.bubbleStyleId,
        'hop_count': msg.hopCount,
        'created_at': msg.createdAt.millisecondsSinceEpoch,
        'status': msg.status.name,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static int _statusRank(ChatMessageStatus status) {
    switch (status) {
      case ChatMessageStatus.failed:
      case ChatMessageStatus.queued:
      case ChatMessageStatus.sending:
        return 1;
      case ChatMessageStatus.sent:
        return 2;
      case ChatMessageStatus.delivered:
        return 3;
      case ChatMessageStatus.read:
        return 4;
      case ChatMessageStatus.recalled:
        return 5;
    }
  }

  Future<void> updateMessageStatus(
    String msgId,
    ChatMessageStatus status, {
    int? hopCount,
  }) async {
    final cleanId = msgId.toLowerCase();
    // Enforce monotonic status progression: never downgrade delivered/read/recalled
    // back to sent/queued/sending due to async BLE ACK or retry races.
    final existing = await _requireDb.query(
      'messages',
      columns: ['status'],
      where: 'msg_id = ?',
      whereArgs: [cleanId],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      final current = ChatMessageStatus.fromDb(existing.first['status'] as String);
      if (_statusRank(current) >= 3 && _statusRank(status) < _statusRank(current)) {
        return;
      }
      if (current == ChatMessageStatus.recalled) {
        return;
      }
    }

    final map = <String, Object?>{'status': status.name};
    if (hopCount != null) {
      map['hop_count'] = hopCount;
    }
    if (status == ChatMessageStatus.delivered) {
      await _markDeliveredNow('msg_id = ?', [cleanId]);
    }
    await _requireDb.update(
      'messages',
      map,
      where: 'msg_id = ?',
      whereArgs: [cleanId],
    );
  }

  Future<void> _markDeliveredNow(String where, List<Object?> args) async {
    await _requireDb.update(
      'messages',
      {'delivered_at': DateTime.now().millisecondsSinceEpoch},
      where: 'delivered_at IS NULL AND is_outgoing = 1 AND ($where)',
      whereArgs: args,
    );
  }

  Future<List<ChatMessage>> getMessagesForConversation(
    String conversationId, {
    required bool isGroup,
  }) async {
    final rows = await _requireDb.query(
      'messages',
      where: 'peer_user_id = ? AND is_group = ?',
      whereArgs: [conversationId.toLowerCase(), isGroup ? 1 : 0],
      orderBy: 'created_at ASC',
    );
    return DrimMessageOrdering.sortConversationMessages(await _toMessages(rows));
  }

  /// Aligns an outgoing message's timestamp to the queue tail when it finishes
  /// transmitting or gets confirmed delivered AFTER newer settled messages
  /// already arrived, so it stays in true delivery order instead of jumping
  /// back above earlier replies.
  Future<void> alignMessageToQueueTailIfOvertaken(
    String msgId,
    String conversationId, {
    required bool isGroup,
    bool enforceAgeWindow = false,
  }) async {
    final cleanId = msgId.toLowerCase();
    final cleanConv = conversationId.toLowerCase();
    final rows = await _requireDb.query(
      'messages',
      columns: ['created_at', 'is_outgoing', 'status'],
      where: 'msg_id = ?',
      whereArgs: [cleanId],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final row = rows.first;
    if ((row['is_outgoing'] as int? ?? 0) != 1) return;
    final status = ChatMessageStatus.fromDb(row['status'] as String);
    if (status == ChatMessageStatus.recalled) return;

    final msgCreatedAt = row['created_at'] as int? ?? 0;
    final settledFilter = isGroup
        ? "is_outgoing = 0 OR status IN ('sent', 'delivered', 'read')"
        : "is_outgoing = 0 OR status IN ('delivered', 'read')";
    final maxRows = await _requireDb.rawQuery(
      'SELECT MAX(created_at) AS max_ts FROM messages '
      'WHERE peer_user_id = ? AND is_group = ? AND msg_id != ? '
      'AND ($settledFilter)',
      [cleanConv, isGroup ? 1 : 0, cleanId],
    );
    final maxSettledTs = maxRows.isEmpty ? null : maxRows.first['max_ts'] as int?;
    if (maxSettledTs == null || maxSettledTs < msgCreatedAt) return;

    if (enforceAgeWindow &&
        (maxSettledTs - msgCreatedAt) >
            DrimMessageOrdering.activeDeliveryWindow.inMilliseconds) {
      return;
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final alignedMs = nowMs > maxSettledTs ? nowMs : (maxSettledTs + 1);
    await _requireDb.update(
      'messages',
      {'created_at': alignedMs},
      where: 'msg_id = ?',
      whereArgs: [cleanId],
    );
  }

  /// Returns all queued outgoing messages waiting for BLE mesh range (Store-and-Forward).
  Future<List<ChatMessage>> getQueuedOutgoingMessages() async {
    final rows = await _requireDb.query(
      'messages',
      where: 'is_outgoing = 1 AND status = ?',
      whereArgs: [ChatMessageStatus.queued.name],
      orderBy: 'created_at ASC',
      limit: 25,
    );
    return _toMessages(rows);
  }

  /// Queued messages plus recent ones nobody (or not every group member) has confirmed.
  /// Holds no photos or audio, so it is cheap to poll; SOS comes first.
  Future<List<PendingMessage>> getPendingOutgoing({
    Duration unackedGrace = const Duration(seconds: 8),
  }) async {
    final now = DateTime.now();
    final rows = await _requireDb.query(
      'messages',
      columns: [
        'msg_id',
        'peer_user_id',
        'is_group',
        'msg_kind',
        'status',
        'created_at',
      ],
      where: 'is_outgoing = 1 AND (status = ? OR '
          '(status = ? AND created_at < ? AND created_at > ?))',
      whereArgs: [
        ChatMessageStatus.queued.name,
        ChatMessageStatus.sent.name,
        now.subtract(unackedGrace).millisecondsSinceEpoch,
        now.subtract(const Duration(hours: 24)).millisecondsSinceEpoch,
      ],
      orderBy: "msg_kind = 'sos' DESC, created_at ASC",
    );
    return [
      for (final r in rows)
        PendingMessage(
          msgId: r['msg_id'] as String,
          conversationId: r['peer_user_id'] as String,
          isGroup: r['is_group'] == 1,
          isSos: r['msg_kind'] == RichMessageKind.sos.name,
          status: ChatMessageStatus.fromDb(r['status'] as String),
          createdAt:
              DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
        ),
    ];
  }

  /// Messages left in `sending` after the app was killed mid-transfer go back to the outbox.
  Future<int> requeueStaleSendingMessages() async {
    return _requireDb.update(
      'messages',
      {'status': ChatMessageStatus.queued.name},
      where: 'is_outgoing = 1 AND status = ?',
      whereArgs: [ChatMessageStatus.sending.name],
    );
  }

  ChatMessage _rowToMessage(Map<String, Object?> r) {
    return ChatMessage(
      msgId: r['msg_id'] as String,
      conversationId: r['peer_user_id'] as String,
      isGroup: ((r['is_group'] as int?) ?? 0) == 1,
      isOutgoing: (r['is_outgoing'] as int) == 1,
      kind: RichMessageKind.fromWire(r['msg_kind'] as String?),
      body: r['body'] as String,
      imageBytes: _asBytes(r['image_bytes']),
      audioBytes: _asBytes(r['audio_bytes']),
      audioDurationMs: r['audio_duration_ms'] as int?,
      spotLabel: r['spot_label'] as String?,
      senderUserId: r['sender_id'] as String?,
      senderName: r['sender_name'] as String?,
      replyToMsgId: r['reply_to_msg_id'] as String?,
      replyToPreview: r['reply_to_preview'] as String?,
      replyToSenderName: r['reply_to_sender_name'] as String?,
      bubbleStyleId: r['bubble_style_id'] as String?,
      hopCount: (r['hop_count'] as int?) ?? 1,
      createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
      status: ChatMessageStatus.fromDb(r['status'] as String),
    );
  }

  Future<void> incrementUnread(String id, {required bool isGroup}) async {
    if (isGroup) {
      await _requireDb.rawUpdate(
        'UPDATE groups SET unread_count = unread_count + 1 WHERE group_id = ?',
        [id.toLowerCase()],
      );
    } else {
      await _requireDb.rawUpdate(
        'UPDATE peers SET unread_count = unread_count + 1 WHERE user_id = ?',
        [id.toLowerCase()],
      );
    }
  }

  Future<void> clearUnread(String id, {required bool isGroup}) async {
    if (isGroup) {
      await _requireDb.update(
        'groups',
        {'unread_count': 0},
        where: 'group_id = ?',
        whereArgs: [id.toLowerCase()],
      );
    } else {
      await _requireDb.update(
        'peers',
        {'unread_count': 0},
        where: 'user_id = ?',
        whereArgs: [id.toLowerCase()],
      );
    }
  }

  Future<ChatMessage?> getMessageById(String msgId) async {
    final rows = await _requireDb.query(
      'messages',
      where: 'msg_id = ?',
      whereArgs: [msgId.toLowerCase()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return (await _toMessages(rows)).first;
  }

  Future<void> deleteMessage(String msgId) async {
    await _requireDb.delete(
      'messages',
      where: 'msg_id = ?',
      whereArgs: [msgId.toLowerCase()],
    );
  }

  Future<void> markMessageRecalled(String msgId) async {
    await _requireDb.update(
      'messages',
      {
        'status': ChatMessageStatus.recalled.name,
        'body': '',
        'image_bytes': null,
        'audio_bytes': null,
        'audio_duration_ms': null,
      },
      where: 'msg_id = ?',
      whereArgs: [msgId.toLowerCase()],
    );
  }

  Future<void> deletePeerAndHistory(String peerUserId) async {
    final id = peerUserId.toLowerCase();
    await _requireDb.transaction((txn) async {
      await txn.delete(
        'messages',
        where: 'peer_user_id = ? AND is_group = 0',
        whereArgs: [id],
      );
      await txn.delete(
        'message_reads',
        where: 'conversation_id = ?',
        whereArgs: [id],
      );
      await txn.delete(
        'message_reactions',
        where: 'conversation_id = ?',
        whereArgs: [id],
      );
      await txn.delete(
        'message_acks',
        where: 'conversation_id = ?',
        whereArgs: [id],
      );
      await txn.delete('peer_prekeys', where: 'user_id = ?', whereArgs: [id]);
      await txn.delete(
        'signing_keys',
        where: 'scope = ? AND user_id = ?',
        whereArgs: [friendScope, id],
      );
      await txn.delete('peers', where: 'user_id = ?', whereArgs: [id]);
    });
  }

  Future<void> deleteGroupAndHistory(String groupId) async {
    final id = groupId.toLowerCase();
    await _requireDb.transaction((txn) async {
      await txn.delete(
        'messages',
        where: 'peer_user_id = ? AND is_group = 1',
        whereArgs: [id],
      );
      await txn.delete(
        'message_reads',
        where: 'conversation_id = ?',
        whereArgs: [id],
      );
      await txn.delete(
        'message_reactions',
        where: 'conversation_id = ?',
        whereArgs: [id],
      );
      // The creator's row stays: without their key we could not confirm that we got the
      // news of being removed, and they would keep sending it.
      await txn.delete(
        'group_members',
        where: 'group_id = ? AND user_id IS NOT '
            '(SELECT creator_id FROM groups WHERE group_id = ?)',
        whereArgs: [id, id],
      );
      await txn.delete(
        'message_acks',
        where: 'conversation_id = ?',
        whereArgs: [id],
      );
      await txn.delete('signing_keys', where: 'scope = ?', whereArgs: [id]);
      await txn.delete(
        'group_key_notices',
        where: 'group_id = ?',
        whereArgs: [id],
      );
      await txn.delete('groups', where: 'group_id = ?', whereArgs: [id]);
    });
  }

  // MARK: - Group delivery receipts

  /// Records that [userId] holds our group message. False when it is not our message.
  Future<bool> recordGroupAck({
    required String groupId,
    required String msgId,
    required String userId,
  }) async {
    final mine = await _requireDb.query(
      'messages',
      columns: ['msg_id'],
      where:
          'msg_id = ? AND peer_user_id = ? AND is_group = 1 AND is_outgoing = 1',
      whereArgs: [msgId.toLowerCase(), groupId.toLowerCase()],
      limit: 1,
    );
    if (mine.isEmpty) return false;
    await _requireDb.insert(
      'message_acks',
      {
        'conversation_id': groupId.toLowerCase(),
        'msg_id': msgId.toLowerCase(),
        'user_id': userId.toLowerCase(),
        'acked_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    return true;
  }

  /// Message id -> members who confirmed it.
  Future<Map<String, Set<String>>> getGroupAcks(String groupId) async {
    final rows = await _requireDb.query(
      'message_acks',
      columns: ['msg_id', 'user_id'],
      where: 'conversation_id = ?',
      whereArgs: [groupId.toLowerCase()],
    );
    final out = <String, Set<String>>{};
    for (final r in rows) {
      out
          .putIfAbsent(r['msg_id'] as String, () => {})
          .add(r['user_id'] as String);
    }
    return out;
  }

  // MARK: - Signing keys, rotating friend keys & group key changes

  static const String friendScope = '*';

  /// A friend's or creator's key ([overwrite]) replaces a merely first-seen one.
  Future<void> saveSigningKey({
    required String scope,
    required String userId,
    required Uint8List publicKey,
    bool overwrite = false,
  }) async {
    await _requireDb.insert(
      'signing_keys',
      {
        'scope': scope.toLowerCase(),
        'user_id': userId.toLowerCase(),
        'public_key': publicKey,
      },
      conflictAlgorithm:
          overwrite ? ConflictAlgorithm.replace : ConflictAlgorithm.ignore,
    );
  }

  Future<Uint8List?> getSigningKey({
    required String groupId,
    required String userId,
  }) async {
    final rows = await _requireDb.query(
      'signing_keys',
      where: 'user_id = ? AND scope IN (?, ?)',
      whereArgs: [userId.toLowerCase(), friendScope, groupId.toLowerCase()],
    );
    for (final r in rows) {
      if (r['scope'] == friendScope) return _asBytes(r['public_key']);
    }
    return rows.isEmpty ? null : _asBytes(rows.first['public_key']);
  }

  Future<void> savePeerPrekey(String userId, PeerPrekey prekey) async {
    final known = await getPeerPrekey(userId);
    // A replayed old handshake must not roll the key back.
    if (known != null && known.createdAtMs >= prekey.createdAtMs) return;
    await _requireDb.insert(
      'peer_prekeys',
      {
        'user_id': userId.toLowerCase(),
        'prekey_id': prekey.id,
        'public_key': prekey.publicKey,
        'created_at': prekey.createdAtMs,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<PeerPrekey?> getPeerPrekey(String userId) async {
    final rows = await _requireDb.query(
      'peer_prekeys',
      where: 'user_id = ?',
      whereArgs: [userId.toLowerCase()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return PeerPrekey(
      id: rows.first['prekey_id'] as String,
      publicKey: _asBytes(rows.first['public_key'])!,
      createdAtMs: rows.first['created_at'] as int,
    );
  }

  /// Key of someone we only know through a shared group.
  Future<Uint8List?> getMemberPublicKey(String userId) async {
    final id = userId.toLowerCase();
    for (final table in ['group_members', 'group_key_notices']) {
      final rows = await _requireDb.query(
        table,
        columns: ['public_key'],
        where: 'user_id = ? AND public_key IS NOT NULL',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isNotEmpty) return _asBytes(rows.first['public_key']);
    }
    return null;
  }

  /// Removes [removedUserId], switches to [newKey] and queues a notice for everyone
  /// whose public key is known. [newNoticeId] makes one packet id per person.
  Future<void> removeMemberAndRotateKey({
    required String groupId,
    required String removedUserId,
    required String myUserId,
    required Uint8List newKey,
    required int epoch,
    required String Function() newNoticeId,
  }) async {
    final gid = groupId.toLowerCase();
    final removed = removedUserId.toLowerCase();
    final sealedKey = await _sealGroupKey(gid, newKey);
    await _requireDb.transaction((txn) async {
      final members = await txn.query(
        'group_members',
        columns: ['user_id', 'public_key'],
        where: 'group_id = ? AND public_key IS NOT NULL AND user_id != ?',
        whereArgs: [gid, myUserId.toLowerCase()],
      );
      for (final m in members) {
        await txn.insert(
          'group_key_notices',
          {
            'group_id': gid,
            'user_id': m['user_id'],
            'msg_id': newNoticeId(),
            'public_key': m['public_key'],
            'is_removed': m['user_id'] == removed ? 1 : 0,
            'created_at': DateTime.now().millisecondsSinceEpoch,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await txn.delete(
        'group_members',
        where: 'group_id = ? AND user_id = ?',
        whereArgs: [gid, removed],
      );
      await txn.update(
        'groups',
        {'secret_key': sealedKey, 'key_epoch': epoch},
        where: 'group_id = ?',
        whereArgs: [gid],
      );
    });
  }

  /// Applies a key change announced by the group's creator.
  Future<void> applyNewGroupKey({
    required String groupId,
    required Uint8List newKey,
    required int epoch,
    required List<String> removedUserIds,
  }) async {
    final gid = groupId.toLowerCase();
    final sealedKey = await _sealGroupKey(gid, newKey);
    await _requireDb.update(
      'groups',
      {'secret_key': sealedKey, 'key_epoch': epoch},
      where: 'group_id = ?',
      whereArgs: [gid],
    );
    for (final id in removedUserIds) {
      await _requireDb.delete(
        'group_members',
        where: 'group_id = ? AND user_id = ?',
        whereArgs: [gid, id.toLowerCase()],
      );
    }
  }

  /// Deletes the group here and queues a notice for every member whose key is known.
  Future<void> disbandGroup({
    required String groupId,
    required String myUserId,
    required String Function() newNoticeId,
  }) async {
    final gid = groupId.toLowerCase();
    final members = await _requireDb.query(
      'group_members',
      columns: ['user_id', 'public_key'],
      where: 'group_id = ? AND public_key IS NOT NULL AND user_id != ?',
      whereArgs: [gid, myUserId.toLowerCase()],
    );
    await deleteGroupAndHistory(gid);
    for (final m in members) {
      await _requireDb.insert('group_key_notices', {
        'group_id': gid,
        'user_id': m['user_id'],
        'msg_id': newNoticeId(),
        'public_key': m['public_key'],
        'is_removed': 1,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });
    }
  }

  Future<List<GroupKeyNotice>> getGroupKeyNotices() async {
    // Someone not met for a month has most likely removed the app.
    await _requireDb.delete(
      'group_key_notices',
      where: 'created_at < ?',
      whereArgs: [
        DateTime.now()
            .subtract(const Duration(days: 30))
            .millisecondsSinceEpoch,
      ],
    );
    final rows = await _requireDb.query('group_key_notices');
    return [
      for (final r in rows)
        GroupKeyNotice(
          groupId: r['group_id'] as String,
          userId: r['user_id'] as String,
          msgId: r['msg_id'] as String,
          publicKeyBytes: _asBytes(r['public_key'])!,
          isRemoved: r['is_removed'] == 1,
        ),
    ];
  }

  Future<void> deleteGroupKeyNotice({
    required String userId,
    String? msgId,
    String? groupId,
  }) async {
    await _requireDb.delete(
      'group_key_notices',
      where: 'user_id = ? AND ${msgId != null ? 'msg_id' : 'group_id'} = ?',
      whereArgs: [userId.toLowerCase(), (msgId ?? groupId!).toLowerCase()],
    );
  }

  // MARK: - Field test

  Future<FieldTestStats> getFieldTestStats(DateTime since) async {
    final rows = await _requireDb.rawQuery('''
      SELECT m.is_group, m.created_at, m.delivered_at, m.status, m.hop_count,
        (SELECT COUNT(*) FROM message_acks a WHERE a.msg_id = m.msg_id) AS acks
      FROM messages m
      WHERE m.is_outgoing = 1 AND m.created_at >= ?
        AND m.msg_kind IN ('text', 'image', 'voice', 'pin', 'sos', 'nudge')
        AND m.status != 'recalled'
    ''', [since.millisecondsSinceEpoch]);
    var delivered = 0;
    var maxHops = 0;
    final delays = <Duration>[];
    for (final r in rows) {
      final status = ChatMessageStatus.fromDb(r['status'] as String);
      final done = status == ChatMessageStatus.delivered ||
          status == ChatMessageStatus.read;
      if (!done) continue;
      delivered++;
      final hops = (r['hop_count'] as int?) ?? 1;
      if (r['is_group'] == 0 && hops > maxHops) maxHops = hops;
      final at = r['delivered_at'] as int?;
      if (at != null) {
        delays.add(Duration(milliseconds: at - (r['created_at'] as int)));
      }
    }
    delays.sort();
    return FieldTestStats(
      sent: rows.length,
      delivered: delivered,
      medianDelay: delays.isEmpty ? null : delays[delays.length ~/ 2],
      maxHops: maxHops,
    );
  }

  // MARK: - Lightweight Read Receipts

  Future<void> markPeerMessagesReadUpTo({
    required String peerUserId,
    required String upToMsgId,
  }) async {
    final db = _requireDb;
    final peerId = peerUserId.toLowerCase();
    final targetRows = await db.query(
      'messages',
      columns: ['created_at'],
      where: 'msg_id = ? AND peer_user_id = ? AND is_group = 0',
      whereArgs: [upToMsgId.toLowerCase(), peerId],
      limit: 1,
    );
    if (targetRows.isEmpty) return;
    final cutoffMs = targetRows.first['created_at'] as int;
    await _markDeliveredNow(
      "peer_user_id = ? AND is_group = 0 AND created_at <= ? AND status IN ('queued', 'sending', 'sent')",
      [peerId, cutoffMs],
    );
    await db.update(
      'messages',
      {'status': ChatMessageStatus.read.name},
      where:
          "peer_user_id = ? AND is_group = 0 AND is_outgoing = 1 AND created_at <= ? AND status IN ('queued', 'sending', 'sent', 'delivered')",
      whereArgs: [peerId, cutoffMs],
    );
  }

  Future<void> recordGroupReadReceipt({
    required String groupId,
    required String upToMsgId,
    required String readerUserId,
    required DateTime readAt,
  }) async {
    final db = _requireDb;
    final gId = groupId.toLowerCase();
    final readerId = readerUserId.toLowerCase();
    final readMs = readAt.millisecondsSinceEpoch;

    int? cutoffMs;
    final exact = await db.query(
      'messages',
      columns: ['created_at'],
      where: 'msg_id = ? AND peer_user_id = ? AND is_group = 1',
      whereArgs: [upToMsgId.toLowerCase(), gId],
      limit: 1,
    );
    if (exact.isNotEmpty) {
      cutoffMs = exact.first['created_at'] as int;
    } else {
      final latestOut = await db.query(
        'messages',
        columns: ['created_at'],
        where: 'peer_user_id = ? AND is_group = 1 AND is_outgoing = 1',
        whereArgs: [gId],
        orderBy: 'created_at DESC',
        limit: 1,
      );
      if (latestOut.isNotEmpty) {
        cutoffMs = latestOut.first['created_at'] as int;
      }
    }
    if (cutoffMs == null) return;

    final outgoingRows = await db.query(
      'messages',
      columns: ['msg_id'],
      where:
          'peer_user_id = ? AND is_group = 1 AND is_outgoing = 1 AND created_at <= ?',
      whereArgs: [gId, cutoffMs],
      orderBy: 'created_at DESC',
      limit: 25,
    );
    if (outgoingRows.isEmpty) return;

    final batch = db.batch();
    for (final r in outgoingRows) {
      final mId = (r['msg_id'] as String).toLowerCase();
      batch.insert(
        'message_reads',
        {
          'conversation_id': gId,
          'msg_id': mId,
          'reader_user_id': readerId,
          'read_at': readMs,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<Map<String, int>> getGroupReadCounts(String groupId) async {
    final rows = await _requireDb.rawQuery('''
      SELECT msg_id, COUNT(DISTINCT reader_user_id) AS cnt
      FROM message_reads
      WHERE conversation_id = ?
      GROUP BY msg_id
    ''', [groupId.toLowerCase()]);
    final out = <String, int>{};
    for (final r in rows) {
      out[(r['msg_id'] as String).toLowerCase()] = (r['cnt'] as int?) ?? 0;
    }
    return out;
  }

  // MARK: - Emoji Reactions CRUD

  Future<void> setMessageReaction({
    required String conversationId,
    required String msgId,
    required String reactorUserId,
    required String emoji,
    DateTime? updatedAt,
  }) async {
    final cleanMsg = msgId.toLowerCase();
    final cleanUser = reactorUserId.toLowerCase();
    final cleanEmoji = emoji.trim();
    if (cleanEmoji.isEmpty) {
      await _requireDb.delete(
        'message_reactions',
        where: 'msg_id = ? AND reactor_user_id = ?',
        whereArgs: [cleanMsg, cleanUser],
      );
      return;
    }
    await _requireDb.insert(
      'message_reactions',
      {
        'conversation_id': conversationId.toLowerCase(),
        'msg_id': cleanMsg,
        'reactor_user_id': cleanUser,
        'emoji': cleanEmoji,
        'updated_at': (updatedAt ?? DateTime.now()).millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, List<MessageReaction>>> getReactionsForConversation(
    String conversationId,
  ) async {
    final rows = await _requireDb.query(
      'message_reactions',
      where: 'conversation_id = ?',
      whereArgs: [conversationId.toLowerCase()],
      orderBy: 'updated_at ASC',
    );
    final out = <String, List<MessageReaction>>{};
    for (final r in rows) {
      final msgId = (r['msg_id'] as String).toLowerCase();
      final item = MessageReaction(
        msgId: msgId,
        reactorUserId: (r['reactor_user_id'] as String).toLowerCase(),
        emoji: r['emoji'] as String,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(r['updated_at'] as int),
      );
      out.putIfAbsent(msgId, () => []).add(item);
    }
    return out;
  }

  // MARK: - Data Mule Custody Buffer CRUD

  Future<void> upsertCustodyPacket({
    required String msgId,
    required int packetType,
    required String senderId,
    required String recipientId,
    required Uint8List rawBytes,
    required int remainingCopies,
    required int createdAtMs,
    required int expiresAtMs,
    int? lastForwardedAtMs,
  }) async {
    await _requireDb.insert(
      'custody_packets',
      {
        'msg_id': msgId.toLowerCase(),
        'packet_type': packetType,
        'sender_id': senderId.toLowerCase(),
        'recipient_id': recipientId.toLowerCase(),
        'raw_bytes': rawBytes,
        'byte_size': rawBytes.length,
        'remaining_copies': remainingCopies,
        'created_at': createdAtMs,
        'expires_at': expiresAtMs,
        'last_forwarded_at': lastForwardedAtMs,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, Object?>>> getAllCustodyPackets() async {
    return _requireDb.query(
      'custody_packets',
      orderBy: 'created_at ASC',
    );
  }

  Future<void> deleteCustodyPacket(String msgId) async {
    await _requireDb.delete(
      'custody_packets',
      where: 'msg_id = ?',
      whereArgs: [msgId.toLowerCase()],
    );
  }

  Future<void> updateCustodyPacketCopies(
    String msgId,
    int remainingCopies,
    int lastForwardedAtMs,
  ) async {
    await _requireDb.update(
      'custody_packets',
      {
        'remaining_copies': remainingCopies,
        'last_forwarded_at': lastForwardedAtMs,
      },
      where: 'msg_id = ?',
      whereArgs: [msgId.toLowerCase()],
    );
  }

  Future<int> pruneExpiredCustodyPackets(int nowMs) async {
    return _requireDb.delete(
      'custody_packets',
      where: 'expires_at <= ?',
      whereArgs: [nowMs],
    );
  }

  Future<void> clearAllCustodyPackets() async {
    await _requireDb.delete('custody_packets');
  }

  Future<({int count, int totalBytes})> getCustodyStats() async {
    final rows = await _requireDb.rawQuery(
      'SELECT COUNT(*) AS cnt, COALESCE(SUM(byte_size), 0) AS bytes FROM custody_packets',
    );
    if (rows.isEmpty) return (count: 0, totalBytes: 0);
    return (
      count: (rows.first['cnt'] as int?) ?? 0,
      totalBytes: (rows.first['bytes'] as int?) ?? 0,
    );
  }

  Uint8List? _asBytes(Object? raw) {
    if (raw == null) return null;
    if (raw is Uint8List) return raw;
    if (raw is List<int>) return Uint8List.fromList(raw);
    if (raw is List) return Uint8List.fromList(raw.cast<int>());
    return null;
  }
}
