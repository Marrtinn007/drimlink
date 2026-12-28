import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';

import '../ble_transport/ble_transport_service.dart';
import '../identity_crypto/crypto_service.dart';
import '../identity_crypto/identity_models.dart';
import 'data_mule_service.dart';
import 'dedup_cache.dart';
import 'mesh_packet.dart';

typedef PeerPublicKeyLookup = Future<Uint8List?> Function(String userId);
typedef GroupSecretKeyLookup = Future<Uint8List?> Function(String groupId);

class IncomingDecryptedMessage {
  final String msgId;
  final String senderUserId;

  /// Non-null when delivered to an Offline E2EE Group Room.
  final String? groupId;
  final RichPayloadEnvelope envelope;
  final int hopCount;
  final DateTime receivedAt;

  const IncomingDecryptedMessage({
    required this.msgId,
    required this.senderUserId,
    this.groupId,
    required this.envelope,
    required this.hopCount,
    required this.receivedAt,
  });
}

class DeliveryReceiptEvent {
  final String acknowledgedMsgId;
  final String fromUserId;
  final int hopCount;
  final DateTime receivedAt;

  const DeliveryReceiptEvent({
    required this.acknowledgedMsgId,
    required this.fromUserId,
    required this.hopCount,
    required this.receivedAt,
  });
}

/// Phase 2 Multi-Hop Mesh Router with 2.4 GHz collision-avoidance jitter,
/// zero-knowledge packet bridging, and Offline E2EE Group broadcast routing.
class MeshRouterService {
  static final Random _rng = Random.secure();

  final CryptoService _crypto;
  final BleTransportService _transport;
  final PeerPublicKeyLookup _peerKeyLookup;
  final GroupSecretKeyLookup _groupKeyLookup;
  final SeenMessageCache _seenCache;
  final DataMuleService? _dataMule;

  bool enableMultiHopRelay;
  int defaultTtl;

  /// Set to `false` in unit simulations for instant deterministic forwarding.
  final bool enableCollisionJitter;

  final StreamController<IncomingDecryptedMessage> _messageController =
      StreamController<IncomingDecryptedMessage>.broadcast();
  final StreamController<DeliveryReceiptEvent> _ackController =
      StreamController<DeliveryReceiptEvent>.broadcast();
  final StreamController<int> _relayRewardController =
      StreamController<int>.broadcast();

  StreamSubscription<Uint8List>? _packetSub;

  MeshRouterService({
    required CryptoService crypto,
    required BleTransportService transport,
    required PeerPublicKeyLookup peerKeyLookup,
    GroupSecretKeyLookup? groupKeyLookup,
    SeenMessageCache? seenCache,
    DataMuleService? dataMule,
    this.enableMultiHopRelay = true,
    this.defaultTtl = 6,
    this.enableCollisionJitter = true,
  })  : _crypto = crypto,
        _transport = transport,
        _peerKeyLookup = peerKeyLookup,
        _groupKeyLookup = groupKeyLookup ?? ((_) async => null),
        _seenCache = seenCache ?? SeenMessageCache(maxEntries: 2048),
        _dataMule = dataMule;

  Stream<IncomingDecryptedMessage> get incomingMessages =>
      _messageController.stream;
  Stream<DeliveryReceiptEvent> get deliveryReceipts => _ackController.stream;

  /// Emits `+1` every time this device acts as a zero-knowledge bridge or Data Mule for another user.
  Stream<int> get onPacketRelayed => _relayRewardController.stream;

  void startListening() {
    _packetSub ??=
        _transport.incomingPacketsStream.listen(_onRawPacketReceived);
  }

  /// Feeds an opaque zero-knowledge [MeshPacket] (e.g. from Data Mule handoff)
  /// into the exact same deduplication, AEAD verification, and receipt pipeline.
  Future<bool> ingestExternalPacket(Uint8List rawBytes) async {
    final packet = MeshPacket.tryDecode(rawBytes);
    if (packet == null) return false;
    if (_seenCache.contains(packet.msgIdHex)) return false;
    await _onRawPacketReceived(rawBytes);
    return true;
  }

  /// Seals a 1-to-1 [RichPayloadEnvelope] into an E2EE [MeshPacket] without transmitting yet.
  Future<MeshPacket> buildDirectMeshPacket({
    required String recipientUserId,
    required Uint8List recipientPublicKeyBytes,
    required RichPayloadEnvelope envelope,
    String? existingMsgIdHex,
    int? ttlOverride,
  }) async {
    final me = _crypto.currentIdentity;
    if (me == null) {
      throw StateError('Identity not initialized');
    }

    final msgIdBytes = existingMsgIdHex != null
        ? ByteCodec.fromHex(existingMsgIdHex)
        : MeshPacket.generateRandomMsgId();
    final senderIdBytes = me.userIdBytes;
    final recipientIdBytes = ByteCodec.fromHex(recipientUserId);

    final aad = CryptoService.buildPacketAad(
      protocolVersion: MeshPacket.currentVersion,
      packetType: MeshPacketType.chat,
      msgIdBytes: msgIdBytes,
      senderIdBytes: senderIdBytes,
      recipientIdBytes: recipientIdBytes,
    );

    final encrypted = await _crypto.encryptForPeer(
      plaintext: envelope.encodeToPlaintext(),
      recipientUserId: recipientUserId,
      recipientPublicKeyBytes: recipientPublicKeyBytes,
      aad: aad,
    );

    final effectiveTtl = ttlOverride != null
        ? ttlOverride.clamp(1, 15)
        : (enableMultiHopRelay ? defaultTtl : 1);
    return MeshPacket(
      packetType: MeshPacketType.chat,
      ttl: effectiveTtl,
      initialTtl: effectiveTtl,
      msgIdBytes: msgIdBytes,
      senderIdBytes: senderIdBytes,
      recipientIdBytes: recipientIdBytes,
      nonce: encrypted.nonce,
      mac: encrypted.mac,
      ciphertext: encrypted.ciphertext,
    );
  }

  /// Seals a Group Room [RichPayloadEnvelope] into an E2EE [MeshPacket] without transmitting yet.
  Future<MeshPacket> buildGroupMeshPacket({
    required String groupId,
    required Uint8List groupSecretKeyBytes,
    required RichPayloadEnvelope envelope,
    String? existingMsgIdHex,
    int? ttlOverride,
  }) async {
    final me = _crypto.currentIdentity;
    if (me == null) {
      throw StateError('Identity not initialized');
    }

    final msgIdBytes = existingMsgIdHex != null
        ? ByteCodec.fromHex(existingMsgIdHex)
        : MeshPacket.generateRandomMsgId();
    final senderIdBytes = me.userIdBytes;
    final groupIdBytes = ByteCodec.fromHex(groupId);

    final aad = CryptoService.buildPacketAad(
      protocolVersion: MeshPacket.currentVersion,
      packetType: MeshPacketType.groupChat,
      msgIdBytes: msgIdBytes,
      senderIdBytes: senderIdBytes,
      recipientIdBytes: groupIdBytes,
    );

    final encrypted = await _crypto.encryptForGroup(
      plaintext: envelope.encodeToPlaintext(),
      groupId: groupId,
      groupSecretKeyBytes: groupSecretKeyBytes,
      msgIdBytes: msgIdBytes,
      aad: aad,
    );

    final effectiveTtl = ttlOverride != null
        ? ttlOverride.clamp(1, 15)
        : (enableMultiHopRelay ? defaultTtl : 1);
    return MeshPacket(
      packetType: MeshPacketType.groupChat,
      ttl: effectiveTtl,
      initialTtl: effectiveTtl,
      msgIdBytes: msgIdBytes,
      senderIdBytes: senderIdBytes,
      recipientIdBytes: groupIdBytes,
      nonce: encrypted.nonce,
      mac: encrypted.mac,
      ciphertext: encrypted.ciphertext,
    );
  }

  /// Triggers Phase 3.1 Data Mule Spray-and-Wait / Direct Delivery when nearby peers change.
  Future<void> onNearbyPeersChanged(List<NearbyBlePeer> peers) async {
    final mule = _dataMule;
    final me = _crypto.currentIdentity;
    if (mule == null || me == null || !enableMultiHopRelay) return;

    final nearbyIds = peers
        .map((p) => p.userId)
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toList();
    if (nearbyIds.isEmpty) return;

    final earned = await mule.flushForNearbyPeers(
      nearbyUserIds: nearbyIds,
      myUserId: me.userId,
      sendDirect: (targetUserId, bytes) => _transport.sendDirectPacket(
        targetUserId: targetUserId,
        packetBytes: bytes,
      ),
    );
    if (earned > 0 && !_relayRewardController.isClosed) {
      _relayRewardController.add(earned);
    }
  }

  /// Encrypts and routes a 1-to-1 RichPayloadEnvelope (text, image, pin, SOS, or avatar sync).
  /// Uses Direct BLE when the friend is 1 hop away, or Multi-Hop Mesh Relay across nearby nodes!
  Future<String> sendDirectEnvelope({
    required String recipientUserId,
    required Uint8List recipientPublicKeyBytes,
    required RichPayloadEnvelope envelope,
    String? existingMsgIdHex,
    int? ttlOverride,
  }) async {
    final me = _crypto.currentIdentity;
    if (me == null) {
      throw StateError('Identity not initialized');
    }

    final packet = await buildDirectMeshPacket(
      recipientUserId: recipientUserId,
      recipientPublicKeyBytes: recipientPublicKeyBytes,
      envelope: envelope,
      existingMsgIdHex: existingMsgIdHex,
      ttlOverride: ttlOverride,
    );
    final msgIdHex = packet.msgIdHex;

    _seenCache.markIfNew(msgIdHex);
    final encoded = packet.encode();
    final isEphemeralControl = envelope.kind == RichMessageKind.profile ||
        envelope.kind == RichMessageKind.readReceipt ||
        envelope.kind == RichMessageKind.groupHello;

    if (_transport.isUserNearby(recipientUserId)) {
      await _transport.sendDirectPacket(
        targetUserId: recipientUserId,
        packetBytes: encoded,
      );
      if (!isEphemeralControl) {
        unawaited(_dataMule?.removeCustodyPacket(msgIdHex));
      }
    } else if (enableMultiHopRelay && _transport.hasAnyNearbyPeers) {
      final nearbyCarrierIds = _transport.currentNearbyPeers
          .map((p) => p.userId?.toLowerCase())
          .whereType<String>()
          .where((id) => id.isNotEmpty && id != me.userId.toLowerCase())
          .toSet();
      final sent = await _transport.broadcastPacket(
        packetBytes: encoded,
        excludeUserIds: {me.userId},
      );
      if (sent == 0) {
        throw StateError('No nearby mesh nodes available to relay');
      }
      // Keep remaining Spray-and-Wait copies so subsequent distinct passersby can carry it too!
      if (!isEphemeralControl && packet.initialTtl > 2) {
        final mule = _dataMule;
        if (mule != null) {
          final remaining = (mule.defaultSprayCopies - sent).clamp(1, 16);
          unawaited(
            mule.acceptCustody(
              packet,
              alreadySprayedPeers: nearbyCarrierIds,
              initialCopies: remaining,
            ),
          );
        }
      }
    } else {
      // Final attempt: direct probe in case peer's AdvName wasn't parsed yet
      await _transport.sendDirectPacket(
        targetUserId: recipientUserId,
        packetBytes: encoded,
      );
    }

    return msgIdHex;
  }

  /// Encrypts and broadcasts a Group Room message/photo/pin across the BLE mesh.
  Future<String> sendGroupEnvelope({
    required String groupId,
    required Uint8List groupSecretKeyBytes,
    required RichPayloadEnvelope envelope,
    String? existingMsgIdHex,
    int? ttlOverride,
  }) async {
    final me = _crypto.currentIdentity;
    if (me == null) {
      throw StateError('Identity not initialized');
    }

    final packet = await buildGroupMeshPacket(
      groupId: groupId,
      groupSecretKeyBytes: groupSecretKeyBytes,
      envelope: envelope,
      existingMsgIdHex: existingMsgIdHex,
      ttlOverride: ttlOverride,
    );
    final msgIdHex = packet.msgIdHex;

    _seenCache.markIfNew(msgIdHex);
    final sent = await _transport.broadcastPacket(
      packetBytes: packet.encode(),
      excludeUserIds: {me.userId},
    );
    if (sent == 0) {
      throw StateError('No nearby DrimLink devices in Bluetooth range');
    }
    return msgIdHex;
  }

  Future<void> _onRawPacketReceived(Uint8List rawBytes) async {
    final me = _crypto.currentIdentity;
    if (me == null) return;

    final packet = MeshPacket.tryDecode(rawBytes);
    if (packet == null) return;

    // 1. Deduplicate via bounded LRU cache (stops loops & broadcast storms)
    if (!_seenCache.markIfNew(packet.msgIdHex)) {
      // If a direct 1-to-1 chat packet is re-sent by the sender because our first
      // deliveryAck was lost in transit, authenticate it and re-emit deliveryAck
      // without surfacing a duplicate message in the UI!
      if (packet.packetType == MeshPacketType.chat &&
          packet.recipientIdHex == me.userId &&
          packet.senderIdHex != me.userId) {
        await _resendDeliveryAckForDuplicate(packet);
      }
      return;
    }

    if (packet.senderIdHex == me.userId) {
      return;
    }

    // 2. Group Broadcast Packet: decrypt if we belong to group, forward live AND store in Data Mule!
    // Ephemeral low-TTL control packets (initialTtl <= 2, e.g. read receipts) skip Data Mule custody.
    if (packet.packetType == MeshPacketType.groupChat) {
      await _tryDecryptGroupPacket(packet);
      if (enableMultiHopRelay && packet.ttl > 1) {
        if (packet.initialTtl > 2) {
          unawaited(_dataMule?.acceptCustody(packet.decrementTtl()));
        }
        unawaited(_relayToMeshNeighbors(packet, myUserId: me.userId));
      }
      return;
    }

    // 3. Direct / Multi-Hop 1-to-1 Packet addressed to us
    if (packet.recipientIdHex == me.userId) {
      await _handleDirectPacketForMe(packet);
      return;
    }

    // 4. Addressed to someone else -> Zero-Knowledge Multi-Hop Relay + Data Mule Custody!
    if (enableMultiHopRelay && packet.ttl > 1) {
      final recipientDirect = _transport.isUserNearby(packet.recipientIdHex);
      if (!recipientDirect && packet.initialTtl > 2) {
        unawaited(_dataMule?.acceptCustody(packet.decrementTtl()));
      }
      await _relayToMeshNeighbors(packet, myUserId: me.userId);
    }
  }

  Future<void> _relayToMeshNeighbors(
    MeshPacket packet, {
    required String myUserId,
  }) async {
    // Randomized 2.4 GHz collision-avoidance backoff (55..220ms) for high-density crowds
    if (enableCollisionJitter) {
      await Future<void>.delayed(
        Duration(milliseconds: 55 + _rng.nextInt(165)),
      );
    }

    final relayed = packet.decrementTtl();
    if (relayed.ttl <= 0) return;

    try {
      // Fast-path: if the final 1-to-1 recipient is right next to us, deliver straight to them!
      if (relayed.packetType != MeshPacketType.groupChat &&
          _transport.isUserNearby(relayed.recipientIdHex)) {
        await _transport.sendDirectPacket(
          targetUserId: relayed.recipientIdHex,
          packetBytes: relayed.encode(),
        );
        if (!_relayRewardController.isClosed) {
          _relayRewardController.add(1);
        }
        return;
      }

      final count = await _transport.broadcastPacket(
        packetBytes: relayed.encode(),
        excludeUserIds: {myUserId, packet.senderIdHex},
      );
      if (count > 0 && !_relayRewardController.isClosed) {
        _relayRewardController.add(1);
      }
    } catch (e) {
      debugPrint('Mesh relay forward skipped: $e');
    }
  }

  Future<void> _tryDecryptGroupPacket(MeshPacket packet) async {
    final groupKey = await _groupKeyLookup(packet.recipientIdHex);
    if (groupKey == null) {
      // We are not a member of this group — cannot read it, only relay blindly
      return;
    }
    try {
      final clearText = await _crypto.decryptFromGroup(
        payload: EncryptedPayload(
          nonce: packet.nonce,
          mac: packet.mac,
          ciphertext: packet.ciphertext,
        ),
        groupId: packet.recipientIdHex,
        senderUserId: packet.senderIdHex,
        groupSecretKeyBytes: groupKey,
        msgIdBytes: packet.msgIdBytes,
        aad: packet.aadBytes,
      );

      final env = RichPayloadEnvelope.decodeFromPlaintext(clearText);
      _messageController.add(
        IncomingDecryptedMessage(
          msgId: packet.msgIdHex,
          senderUserId: packet.senderIdHex,
          groupId: packet.recipientIdHex,
          envelope: env,
          hopCount: packet.hopCount,
          receivedAt: DateTime.now(),
        ),
      );
    } catch (e) {
      debugPrint('Group AEAD verification failed for ${packet.msgIdHex}: $e');
    }
  }

  Future<void> _handleDirectPacketForMe(MeshPacket packet) async {
    final senderPubKey = await _peerKeyLookup(packet.senderIdHex);
    if (senderPubKey == null) {
      debugPrint(
        'Dropped packet ${packet.msgIdHex} from unpaired sender ${packet.senderIdHex}',
      );
      return;
    }

    try {
      final clearText = await _crypto.decryptFromPeer(
        payload: EncryptedPayload(
          nonce: packet.nonce,
          mac: packet.mac,
          ciphertext: packet.ciphertext,
        ),
        senderUserId: packet.senderIdHex,
        senderPublicKeyBytes: senderPubKey,
        aad: packet.aadBytes,
      );

      if (packet.packetType == MeshPacketType.chat) {
        final env = RichPayloadEnvelope.decodeFromPlaintext(clearText);
        _messageController.add(
          IncomingDecryptedMessage(
            msgId: packet.msgIdHex,
            senderUserId: packet.senderIdHex,
            envelope: env,
            hopCount: packet.hopCount,
            receivedAt: DateTime.now(),
          ),
        );
        if (env.kind != RichMessageKind.profile &&
            env.kind != RichMessageKind.groupHello &&
            env.kind != RichMessageKind.unsend &&
            env.kind != RichMessageKind.readReceipt &&
            env.kind != RichMessageKind.reaction &&
            env.kind != RichMessageKind.groupRename) {
          await _sendDeliveryAck(
            toUserId: packet.senderIdHex,
            toPublicKeyBytes: senderPubKey,
            ackedMsgIdHex: packet.msgIdHex,
          );
        }
      } else if (packet.packetType == MeshPacketType.deliveryAck) {
        if (clearText.length == 16) {
          _ackController.add(
            DeliveryReceiptEvent(
              acknowledgedMsgId: clearText.toLowerCase(),
              fromUserId: packet.senderIdHex,
              hopCount: packet.hopCount,
              receivedAt: DateTime.now(),
            ),
          );
        }
      }
    } catch (e) {
      debugPrint(
        'AEAD authentication/decryption failed for ${packet.msgIdHex}: $e',
      );
    }
  }

  /// Re-sends a deliveryAck when a sender retries a 1-to-1 packet we already received
  /// (e.g. our previous ACK was dropped over BLE), so the sender never gets stuck on "awaiting delivery".
  Future<void> _resendDeliveryAckForDuplicate(MeshPacket packet) async {
    final senderPubKey = await _peerKeyLookup(packet.senderIdHex);
    if (senderPubKey == null) return;
    try {
      final clearText = await _crypto.decryptFromPeer(
        payload: EncryptedPayload(
          nonce: packet.nonce,
          mac: packet.mac,
          ciphertext: packet.ciphertext,
        ),
        senderUserId: packet.senderIdHex,
        senderPublicKeyBytes: senderPubKey,
        aad: packet.aadBytes,
      );
      final env = RichPayloadEnvelope.decodeFromPlaintext(clearText);
      if (env.kind != RichMessageKind.profile &&
          env.kind != RichMessageKind.groupHello &&
          env.kind != RichMessageKind.unsend &&
          env.kind != RichMessageKind.readReceipt &&
          env.kind != RichMessageKind.reaction &&
          env.kind != RichMessageKind.groupRename) {
        await _sendDeliveryAck(
          toUserId: packet.senderIdHex,
          toPublicKeyBytes: senderPubKey,
          ackedMsgIdHex: packet.msgIdHex,
        );
      }
    } catch (_) {}
  }

  Future<void> _sendDeliveryAck({
    required String toUserId,
    required Uint8List toPublicKeyBytes,
    required String ackedMsgIdHex,
  }) async {
    final me = _crypto.currentIdentity;
    if (me == null) return;

    try {
      final ackPacketId = MeshPacket.generateRandomMsgId();
      final aad = CryptoService.buildPacketAad(
        protocolVersion: MeshPacket.currentVersion,
        packetType: MeshPacketType.deliveryAck,
        msgIdBytes: ackPacketId,
        senderIdBytes: me.userIdBytes,
        recipientIdBytes: ByteCodec.fromHex(toUserId),
      );
      final encrypted = await _crypto.encryptForPeer(
        plaintext: ackedMsgIdHex,
        recipientUserId: toUserId,
        recipientPublicKeyBytes: toPublicKeyBytes,
        aad: aad,
      );
      final effectiveTtl = enableMultiHopRelay ? defaultTtl : 1;
      final ackPacket = MeshPacket(
        packetType: MeshPacketType.deliveryAck,
        ttl: effectiveTtl,
        initialTtl: effectiveTtl,
        msgIdBytes: ackPacketId,
        senderIdBytes: me.userIdBytes,
        recipientIdBytes: ByteCodec.fromHex(toUserId),
        nonce: encrypted.nonce,
        mac: encrypted.mac,
        ciphertext: encrypted.ciphertext,
      );
      _seenCache.markIfNew(ackPacket.msgIdHex);
      final encoded = ackPacket.encode();

      if (_transport.isUserNearby(toUserId)) {
        await _transport.sendDirectPacket(
          targetUserId: toUserId,
          packetBytes: encoded,
        );
      } else if (enableMultiHopRelay && _transport.hasAnyNearbyPeers) {
        await _transport.broadcastPacket(
          packetBytes: encoded,
          excludeUserIds: {me.userId},
        );
      }
    } catch (_) {
      // Delivery receipt is best-effort
    }
  }

  Future<void> dispose() async {
    await _packetSub?.cancel();
    await _messageController.close();
    await _ackController.close();
    await _relayRewardController.close();
  }
}
