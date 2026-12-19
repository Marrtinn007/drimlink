import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../identity_crypto/identity_models.dart';
import 'models.dart';

/// Local SQLite storage v3: paired friends + avatars, E2EE groups, rich media messages, and outbox queue.
class DrimDatabase {
  static const _dbName = 'drimlink_offline_v1.db';
  static const _dbVersion = 3;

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
            unread_count INTEGER NOT NULL DEFAULT 0
          )
        ''');

        await _createGroupsTable(db);

        await db.execute('''
          CREATE TABLE messages (
            msg_id TEXT PRIMARY KEY,
            peer_user_id TEXT NOT NULL,
            is_group INTEGER NOT NULL DEFAULT 0,
            is_outgoing INTEGER NOT NULL,
            msg_kind TEXT NOT NULL DEFAULT 'text',
            body TEXT NOT NULL,
            image_bytes BLOB,
            spot_label TEXT,
            sender_id TEXT,
            sender_name TEXT,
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
        created_at INTEGER NOT NULL,
        unread_count INTEGER NOT NULL DEFAULT 0
      )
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
  }) async {
    final db = _requireDb;
    final cleanId = userId.toLowerCase();
    final existing = await db.query(
      'peers',
      columns: ['added_at', 'unread_count', 'avatar_bytes'],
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

    await db.insert(
      'peers',
      {
        'user_id': cleanId,
        'nickname': nickname.trim(),
        'public_key': publicKeyBytes,
        'avatar_bytes': preservedAvatar,
        'added_at': addedAt,
        'unread_count': unread,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updatePeerProfile({
    required String userId,
    String? nickname,
    Uint8List? avatarBytes,
  }) async {
    final updates = <String, Object?>{};
    if (nickname != null && nickname.trim().isNotEmpty) {
      updates['nickname'] = nickname.trim();
    }
    if (avatarBytes != null) {
      updates['avatar_bytes'] = avatarBytes;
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
    final all = await getPeersWithLatestMessage();
    final target = userId.toLowerCase();
    for (final peer in all) {
      if (peer.userId == target) return peer;
    }
    return null;
  }

  Future<List<PeerContact>> getPeersWithLatestMessage() async {
    final rows = await _requireDb.rawQuery('''
      SELECT
        p.user_id,
        p.nickname,
        p.public_key,
        p.avatar_bytes,
        p.added_at,
        p.unread_count,
        (
          SELECT CASE
            WHEN m.msg_kind = 'image' THEN CASE WHEN m.body != '' THEN '[Photo] ' || m.body ELSE '[Encrypted photo]' END
            WHEN m.msg_kind = 'pin' THEN '[Meetup] ' || COALESCE(m.spot_label, 'Stage pin')
            WHEN m.msg_kind = 'sos' THEN '[SOS] ' || COALESCE(m.spot_label, 'Emergency')
            ELSE m.body
          END
          FROM messages m
          WHERE m.peer_user_id = p.user_id AND m.is_group = 0
          ORDER BY m.created_at DESC
          LIMIT 1
        ) AS last_body,
        (
          SELECT m.created_at
          FROM messages m
          WHERE m.peer_user_id = p.user_id AND m.is_group = 0
          ORDER BY m.created_at DESC
          LIMIT 1
        ) AS last_time
      FROM peers p
      ORDER BY COALESCE(last_time, p.added_at) DESC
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
      );
    }).toList();
  }

  // MARK: - Offline E2EE Groups

  Future<void> upsertGroup({
    required String groupId,
    required String name,
    required Uint8List secretKeyBytes,
  }) async {
    final db = _requireDb;
    final cleanId = groupId.toLowerCase();
    final existing = await db.query(
      'groups',
      columns: ['created_at', 'unread_count'],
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

    await db.insert(
      'groups',
      {
        'group_id': cleanId,
        'name': name.trim(),
        'secret_key': secretKeyBytes,
        'created_at': createdAt,
        'unread_count': unread,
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
        g.created_at,
        g.unread_count,
        (
          SELECT COALESCE(m.sender_name || ': ', '') || CASE
            WHEN m.msg_kind = 'image' THEN '[Photo]'
            WHEN m.msg_kind = 'pin' THEN '[Meetup] ' || COALESCE(m.spot_label, 'Pin')
            WHEN m.msg_kind = 'sos' THEN '[SOS] ' || COALESCE(m.spot_label, 'Alert')
            ELSE m.body
          END
          FROM messages m
          WHERE m.peer_user_id = g.group_id AND m.is_group = 1
          ORDER BY m.created_at DESC
          LIMIT 1
        ) AS last_body,
        (
          SELECT m.created_at
          FROM messages m
          WHERE m.peer_user_id = g.group_id AND m.is_group = 1
          ORDER BY m.created_at DESC
          LIMIT 1
        ) AS last_time
      FROM groups g
      ORDER BY COALESCE(last_time, g.created_at) DESC
    ''');

    return rows.map((r) {
      final keyBytes = _asBytes(r['secret_key'])!;
      final lastTimeMs = r['last_time'] as int?;
      return GroupRoom(
        groupId: r['group_id'] as String,
        name: r['name'] as String,
        secretKeyBytes: keyBytes,
        createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
        unreadCount: (r['unread_count'] as int?) ?? 0,
        lastMessagePreview: r['last_body'] as String?,
        lastMessageAt: lastTimeMs != null
            ? DateTime.fromMillisecondsSinceEpoch(lastTimeMs)
            : null,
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
        'spot_label': msg.spotLabel,
        'sender_id': msg.senderUserId,
        'sender_name': msg.senderName,
        'hop_count': msg.hopCount,
        'created_at': msg.createdAt.millisecondsSinceEpoch,
        'status': msg.status.name,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateMessageStatus(
    String msgId,
    ChatMessageStatus status, {
    int? hopCount,
  }) async {
    final map = <String, Object?>{'status': status.name};
    if (hopCount != null) {
      map['hop_count'] = hopCount;
    }
    await _requireDb.update(
      'messages',
      map,
      where: 'msg_id = ?',
      whereArgs: [msgId.toLowerCase()],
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

  ChatMessage _rowToMessage(Map<String, Object?> r) {
    return ChatMessage(
      msgId: r['msg_id'] as String,
      conversationId: r['peer_user_id'] as String,
      isGroup: ((r['is_group'] as int?) ?? 0) == 1,
      isOutgoing: (r['is_outgoing'] as int) == 1,
      kind: RichMessageKind.fromWire(r['msg_kind'] as String?),
      body: r['body'] as String,
      imageBytes: _asBytes(r['image_bytes']),
      spotLabel: r['spot_label'] as String?,
      senderUserId: r['sender_id'] as String?,
      senderName: r['sender_name'] as String?,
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

  Future<void> deletePeerAndHistory(String peerUserId) async {
    final id = peerUserId.toLowerCase();
    await _requireDb.transaction((txn) async {
      await txn.delete(
        'messages',
        where: 'peer_user_id = ? AND is_group = 0',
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
      await txn.delete('groups', where: 'group_id = ?', whereArgs: [id]);
    });
  }

  Uint8List? _asBytes(Object? raw) {
    if (raw == null) return null;
    if (raw is Uint8List) return raw;
    if (raw is List<int>) return Uint8List.fromList(raw);
    if (raw is List) return Uint8List.fromList(raw.cast<int>());
    return null;
  }
}
