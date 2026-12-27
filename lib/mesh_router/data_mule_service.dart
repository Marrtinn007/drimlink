import 'dart:typed_data';

import '../ui_storage/storage/drim_database.dart';
import 'mesh_packet.dart';

/// Persisted zero-knowledge encrypted packet carried by a Data Mule device
/// until either the final recipient or another bridge node comes into BLE range.
class CustodyPacketRecord {
  final String msgId;
  final int packetType;
  final String senderId;
  final String recipientId;
  final Uint8List rawBytes;
  final int remainingCopies;
  final DateTime createdAt;
  final DateTime expiresAt;
  final DateTime? lastForwardedAt;

  const CustodyPacketRecord({
    required this.msgId,
    required this.packetType,
    required this.senderId,
    required this.recipientId,
    required this.rawBytes,
    required this.remainingCopies,
    required this.createdAt,
    required this.expiresAt,
    this.lastForwardedAt,
  });

  int get byteSize => rawBytes.length;
  bool get isGroup => packetType == MeshPacketType.groupChat;

  CustodyPacketRecord copyWith({
    int? remainingCopies,
    DateTime? lastForwardedAt,
  }) {
    return CustodyPacketRecord(
      msgId: msgId,
      packetType: packetType,
      senderId: senderId,
      recipientId: recipientId,
      rawBytes: rawBytes,
      remainingCopies: remainingCopies ?? this.remainingCopies,
      createdAt: createdAt,
      expiresAt: expiresAt,
      lastForwardedAt: lastForwardedAt ?? this.lastForwardedAt,
    );
  }
}

/// Abstract persistence layer for Data Mule custody buffer (allows pure unit testing).
abstract class CustodyStorage {
  Future<void> upsert(CustodyPacketRecord record);
  Future<List<CustodyPacketRecord>> getAll();
  Future<void> delete(String msgId);
  Future<void> updateCopies(
    String msgId,
    int remainingCopies,
    DateTime lastForwardedAt,
  );
  Future<int> pruneExpired(DateTime now);
  Future<void> clearAll();
}

/// In-memory storage backend for unit tests.
class InMemoryCustodyStorage implements CustodyStorage {
  final Map<String, CustodyPacketRecord> _items = {};

  @override
  Future<void> upsert(CustodyPacketRecord record) async {
    _items[record.msgId.toLowerCase()] = record;
  }

  @override
  Future<List<CustodyPacketRecord>> getAll() async {
    final list = _items.values.toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  @override
  Future<void> delete(String msgId) async {
    _items.remove(msgId.toLowerCase());
  }

  @override
  Future<void> updateCopies(
    String msgId,
    int remainingCopies,
    DateTime lastForwardedAt,
  ) async {
    final key = msgId.toLowerCase();
    final existing = _items[key];
    if (existing != null) {
      _items[key] = existing.copyWith(
        remainingCopies: remainingCopies,
        lastForwardedAt: lastForwardedAt,
      );
    }
  }

  @override
  Future<int> pruneExpired(DateTime now) async {
    final before = _items.length;
    _items.removeWhere((_, r) => !r.expiresAt.isAfter(now));
    return before - _items.length;
  }

  @override
  Future<void> clearAll() async {
    _items.clear();
  }
}

/// SQLite-backed custody storage wired to `DrimDatabase` v4.
class SqfliteCustodyStorage implements CustodyStorage {
  final DrimDatabase _db;

  SqfliteCustodyStorage(this._db);

  @override
  Future<void> upsert(CustodyPacketRecord record) {
    return _db.upsertCustodyPacket(
      msgId: record.msgId,
      packetType: record.packetType,
      senderId: record.senderId,
      recipientId: record.recipientId,
      rawBytes: record.rawBytes,
      remainingCopies: record.remainingCopies,
      createdAtMs: record.createdAt.millisecondsSinceEpoch,
      expiresAtMs: record.expiresAt.millisecondsSinceEpoch,
      lastForwardedAtMs: record.lastForwardedAt?.millisecondsSinceEpoch,
    );
  }

  @override
  Future<List<CustodyPacketRecord>> getAll() async {
    final rows = await _db.getAllCustodyPackets();
    return rows.map((r) {
      final raw = r['raw_bytes'];
      final Uint8List bytes;
      if (raw is Uint8List) {
        bytes = raw;
      } else if (raw is List<int>) {
        bytes = Uint8List.fromList(raw);
      } else {
        bytes = Uint8List(0);
      }
      final fwdMs = r['last_forwarded_at'] as int?;
      return CustodyPacketRecord(
        msgId: r['msg_id'] as String,
        packetType: r['packet_type'] as int,
        senderId: r['sender_id'] as String,
        recipientId: r['recipient_id'] as String,
        rawBytes: bytes,
        remainingCopies: (r['remaining_copies'] as int?) ?? 1,
        createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
        expiresAt: DateTime.fromMillisecondsSinceEpoch(r['expires_at'] as int),
        lastForwardedAt:
            fwdMs != null ? DateTime.fromMillisecondsSinceEpoch(fwdMs) : null,
      );
    }).toList();
  }

  @override
  Future<void> delete(String msgId) => _db.deleteCustodyPacket(msgId);

  @override
  Future<void> updateCopies(
    String msgId,
    int remainingCopies,
    DateTime lastForwardedAt,
  ) {
    return _db.updateCustodyPacketCopies(
      msgId,
      remainingCopies,
      lastForwardedAt.millisecondsSinceEpoch,
    );
  }

  @override
  Future<int> pruneExpired(DateTime now) {
    return _db.pruneExpiredCustodyPackets(now.millisecondsSinceEpoch);
  }

  @override
  Future<void> clearAll() => _db.clearAllCustodyPackets();
}

/// Phase 3.1 Delay-Tolerant "Data Mule" (Pocket-Carry Spray-and-Wait Custody Buffer).
///
/// Stores ONLY opaque E2EE `MeshPacket` bytes (zero-knowledge — carrier cannot read
/// message contents or view photos). Automatically caps memory and expires old packets.
class DataMuleService {
  final CustodyStorage _storage;
  final int maxPackets;
  final int maxTotalBytes;
  final Duration defaultDirectTtl;
  final Duration defaultGroupTtl;
  final int defaultSprayCopies;

  bool enabled;

  /// Tracks which peers have already received a given custody packet in this session
  /// so Spray-and-Wait never spams the same neighbor repeatedly.
  final Map<String, Set<String>> _sprayedPeersByMsgId = {};
  bool _flushing = false;
  int _cachedCount = 0;

  DataMuleService({
    required CustodyStorage storage,
    this.maxPackets = 60,
    this.maxTotalBytes = 2 * 1024 * 1024, // 2 MB strict cap
    this.defaultDirectTtl = const Duration(hours: 6),
    this.defaultGroupTtl = const Duration(hours: 2),
    this.defaultSprayCopies = 3,
    this.enabled = true,
  }) : _storage = storage;

  int get cachedCount => _cachedCount;

  Future<void> refreshCount() async {
    final all = await _storage.getAll();
    _cachedCount = all.length;
  }

  /// Stores a zero-knowledge [packet] in the pocket-carry custody buffer.
  /// Returns `true` if newly accepted, `false` if skipped (disabled, expired, duplicate, TTL=0).
  Future<bool> acceptCustody(
    MeshPacket packet, {
    DateTime? now,
    Duration? customTtl,
    Set<String>? alreadySprayedPeers,
    int? initialCopies,
  }) async {
    if (!enabled) return false;
    if (packet.ttl <= 0) return false;

    final clock = now ?? DateTime.now();
    await _storage.pruneExpired(clock);

    final encoded = packet.encode();
    if (encoded.length > maxTotalBytes) {
      return false;
    }

    final msgId = packet.msgIdHex.toLowerCase();
    final existing = await _storage.getAll();
    if (existing.any((r) => r.msgId.toLowerCase() == msgId)) {
      if (alreadySprayedPeers != null && alreadySprayedPeers.isNotEmpty) {
        final set = _sprayedPeersByMsgId.putIfAbsent(msgId, () => {});
        set.addAll(alreadySprayedPeers.map((e) => e.toLowerCase()));
      }
      _cachedCount = existing.length;
      return false;
    }

    // Evict oldest packets until both count and byte caps are respected.
    var currentBytes = existing.fold<int>(0, (sum, r) => sum + r.byteSize);
    final mutableList = List<CustodyPacketRecord>.from(existing);
    while (mutableList.isNotEmpty &&
        (mutableList.length >= maxPackets ||
            currentBytes + encoded.length > maxTotalBytes)) {
      final oldest = mutableList.removeAt(0);
      await _storage.delete(oldest.msgId);
      _sprayedPeersByMsgId.remove(oldest.msgId.toLowerCase());
      currentBytes -= oldest.byteSize;
    }

    final lifetime = customTtl ??
        (packet.packetType == MeshPacketType.groupChat
            ? defaultGroupTtl
            : defaultDirectTtl);

    final copies = (initialCopies ?? defaultSprayCopies).clamp(1, 16);
    if (alreadySprayedPeers != null && alreadySprayedPeers.isNotEmpty) {
      _sprayedPeersByMsgId[msgId] =
          alreadySprayedPeers.map((e) => e.toLowerCase()).toSet();
    }

    final record = CustodyPacketRecord(
      msgId: msgId,
      packetType: packet.packetType,
      senderId: packet.senderIdHex.toLowerCase(),
      recipientId: packet.recipientIdHex.toLowerCase(),
      rawBytes: encoded,
      remainingCopies: copies,
      createdAt: clock,
      expiresAt: clock.add(lifetime),
    );

    await _storage.upsert(record);
    _cachedCount = mutableList.length + 1;
    return true;
  }

  /// Attempts Direct Delivery or Spray-and-Wait handoff for all packets in custody
  /// when [nearbyUserIds] come into BLE range.
  ///
  /// Returns total `+1 Drim Spark` rewards earned from successful forwards/deliveries.
  Future<int> flushForNearbyPeers({
    required List<String> nearbyUserIds,
    required String myUserId,
    required Future<void> Function(String targetUserId, Uint8List bytes)
        sendDirect,
    DateTime? now,
  }) async {
    if (!enabled || _flushing) return 0;
    final cleanMe = myUserId.toLowerCase();
    final uniqueNearby = nearbyUserIds
        .map((id) => id.trim().toLowerCase())
        .where((id) => id.isNotEmpty && id != cleanMe)
        .toSet()
        .toList();
    if (uniqueNearby.isEmpty) return 0;

    _flushing = true;
    var sparkEarned = 0;
    try {
      final clock = now ?? DateTime.now();
      await _storage.pruneExpired(clock);
      final records = await _storage.getAll();
      _cachedCount = records.length;

      final liveIds = records.map((r) => r.msgId.toLowerCase()).toSet();
      _sprayedPeersByMsgId.removeWhere((k, _) => !liveIds.contains(k));

      for (final record in records) {
        final msgId = record.msgId.toLowerCase();
        final sender = record.senderId.toLowerCase();
        final recipient = record.recipientId.toLowerCase();
        final isSelfOrigin = sender == cleanMe;
        final sprayed = _sprayedPeersByMsgId.putIfAbsent(msgId, () => {});

        // Priority 1: Direct Delivery Hit for 1-to-1 packet
        if (!record.isGroup && uniqueNearby.contains(recipient)) {
          try {
            await sendDirect(recipient, record.rawBytes);
            await _storage.delete(msgId);
            _sprayedPeersByMsgId.remove(msgId);
            _cachedCount = (_cachedCount - 1).clamp(0, maxPackets);
            if (!isSelfOrigin) {
              sparkEarned++;
            }
          } catch (_) {
            // Keep in custody for next encounter
          }
          continue;
        }

        // Priority 2: Spray-and-Wait handoff to a new bridge neighbor
        if (record.isGroup ? record.remainingCopies > 0 : record.remainingCopies > 1) {
          String? chosenPeer;
          for (final peerId in uniqueNearby) {
            if (peerId == sender) continue;
            if (!record.isGroup && peerId == recipient) continue;
            if (sprayed.contains(peerId)) continue;
            chosenPeer = peerId;
            break;
          }
          if (chosenPeer == null) continue;

          try {
            await sendDirect(chosenPeer, record.rawBytes);
            sprayed.add(chosenPeer);
            final nextCopies = record.remainingCopies - 1;
            if (record.isGroup && nextCopies <= 0) {
              await _storage.delete(msgId);
              _sprayedPeersByMsgId.remove(msgId);
              _cachedCount = (_cachedCount - 1).clamp(0, maxPackets);
            } else {
              await _storage.updateCopies(msgId, nextCopies, clock);
            }
            if (!isSelfOrigin) {
              sparkEarned++;
            }
          } catch (_) {
            // Keep current copy count and retry on next encounter
          }
        }
      }
    } finally {
      _flushing = false;
    }

    return sparkEarned;
  }

  /// Removes a specific packet from custody (e.g. acknowledged, cancelled, or cloud-bridged).
  Future<void> removeCustodyPacket(String msgId) async {
    final clean = msgId.toLowerCase();
    _sprayedPeersByMsgId.remove(clean);
    await _storage.delete(clean);
    await refreshCount();
  }

  /// Returns custody packets older than [minAge] so a carrier with temporary internet
  /// can bridge zero-knowledge ciphertexts to the Cloud Relay endpoint.
  Future<List<CustodyPacketRecord>> getStalePacketsForCloudBridge({
    required Duration minAge,
    DateTime? now,
  }) async {
    if (!enabled) return const [];
    final clock = now ?? DateTime.now();
    await _storage.pruneExpired(clock);
    final all = await _storage.getAll();
    _cachedCount = all.length;
    return all
        .where((r) => clock.difference(r.createdAt) >= minAge)
        .toList();
  }

  Future<List<CustodyPacketRecord>> getAllPackets() => _storage.getAll();

  Future<void> clearAll() async {
    _sprayedPeersByMsgId.clear();
    await _storage.clearAll();
    _cachedCount = 0;
  }
}
