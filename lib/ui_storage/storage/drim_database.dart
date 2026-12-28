import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../identity_crypto/identity_models.dart';
import 'models.dart';

/// Local SQLite storage v9: paired friends + avatars + frames + pin + mutual QR + block list,
/// E2EE groups + members + pin, rich media (image/voice) messages, emoji reactions, outbox queue,
/// Data Mule custody buffer, read receipts, and replies (100% Offline).
class DrimDatabase {
  static const _dbName = 'drimlink_offline_v1.db';
  static const _dbVersion = 10;

  Database? _db;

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
            status TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE INDEX idx_messages_peer_time
          ON messages (peer_user_id, created_at ASC)
        ''');

        await _createPrefsTable(db);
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
        is_pinned INTEGER NOT NULL DEFAULT 0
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
    });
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
        (
          SELECT CASE
            WHEN m.status = 'recalled' THEN 'ยกเลิกข้อความแล้ว'
            WHEN m.msg_kind = 'image' THEN CASE WHEN m.body != '' THEN '[รูปภาพ] ' || m.body ELSE '[รูปภาพ]' END
            WHEN m.msg_kind = 'voice' THEN '[ข้อความเสียง]'
            WHEN m.msg_kind = 'pin' THEN '[หมุดนัดพบ] ' || COALESCE(m.spot_label, 'จุดนัดพบ')
            WHEN m.msg_kind = 'sos' THEN '[SOS] ' || COALESCE(m.spot_label, 'แจ้งฉุกเฉิน')
            ELSE m.body
          END
          FROM messages m
          WHERE m.peer_user_id = p.user_id AND m.is_group = 0
            AND m.msg_kind NOT IN ('unsend', 'groupHello', 'profile', 'readReceipt', 'reaction', 'groupRename')
          ORDER BY m.created_at DESC
          LIMIT 1
        ) AS last_body,
        (
          SELECT m.created_at
          FROM messages m
          WHERE m.peer_user_id = p.user_id AND m.is_group = 0
            AND m.msg_kind NOT IN ('unsend', 'groupHello', 'profile', 'readReceipt', 'reaction', 'groupRename')
          ORDER BY m.created_at DESC
          LIMIT 1
        ) AS last_time
      FROM peers p
      $whereClause
      ORDER BY p.is_pinned DESC, COALESCE(last_time, p.added_at) DESC
    ''');

    return rows.map((r) {
      final pubBytes = _asBytes(r['public_key'])!;
      final avatar = _asBytes(r['avatar_bytes']);
      final lastTimeMs = r['last_time'] as int?;
      return PeerContact(
        userId: r['user_id'] as String,
        nickname: r['nickname'] as String,
        publicKeyBytes: pubBytes,
        avatarBytes: avatar,
        addedAt: DateTime.fromMillisecondsSinceEpoch(r['added_at'] as int),
        unreadCount: (r['unread_count'] as int?) ?? 0,
        lastMessagePreview: r['last_body'] as String?,
        lastMessageAt: lastTimeMs != null
            ? DateTime.fromMillisecondsSinceEpoch(lastTimeMs)
            : null,
        isMutual: ((r['is_mutual'] as int?) ?? 0) == 1,
        isBlocked: ((r['is_blocked'] as int?) ?? 0) == 1,
        isPinned: ((r['is_pinned'] as int?) ?? 0) == 1,
        avatarFrameId: r['avatar_frame'] as String?,
      );
    }).toList();
  }

  // MARK: - Offline E2EE Groups

  Future<void> upsertGroup({
    required String groupId,
    required String name,
    required Uint8List secretKeyBytes,
    String? creatorId,
  }) async {
    final db = _requireDb;
    final cleanId = groupId.toLowerCase();
    final existing = await db.query(
      'groups',
      columns: ['created_at', 'unread_count', 'creator_id', 'is_pinned'],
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

    await db.insert(
      'groups',
      {
        'group_id': cleanId,
        'name': name.trim(),
        'secret_key': secretKeyBytes,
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
    return _asBytes(rows.first['secret_key']);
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
        (
          SELECT CASE
            WHEN m.msg_kind = 'system' THEN m.body
            WHEN m.status = 'recalled' THEN COALESCE(m.sender_name || ': ', '') || 'ยกเลิกข้อความแล้ว'
            ELSE COALESCE(m.sender_name || ': ', '') || CASE
              WHEN m.msg_kind = 'image' THEN '[รูปภาพ]'
              WHEN m.msg_kind = 'voice' THEN '[ข้อความเสียง]'
              WHEN m.msg_kind = 'pin' THEN '[หมุดนัดพบ] ' || COALESCE(m.spot_label, 'จุดนัดพบ')
              WHEN m.msg_kind = 'sos' THEN '[SOS] ' || COALESCE(m.spot_label, 'แจ้งฉุกเฉิน')
              ELSE m.body
            END
          END
          FROM messages m
          WHERE m.peer_user_id = g.group_id AND m.is_group = 1
            AND m.msg_kind NOT IN ('unsend', 'groupHello', 'profile', 'readReceipt', 'reaction', 'groupRename')
          ORDER BY m.created_at DESC
          LIMIT 1
        ) AS last_body,
        (
          SELECT m.created_at
          FROM messages m
          WHERE m.peer_user_id = g.group_id AND m.is_group = 1
            AND m.msg_kind NOT IN ('unsend', 'groupHello', 'profile', 'readReceipt', 'reaction', 'groupRename')
          ORDER BY m.created_at DESC
          LIMIT 1
        ) AS last_time
      FROM groups g
      ORDER BY g.is_pinned DESC, COALESCE(last_time, g.created_at) DESC
    ''');

    return rows.map((r) {
      final keyBytes = _asBytes(r['secret_key'])!;
      final lastTimeMs = r['last_time'] as int?;
      return GroupRoom(
        groupId: r['group_id'] as String,
        name: r['name'] as String,
        secretKeyBytes: keyBytes,
        creatorId: r['creator_id'] as String?,
        createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
        unreadCount: (r['unread_count'] as int?) ?? 0,
        lastMessagePreview: r['last_body'] as String?,
        lastMessageAt: lastTimeMs != null
            ? DateTime.fromMillisecondsSinceEpoch(lastTimeMs)
            : null,
        isPinned: ((r['is_pinned'] as int?) ?? 0) == 1,
      );
    }).toList();
  }

  Future<void> upsertGroupMember({
    required String groupId,
    required String userId,
    required String nickname,
    Uint8List? avatarBytes,
    DateTime? seenAt,
  }) async {
    final db = _requireDb;
    final gId = groupId.toLowerCase();
    final uId = userId.toLowerCase();
    final nowMs = (seenAt ?? DateTime.now()).millisecondsSinceEpoch;
    final existing = await db.query(
      'group_members',
      columns: ['joined_at', 'avatar_bytes', 'nickname'],
      where: 'group_id = ? AND user_id = ?',
      whereArgs: [gId, uId],
      limit: 1,
    );

    final joinedAt = existing.isNotEmpty
        ? (existing.first['joined_at'] as int)
        : nowMs;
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
        'joined_at': joinedAt,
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
        joinedAt: DateTime.fromMillisecondsSinceEpoch(r['joined_at'] as int),
        lastSeenAt:
            DateTime.fromMillisecondsSinceEpoch(r['last_seen_at'] as int),
      );
    }).toList();
  }

  // MARK: - Messages & Store-and-Forward Outbox

  Future<void> insertMessage(ChatMessage msg) async {
    await _requireDb.insert(
      'messages',
      {
        'msg_id': msg.msgId.toLowerCase(),
        'peer_user_id': msg.conversationId.toLowerCase(),
        'is_group': msg.isGroup ? 1 : 0,
        'is_outgoing': msg.isOutgoing ? 1 : 0,
        'msg_kind': msg.kind.name,
        'body': msg.body,
        'image_bytes': msg.imageBytes,
        'audio_bytes': msg.audioBytes,
        'audio_duration_ms': msg.audioDurationMs,
        'spot_label': msg.spotLabel,
        'sender_id': msg.senderUserId,
        'sender_name': msg.senderName,
        'reply_to_msg_id': msg.replyToMsgId,
        'reply_to_preview': msg.replyToPreview,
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
    await _requireDb.update(
      'messages',
      map,
      where: 'msg_id = ?',
      whereArgs: [cleanId],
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
    return rows.map(_rowToMessage).toList();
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
    return rows.map(_rowToMessage).toList();
  }

  /// Queued messages plus recent unacknowledged 1-to-1 `sent` messages (eligible for direct re-send).
  Future<List<ChatMessage>> getPendingOutgoingMessages({
    Duration unackedGrace = const Duration(seconds: 8),
  }) async {
    final now = DateTime.now();
    final graceCutoff = now.subtract(unackedGrace).millisecondsSinceEpoch;
    final freshCutoff =
        now.subtract(const Duration(hours: 24)).millisecondsSinceEpoch;
    final rows = await _requireDb.query(
      'messages',
      where:
          'is_outgoing = 1 AND (status = ? OR (status = ? AND is_group = 0 AND created_at < ? AND created_at > ?))',
      whereArgs: [
        ChatMessageStatus.queued.name,
        ChatMessageStatus.sent.name,
        graceCutoff,
        freshCutoff,
      ],
      orderBy: 'created_at ASC',
      limit: 40,
    );
    return rows.map(_rowToMessage).toList();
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
    return _rowToMessage(rows.first);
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
      await txn.delete('group_members', where: 'group_id = ?', whereArgs: [id]);
      await txn.delete('groups', where: 'group_id = ?', whereArgs: [id]);
    });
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
