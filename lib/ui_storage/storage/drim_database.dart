import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models.dart';

/// Local SQLite storage for paired friends, X25519 public keys, message history, and finish prefs.
class DrimDatabase {
  static const _dbName = 'drimlink_offline_v1.db';
  static const _dbVersion = 2;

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
            added_at INTEGER NOT NULL,
            unread_count INTEGER NOT NULL DEFAULT 0
          )
        ''');

        await db.execute('''
          CREATE TABLE messages (
            msg_id TEXT PRIMARY KEY,
            peer_user_id TEXT NOT NULL,
            is_outgoing INTEGER NOT NULL,
            body TEXT NOT NULL,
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
      },
    );
  }

  Future<void> _createPrefsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_prefs (
        pref_key TEXT PRIMARY KEY,
        pref_val TEXT NOT NULL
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

  Future<void> upsertPeer({
    required String userId,
    required String nickname,
    required Uint8List publicKeyBytes,
  }) async {
    final db = _requireDb;
    final cleanId = userId.toLowerCase();
    final existing = await db.query(
      'peers',
      columns: ['added_at', 'unread_count'],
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

    await db.insert(
      'peers',
      {
        'user_id': cleanId,
        'nickname': nickname.trim(),
        'public_key': publicKeyBytes,
        'added_at': addedAt,
        'unread_count': unread,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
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
    final raw = rows.first['public_key'];
    if (raw is Uint8List) return raw;
    if (raw is List<int>) return Uint8List.fromList(raw);
    return null;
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
        p.added_at,
        p.unread_count,
        (
          SELECT m.body
          FROM messages m
          WHERE m.peer_user_id = p.user_id
          ORDER BY m.created_at DESC
          LIMIT 1
        ) AS last_body,
        (
          SELECT m.created_at
          FROM messages m
          WHERE m.peer_user_id = p.user_id
          ORDER BY m.created_at DESC
          LIMIT 1
        ) AS last_time
      FROM peers p
      ORDER BY COALESCE(last_time, p.added_at) DESC
    ''');

    return rows.map((r) {
      final rawKey = r['public_key'];
      final pubBytes = rawKey is Uint8List
          ? rawKey
          : Uint8List.fromList((rawKey as List).cast<int>());
      final lastTimeMs = r['last_time'] as int?;
      return PeerContact(
        userId: r['user_id'] as String,
        nickname: r['nickname'] as String,
        publicKeyBytes: pubBytes,
        addedAt: DateTime.fromMillisecondsSinceEpoch(r['added_at'] as int),
        unreadCount: (r['unread_count'] as int?) ?? 0,
        lastMessagePreview: r['last_body'] as String?,
        lastMessageAt: lastTimeMs != null
            ? DateTime.fromMillisecondsSinceEpoch(lastTimeMs)
            : null,
      );
    }).toList();
  }

  Future<void> insertMessage(ChatMessage msg) async {
    await _requireDb.insert(
      'messages',
      {
        'msg_id': msg.msgId.toLowerCase(),
        'peer_user_id': msg.peerUserId.toLowerCase(),
        'is_outgoing': msg.isOutgoing ? 1 : 0,
        'body': msg.body,
        'created_at': msg.createdAt.millisecondsSinceEpoch,
        'status': msg.status.name,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateMessageStatus(
    String msgId,
    ChatMessageStatus status,
  ) async {
    await _requireDb.update(
      'messages',
      {'status': status.name},
      where: 'msg_id = ?',
      whereArgs: [msgId.toLowerCase()],
    );
  }

  Future<List<ChatMessage>> getMessagesForPeer(String peerUserId) async {
    final rows = await _requireDb.query(
      'messages',
      where: 'peer_user_id = ?',
      whereArgs: [peerUserId.toLowerCase()],
      orderBy: 'created_at ASC',
    );
    return rows.map((r) {
      return ChatMessage(
        msgId: r['msg_id'] as String,
        peerUserId: r['peer_user_id'] as String,
        isOutgoing: (r['is_outgoing'] as int) == 1,
        body: r['body'] as String,
        createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
        status: ChatMessageStatus.fromDb(r['status'] as String),
      );
    }).toList();
  }

  Future<void> incrementUnread(String peerUserId) async {
    await _requireDb.rawUpdate(
      'UPDATE peers SET unread_count = unread_count + 1 WHERE user_id = ?',
      [peerUserId.toLowerCase()],
    );
  }

  Future<void> clearUnread(String peerUserId) async {
    await _requireDb.update(
      'peers',
      {'unread_count': 0},
      where: 'user_id = ?',
      whereArgs: [peerUserId.toLowerCase()],
    );
  }

  Future<void> deletePeerAndHistory(String peerUserId) async {
    final id = peerUserId.toLowerCase();
    await _requireDb.transaction((txn) async {
      await txn.delete('messages', where: 'peer_user_id = ?', whereArgs: [id]);
      await txn.delete('peers', where: 'user_id = ?', whereArgs: [id]);
    });
  }
}
