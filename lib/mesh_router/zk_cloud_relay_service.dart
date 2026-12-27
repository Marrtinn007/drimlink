import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

import '../identity_crypto/identity_models.dart';
import '../ui_storage/storage/drim_database.dart';
import 'data_mule_service.dart';
import 'mesh_packet.dart';
import 'mesh_router_service.dart';

/// Wire item exchanged with a Zero-Knowledge Relay Endpoint.
/// Contains ONLY blinded SHA-256 mailbox hash and E2EE [MeshPacket] ciphertext bytes.
class ZkRelayEnvelope {
  final String msgId;
  final String mailbox;
  final bool isDirect;
  final Uint8List packetBytes;
  final int expiresAtMs;

  const ZkRelayEnvelope({
    required this.msgId,
    required this.mailbox,
    required this.isDirect,
    required this.packetBytes,
    required this.expiresAtMs,
  });

  Map<String, dynamic> toJson() => {
        'msgId': msgId.toLowerCase(),
        'mailbox': mailbox.toLowerCase(),
        'isDirect': isDirect,
        'packetB64': base64Encode(packetBytes),
        'expiresAtMs': expiresAtMs,
      };

  static ZkRelayEnvelope? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final msgId = (raw['msgId'] as String?)?.trim().toLowerCase();
    final mailbox = (raw['mailbox'] as String?)?.trim().toLowerCase();
    final b64 = (raw['packetB64'] as String?)?.trim();
    final exp = (raw['expiresAtMs'] as num?)?.toInt();
    if (msgId == null ||
        msgId.length != 16 ||
        mailbox == null ||
        mailbox.length < 32 ||
        b64 == null ||
        b64.isEmpty ||
        exp == null) {
      return null;
    }
    try {
      final bytes = Uint8List.fromList(base64Decode(b64));
      if (bytes.length <= MeshPacket.headerSize) return null;
      return ZkRelayEnvelope(
        msgId: msgId,
        mailbox: mailbox,
        isDirect: (raw['isDirect'] as bool?) ?? true,
        packetBytes: bytes,
        expiresAtMs: exp,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Persisted outgoing E2EE [MeshPacket] awaiting offline BLE delivery or delayed Cloud Fallback.
class ZkOutboxRecord {
  final String msgId;
  final int packetType;
  final String recipientId;
  final bool isGroup;
  final Uint8List rawBytes;
  final DateTime createdAt;
  final DateTime expiresAt;
  final DateTime? cloudUploadedAt;

  const ZkOutboxRecord({
    required this.msgId,
    required this.packetType,
    required this.recipientId,
    required this.isGroup,
    required this.rawBytes,
    required this.createdAt,
    required this.expiresAt,
    this.cloudUploadedAt,
  });
}

/// Abstract persistence for outgoing sealed [MeshPacket]s.
abstract class ZkOutboxStorage {
  Future<void> upsert(ZkOutboxRecord record);
  Future<List<ZkOutboxRecord>> getPendingOlderThan({
    required DateTime olderThan,
    required DateTime now,
  });
  Future<void> markUploaded(String msgId, DateTime uploadedAt);
  Future<void> delete(String msgId);
}

/// Pure in-memory outbox storage for unit tests.
class InMemoryZkOutboxStorage implements ZkOutboxStorage {
  final Map<String, ZkOutboxRecord> _records = {};

  @override
  Future<void> upsert(ZkOutboxRecord record) async {
    _records[record.msgId.toLowerCase()] = record;
  }

  @override
  Future<List<ZkOutboxRecord>> getPendingOlderThan({
    required DateTime olderThan,
    required DateTime now,
  }) async {
    _records.removeWhere((_, r) => !r.expiresAt.isAfter(now));
    final list = _records.values
        .where(
          (r) =>
              r.cloudUploadedAt == null &&
              !r.createdAt.isAfter(olderThan) &&
              r.expiresAt.isAfter(now),
        )
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  @override
  Future<void> markUploaded(String msgId, DateTime uploadedAt) async {
    final key = msgId.toLowerCase();
    final prev = _records[key];
    if (prev != null) {
      _records[key] = ZkOutboxRecord(
        msgId: prev.msgId,
        packetType: prev.packetType,
        recipientId: prev.recipientId,
        isGroup: prev.isGroup,
        rawBytes: prev.rawBytes,
        createdAt: prev.createdAt,
        expiresAt: prev.expiresAt,
        cloudUploadedAt: uploadedAt,
      );
    }
  }

  @override
  Future<void> delete(String msgId) async {
    _records.remove(msgId.toLowerCase());
  }
}

/// SQLite-backed outbox storage wired to `DrimDatabase` v8.
class SqfliteZkOutboxStorage implements ZkOutboxStorage {
  final DrimDatabase _db;

  SqfliteZkOutboxStorage(this._db);

  @override
  Future<void> upsert(ZkOutboxRecord record) {
    return _db.upsertZkOutboxPacket(
      msgId: record.msgId,
      packetType: record.packetType,
      recipientId: record.recipientId,
      isGroup: record.isGroup,
      rawBytes: record.rawBytes,
      createdAtMs: record.createdAt.millisecondsSinceEpoch,
      expiresAtMs: record.expiresAt.millisecondsSinceEpoch,
    );
  }

  @override
  Future<List<ZkOutboxRecord>> getPendingOlderThan({
    required DateTime olderThan,
    required DateTime now,
  }) async {
    final rows = await _db.getPendingZkOutboxPackets(
      olderThanMs: olderThan.millisecondsSinceEpoch,
      nowMs: now.millisecondsSinceEpoch,
    );
    return rows.map((r) {
      final raw = r['raw_bytes'];
      final Uint8List bytes = raw is Uint8List
          ? raw
          : (raw is List<int> ? Uint8List.fromList(raw) : Uint8List(0));
      final upMs = r['cloud_uploaded_at'] as int?;
      return ZkOutboxRecord(
        msgId: r['msg_id'] as String,
        packetType: r['packet_type'] as int,
        recipientId: r['recipient_id'] as String,
        isGroup: ((r['is_group'] as int?) ?? 0) == 1,
        rawBytes: bytes,
        createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
        expiresAt: DateTime.fromMillisecondsSinceEpoch(r['expires_at'] as int),
        cloudUploadedAt:
            upMs != null ? DateTime.fromMillisecondsSinceEpoch(upMs) : null,
      );
    }).toList();
  }

  @override
  Future<void> markUploaded(String msgId, DateTime uploadedAt) {
    return _db.markZkOutboxCloudUploaded(
      msgId,
      uploadedAt.millisecondsSinceEpoch,
    );
  }

  @override
  Future<void> delete(String msgId) => _db.deleteZkOutboxPacket(msgId);
}

/// Abstract HTTP client transport for the Zero-Knowledge Relay Endpoint.
abstract class ZkRelayTransport {
  Future<int> deposit({
    required Uri baseUri,
    required List<ZkRelayEnvelope> packets,
  });

  Future<List<ZkRelayEnvelope>> pull({
    required Uri baseUri,
    required List<String> mailboxes,
  });

  Future<int> ackAndDelete({
    required Uri baseUri,
    required String mailbox,
    required List<String> msgIds,
  });
}

/// Lightweight native `dart:io` HTTP client tuned for 1-bar flaky cellular links
/// (zero third-party dependencies, 6s connect timeout, automatic socket cleanup).
class DartIoZkRelayTransport implements ZkRelayTransport {
  final Duration connectTimeout;
  final Duration requestTimeout;

  const DartIoZkRelayTransport({
    this.connectTimeout = const Duration(seconds: 6),
    this.requestTimeout = const Duration(seconds: 10),
  });

  Uri _resolveEndpoint(Uri base, String path) {
    final cleanBase = base.toString().endsWith('/')
        ? base.toString().substring(0, base.toString().length - 1)
        : base.toString();
    return Uri.parse('$cleanBase$path');
  }

  Future<Map<String, dynamic>> _postJson(
    Uri url,
    Map<String, dynamic> body,
  ) async {
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final req = await client.postUrl(url).timeout(connectTimeout);
      req.headers.contentType = ContentType.json;
      req.headers.set('Accept', 'application/json');
      final encoded = utf8.encode(jsonEncode(body));
      req.contentLength = encoded.length;
      req.add(encoded);
      final resp = await req.close().timeout(requestTimeout);
      final text = await resp.transform(utf8.decoder).join().timeout(requestTimeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw HttpException(
          'ZK relay HTTP ${resp.statusCode}',
          uri: url,
        );
      }
      if (text.trim().isEmpty) return const {};
      final decoded = jsonDecode(text);
      return decoded is Map<String, dynamic> ? decoded : const {};
    } finally {
      client.close(force: false);
    }
  }

  @override
  Future<int> deposit({
    required Uri baseUri,
    required List<ZkRelayEnvelope> packets,
  }) async {
    if (packets.isEmpty) return 0;
    final res = await _postJson(
      _resolveEndpoint(baseUri, '/v1/deposit'),
      {'packets': packets.map((p) => p.toJson()).toList()},
    );
    return (res['stored'] as num?)?.toInt() ?? packets.length;
  }

  @override
  Future<List<ZkRelayEnvelope>> pull({
    required Uri baseUri,
    required List<String> mailboxes,
  }) async {
    if (mailboxes.isEmpty) return const [];
    final res = await _postJson(
      _resolveEndpoint(baseUri, '/v1/pull'),
      {'mailboxes': mailboxes},
    );
    final rawList = res['packets'];
    if (rawList is! List) return const [];
    final out = <ZkRelayEnvelope>[];
    for (final item in rawList) {
      final env = ZkRelayEnvelope.tryFromJson(item);
      if (env != null) out.add(env);
    }
    return out;
  }

  @override
  Future<int> ackAndDelete({
    required Uri baseUri,
    required String mailbox,
    required List<String> msgIds,
  }) async {
    if (msgIds.isEmpty) return 0;
    final res = await _postJson(
      _resolveEndpoint(baseUri, '/v1/ack'),
      {'mailbox': mailbox.toLowerCase(), 'msgIds': msgIds},
    );
    return (res['deleted'] as num?)?.toInt() ?? msgIds.length;
  }
}

/// Deterministic in-memory Zero-Knowledge Relay Server used for multi-device unit testing.
/// Mirrors the exact behavior of `cloudflare_zk_relay` (blinded mailbox storage, TTL expiry,
/// and immediate deletion upon `/v1/ack`).
class InMemoryZkRelayServer {
  final Map<String, Map<String, ZkRelayEnvelope>> _byMailbox = {};
  bool networkReachable = true;

  int totalStoredCount() =>
      _byMailbox.values.fold<int>(0, (s, box) => s + box.length);

  List<ZkRelayEnvelope> inspectMailbox(String mailbox) =>
      _byMailbox[mailbox.toLowerCase()]?.values.toList() ?? const [];

  void pruneExpired(int nowMs) {
    for (final box in _byMailbox.values) {
      box.removeWhere((_, env) => env.expiresAtMs <= nowMs);
    }
    _byMailbox.removeWhere((_, box) => box.isEmpty);
  }

  ZkRelayTransport createClient({DateTime Function()? clock}) {
    return _InMemoryZkRelayClient(this, clock ?? DateTime.now);
  }
}

class _InMemoryZkRelayClient implements ZkRelayTransport {
  final InMemoryZkRelayServer _server;
  final DateTime Function() _clock;

  _InMemoryZkRelayClient(this._server, this._clock);

  void _requireOnline() {
    if (!_server.networkReachable) {
      throw const SocketException('No internet connection');
    }
  }

  @override
  Future<int> deposit({
    required Uri baseUri,
    required List<ZkRelayEnvelope> packets,
  }) async {
    _requireOnline();
    final nowMs = _clock().millisecondsSinceEpoch;
    _server.pruneExpired(nowMs);
    var stored = 0;
    for (final p in packets) {
      if (p.expiresAtMs <= nowMs) continue;
      final box =
          _server._byMailbox.putIfAbsent(p.mailbox.toLowerCase(), () => {});
      box[p.msgId.toLowerCase()] = p;
      stored++;
    }
    return stored;
  }

  @override
  Future<List<ZkRelayEnvelope>> pull({
    required Uri baseUri,
    required List<String> mailboxes,
  }) async {
    _requireOnline();
    final nowMs = _clock().millisecondsSinceEpoch;
    _server.pruneExpired(nowMs);
    final out = <ZkRelayEnvelope>[];
    for (final mb in mailboxes) {
      final box = _server._byMailbox[mb.toLowerCase()];
      if (box != null) {
        out.addAll(box.values);
      }
    }
    return out;
  }

  @override
  Future<int> ackAndDelete({
    required Uri baseUri,
    required String mailbox,
    required List<String> msgIds,
  }) async {
    _requireOnline();
    final box = _server._byMailbox[mailbox.toLowerCase()];
    if (box == null) return 0;
    var deleted = 0;
    for (final id in msgIds) {
      if (box.remove(id.toLowerCase()) != null) {
        deleted++;
      }
    }
    if (box.isEmpty) {
      _server._byMailbox.remove(mailbox.toLowerCase());
    }
    return deleted;
  }
}

/// Summary of one Hybrid Zero-Knowledge Cloud Fallback sync pass.
class ZkCloudSyncReport {
  final List<String> uploadedOutboxMsgIds;
  final int bridgedCustodyCount;
  final int pulledAndIngestedCount;
  final int deletedDirectCount;

  const ZkCloudSyncReport({
    this.uploadedOutboxMsgIds = const [],
    this.bridgedCustodyCount = 0,
    this.pulledAndIngestedCount = 0,
    this.deletedDirectCount = 0,
  });

  bool get didWork =>
      uploadedOutboxMsgIds.isNotEmpty ||
      bridgedCustodyCount > 0 ||
      pulledAndIngestedCount > 0;
}

/// Phase 3.1b Hybrid Mesh-to-Cloud Zero-Knowledge Fallback Service.
///
/// - **Offline-First**: BLE Mesh & P2P Wi-Fi Burst always run first with zero delay.
/// - **Delayed Fallback**: Only when an outgoing message or Data Mule custody packet has waited
///   longer than [fallbackDelay] AND internet briefly becomes reachable does this service
///   deposit/pull opaque E2EE [MeshPacket] bytes via a Zero-Knowledge Relay Endpoint.
/// - **Zero-Knowledge & Immediate Purge**: Server sees only SHA-256 blinded mailbox hashes and
///   ChaCha20-Poly1305 ciphertext, and 1-to-1 packets are deleted immediately upon recipient pull.
class ZkCloudRelayService {
  static final Sha256 _sha256 = Sha256();

  final ZkOutboxStorage _outbox;
  final ZkRelayTransport _transport;
  final DataMuleService? _dataMule;

  bool enabled;
  String endpointUrl;
  Duration fallbackDelay;
  final Duration defaultPacketExpiry;

  bool _syncing = false;
  int _cloudBridgedCount = 0;
  DateTime? _lastSyncSuccessAt;

  ZkCloudRelayService({
    required ZkOutboxStorage outbox,
    ZkRelayTransport? transport,
    DataMuleService? dataMule,
    this.enabled = false,
    this.endpointUrl = '',
    this.fallbackDelay = const Duration(seconds: 30),
    this.defaultPacketExpiry = const Duration(hours: 24),
  })  : _outbox = outbox,
        _transport = transport ?? const DartIoZkRelayTransport(),
        _dataMule = dataMule;

  int get cloudBridgedCount => _cloudBridgedCount;
  DateTime? get lastSyncSuccessAt => _lastSyncSuccessAt;

  /// Validates and parses [endpointUrl] (must be http:// or https:// with a host).
  Uri? get parsedBaseUri {
    final trimmed = endpointUrl.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
    if (uri.scheme != 'https' && uri.scheme != 'http') return null;
    return uri;
  }

  bool get isConfiguredAndEnabled => enabled && parsedBaseUri != null;

  /// Computes a 64-character hex SHA-256 blinded mailbox tag from a 16-hex `userId` or `groupId`
  /// so the relay server never sees raw DrimLink user or group identifiers.
  static Future<String> computeBlindMailboxId(String idHex) async {
    final clean = idHex.trim().toLowerCase();
    final hash = await _sha256.hash(utf8.encode('drimlink-zk-v1:$clean'));
    return ByteCodec.toHex(Uint8List.fromList(hash.bytes));
  }

  /// Stores a newly sealed outgoing E2EE [packet] in the fallback outbox so if BLE cannot
  /// deliver it within [fallbackDelay], it can be uploaded when internet flickers on.
  Future<void> stageOutgoingPacket(
    MeshPacket packet, {
    DateTime? now,
    Duration? customExpiry,
  }) async {
    final clock = now ?? DateTime.now();
    final isGroup = packet.packetType == MeshPacketType.groupChat;
    final expiry = customExpiry ?? defaultPacketExpiry;
    await _outbox.upsert(
      ZkOutboxRecord(
        msgId: packet.msgIdHex.toLowerCase(),
        packetType: packet.packetType,
        recipientId: packet.recipientIdHex.toLowerCase(),
        isGroup: isGroup,
        rawBytes: packet.encode(),
        createdAt: clock,
        expiresAt: clock.add(expiry),
      ),
    );
  }

  /// Immediately removes an acknowledged or cancelled outgoing packet from the fallback outbox.
  Future<void> removeOutgoingPacket(String msgId) {
    return _outbox.delete(msgId.toLowerCase());
  }

  /// Runs one complete Hybrid Mesh-to-Cloud Zero-Knowledge sync pass:
  /// 1. Uploads own outgoing packets waiting longer than [fallbackDelay] (and immediate `deliveryAck`s).
  /// 2. Bridges stranger packets in [DataMuleService] custody waiting longer than [fallbackDelay].
  /// 3. Pulls & decrypts incoming packets for [myUserId] + [groupIds], then immediately wipes
  ///    1-to-1 packets from the server via `/v1/ack`.
  Future<ZkCloudSyncReport> syncCycle({
    required String myUserId,
    required List<String> groupIds,
    required MeshRouterService router,
    DateTime? now,
  }) async {
    final baseUri = parsedBaseUri;
    if (!enabled || baseUri == null || _syncing) {
      return const ZkCloudSyncReport();
    }

    _syncing = true;
    try {
      final clock = now ?? DateTime.now();
      final cutoff = clock.subtract(fallbackDelay);

      final toUpload = <ZkRelayEnvelope>[];
      final uploadedOutboxIds = <String>[];
      final bridgedCustodyIds = <String>[];

      // 1. Sender outbox packets older than fallbackDelay (deliveryAck bypasses delay so sender gets instant checkmark!)
      final pendingOutbox = await _outbox.getPendingOlderThan(
        olderThan: clock,
        now: clock,
      );
      for (final rec in pendingOutbox) {
        final isAck = rec.packetType == MeshPacketType.deliveryAck;
        if (!isAck && rec.createdAt.isAfter(cutoff)) {
          continue;
        }
        final mailbox = await computeBlindMailboxId(rec.recipientId);
        toUpload.add(
          ZkRelayEnvelope(
            msgId: rec.msgId,
            mailbox: mailbox,
            isDirect: !rec.isGroup,
            packetBytes: rec.rawBytes,
            expiresAtMs: rec.expiresAt.millisecondsSinceEpoch,
          ),
        );
        uploadedOutboxIds.add(rec.msgId);
      }

      // 2. Data Mule pocket-carry custody packets older than fallbackDelay
      final mule = _dataMule;
      if (mule != null && mule.enabled) {
        final staleCustody = await mule.getStalePacketsForCloudBridge(
          minAge: fallbackDelay,
          now: clock,
        );
        for (final cust in staleCustody) {
          if (uploadedOutboxIds.contains(cust.msgId.toLowerCase())) continue;
          final mailbox = await computeBlindMailboxId(cust.recipientId);
          toUpload.add(
            ZkRelayEnvelope(
              msgId: cust.msgId,
              mailbox: mailbox,
              isDirect: !cust.isGroup,
              packetBytes: cust.rawBytes,
              expiresAtMs: cust.expiresAt.millisecondsSinceEpoch,
            ),
          );
          if (cust.senderId.toLowerCase() != myUserId.toLowerCase()) {
            bridgedCustodyIds.add(cust.msgId);
          }
        }
      }

      if (toUpload.isNotEmpty) {
        await _transport.deposit(baseUri: baseUri, packets: toUpload);
        for (final id in uploadedOutboxIds) {
          await _outbox.markUploaded(id, clock);
        }
        if (mule != null) {
          for (final id in bridgedCustodyIds) {
            await mule.removeCustodyPacket(id);
          }
          // Also clear own outbox copies from mule once cloud-uploaded
          for (final id in uploadedOutboxIds) {
            await mule.removeCustodyPacket(id);
          }
        }
      }

      // 3. Pull blinded mailboxes for my 1-to-1 ID + joined private E2EE groups
      final myDirectMailbox = await computeBlindMailboxId(myUserId);
      final mailboxes = <String>[myDirectMailbox];
      for (final gid in groupIds) {
        final cleanGid = gid.trim().toLowerCase();
        if (cleanGid.isEmpty) continue;
        mailboxes.add(await computeBlindMailboxId(cleanGid));
      }

      final pulled = await _transport.pull(
        baseUri: baseUri,
        mailboxes: mailboxes,
      );

      final directMsgIdsToDelete = <String>[];
      var ingestedCount = 0;

      for (final env in pulled) {
        final accepted = await router.ingestExternalPacket(env.packetBytes);
        if (accepted) {
          ingestedCount++;
        }
        if (env.mailbox.toLowerCase() == myDirectMailbox.toLowerCase()) {
          directMsgIdsToDelete.add(env.msgId.toLowerCase());
        }
      }

      // 4. Immediately wipe 1-to-1 ciphertexts from the Zero-Knowledge server upon receipt!
      var deletedCount = 0;
      if (directMsgIdsToDelete.isNotEmpty) {
        deletedCount = await _transport.ackAndDelete(
          baseUri: baseUri,
          mailbox: myDirectMailbox,
          msgIds: directMsgIdsToDelete.toSet().toList(),
        );
      }

      // 5. Flush any newly generated E2EE deliveryAck packets right away in the same 1-bar window!
      if (ingestedCount > 0) {
        final ackCandidates = await _outbox.getPendingOlderThan(
          olderThan: clock.add(const Duration(minutes: 1)),
          now: clock,
        );
        final ackEnvs = <ZkRelayEnvelope>[];
        final ackIds = <String>[];
        for (final rec in ackCandidates) {
          if (rec.packetType != MeshPacketType.deliveryAck) continue;
          final mailbox = await computeBlindMailboxId(rec.recipientId);
          ackEnvs.add(
            ZkRelayEnvelope(
              msgId: rec.msgId,
              mailbox: mailbox,
              isDirect: true,
              packetBytes: rec.rawBytes,
              expiresAtMs: rec.expiresAt.millisecondsSinceEpoch,
            ),
          );
          ackIds.add(rec.msgId);
        }
        if (ackEnvs.isNotEmpty) {
          await _transport.deposit(baseUri: baseUri, packets: ackEnvs);
          for (final id in ackIds) {
            await _outbox.delete(id);
          }
        }
      }

      _cloudBridgedCount +=
          uploadedOutboxIds.length + bridgedCustodyIds.length + ingestedCount;
      _lastSyncSuccessAt = clock;

      return ZkCloudSyncReport(
        uploadedOutboxMsgIds: uploadedOutboxIds,
        bridgedCustodyCount: bridgedCustodyIds.length,
        pulledAndIngestedCount: ingestedCount,
        deletedDirectCount: deletedCount,
      );
    } catch (e) {
      debugPrint('ZK Cloud Fallback skipped (offline or unreachable): $e');
      return const ZkCloudSyncReport();
    } finally {
      _syncing = false;
    }
  }
}
