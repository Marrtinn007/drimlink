import 'dart:async';
import 'dart:math';
import 'package:cryptography/cryptography.dart' show Sha256;
import 'package:flutter/foundation.dart';

import '../ble_transport/ble_transport_service.dart';
import '../identity_crypto/crypto_service.dart';
import '../identity_crypto/identity_models.dart';
import 'data_mule_service.dart';
import 'dedup_cache.dart';
import 'mesh_packet.dart';

typedef PeerPublicKeyLookup = Future<Uint8List?> Function(String userId);
typedef GroupSecretKeyLookup = Future<Uint8List?> Function(String groupId);
typedef PeerPrekeyLookup = Future<PeerPrekey?> Function(String userId);

/// Decides whether a group message signed by [signerKey] (null = unsigned) may
/// really come from [userId].
typedef GroupSignerCheck = Future<bool> Function(
  String groupId,
  String userId,
  Uint8List? signerKey,
);

class IncomingDecryptedMessage {
  final String msgId;
  final String senderUserId;

  /// Non-null when delivered to an Offline E2EE Group Room.
  final String? groupId;
  final RichPayloadEnvelope envelope;
  final int hopCount;
  final DateTime receivedAt;

  /// A group message we already have, sent again because our receipt got lost.
  final bool isDuplicate;

  const IncomingDecryptedMessage({
    required this.msgId,
    required this.senderUserId,
    this.groupId,
    required this.envelope,
    required this.hopCount,
    required this.receivedAt,
    this.isDuplicate = false,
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
  final PeerPublicKeyLookup _memberKeyLookup;
  final PeerPrekeyLookup _peerPrekeyLookup;
  final GroupSignerCheck _groupSignerCheck;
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
  final StreamController<String> _prekeyMissController =
      StreamController<String>.broadcast();
  final StreamController<int> _relayRewardController =
      StreamController<int>.broadcast();

  StreamSubscription<Uint8List>? _packetSub;

  MeshRouterService({
    required CryptoService crypto,
    required BleTransportService transport,
    required PeerPublicKeyLookup peerKeyLookup,
    GroupSecretKeyLookup? groupKeyLookup,
    PeerPublicKeyLookup? memberKeyLookup,
    PeerPrekeyLookup? peerPrekeyLookup,
    GroupSignerCheck? groupSignerCheck,
    SeenMessageCache? seenCache,
    DataMuleService? dataMule,
    this.enableMultiHopRelay = true,
    this.defaultTtl = 6,
    this.enableCollisionJitter = true,
  })  : _crypto = crypto,
        _transport = transport,
        _peerKeyLookup = peerKeyLookup,
        _groupKeyLookup = groupKeyLookup ?? ((_) async => null),
        _memberKeyLookup = memberKeyLookup ?? ((_) async => null),
        _peerPrekeyLookup = peerPrekeyLookup ?? ((_) async => null),
        _groupSignerCheck = groupSignerCheck ?? ((_, __, ___) async => true),
        _seenCache = seenCache ?? SeenMessageCache(maxEntries: 4096),
        _dataMule = dataMule;

  Stream<IncomingDecryptedMessage> get incomingMessages =>
      _messageController.stream;
  Stream<DeliveryReceiptEvent> get deliveryReceipts => _ackController.stream;

  /// Friends whose message was sealed to a rotating key we no longer hold.
  /// They need our current key before they can send it again.
  Stream<String> get prekeyMisses => _prekeyMissController.stream;

  /// Whether the recipient must confirm [env], so the sender keeps retrying until then.
  static bool _wantsAck(RichPayloadEnvelope env) {
    if (env.control?['rk'] != null) return true;
    return switch (env.kind) {
      RichMessageKind.profile ||
      RichMessageKind.groupHello ||
      RichMessageKind.unsend ||
      RichMessageKind.readReceipt ||
      RichMessageKind.reaction ||
      RichMessageKind.groupRename =>
        false,
      _ => true,
    };
  }

  /// Emits `+1` every time this device acts as a zero-knowledge bridge or Data Mule for another user.
  Stream<int> get onPacketRelayed => _relayRewardController.stream;

  void startListening() {
    _packetSub ??=
        _transport.incomingPacketsStream.listen(_onRawPacketReceived);
  }

  void clearSeenCache() {
    _seenCache.clear();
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
      // Profiles deliver the rotating key itself, so they cannot depend on it.
      prekey: envelope.kind == RichMessageKind.profile
          ? null
          : await _peerPrekeyLookup(recipientUserId),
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
      plaintext: await _crypto.signGroupPayload(
        jsonBody: envelope.encodeToPlaintext(forceJson: true),
        groupId: groupId,
        msgIdHex: ByteCodec.toHex(msgIdBytes),
      ),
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
    final isUrgent = envelope.kind == RichMessageKind.sos;
    final isEphemeralControl = !_wantsAck(envelope) &&
        (envelope.kind == RichMessageKind.profile ||
            envelope.kind == RichMessageKind.readReceipt ||
            envelope.kind == RichMessageKind.groupHello);

    if (_transport.isUserNearby(recipientUserId)) {
      await _transport.sendDirectPacket(
        targetUserId: recipientUserId,
        packetBytes: encoded,
        urgent: isUrgent,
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
        urgent: isUrgent,
      );
      if (sent == 0) {
        throw StateError('No nearby mesh nodes available to relay');
      }
      // Keep remaining Spray-and-Wait copies so subsequent distinct passersby can carry it too!
      if (!isEphemeralControl && packet.initialTtl > 2) {
        final mule = _dataMule;
        if (mule != null) {
          final copies = isUrgent ? _urgentCopies : mule.defaultSprayCopies;
          final remaining = (copies - sent).clamp(1, 16);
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

  static const int _urgentCopies = 10;

  /// Encrypts and broadcasts a Group Room message/photo/pin across the BLE mesh.
  ///
  /// With [targetUserId] it goes only to that nearby member. With [carry], passersby
  /// met later also get a copy; [carryIfAlone] keeps it even if nobody is in range.
  Future<String> sendGroupEnvelope({
    required String groupId,
    required Uint8List groupSecretKeyBytes,
    required RichPayloadEnvelope envelope,
    String? existingMsgIdHex,
    int? ttlOverride,
    String? targetUserId,
    bool carry = false,
    bool carryIfAlone = false,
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
      ttlOverride: targetUserId != null ? 1 : ttlOverride,
    );
    final msgIdHex = packet.msgIdHex;
    final isUrgent = envelope.kind == RichMessageKind.sos;

    _seenCache.markIfNew(msgIdHex);
    if (targetUserId != null) {
      await _transport.sendDirectPacket(
        targetUserId: targetUserId,
        packetBytes: packet.encode(),
        urgent: isUrgent,
      );
      return msgIdHex;
    }
    final reached = _nearbyUserIds(me.userId);
    final sent = await _transport.broadcastPacket(
      packetBytes: packet.encode(),
      excludeUserIds: {me.userId},
      urgent: isUrgent,
    );
    if (enableMultiHopRelay &&
        (carryIfAlone || (carry && sent > 0)) &&
        packet.initialTtl > 2) {
      await _dataMule?.acceptCustody(
        packet,
        alreadySprayedPeers: sent > 0 ? reached : null,
        initialCopies: isUrgent ? _urgentCopies : null,
      );
    }
    if (sent == 0 && !carryIfAlone) {
      throw StateError('No nearby DrimLink devices in Bluetooth range');
    }
    return msgIdHex;
  }

  Set<String> _nearbyUserIds(String myUserId) => _transport.currentNearbyPeers
      .map((p) => p.userId?.toLowerCase())
      .whereType<String>()
      .where((id) => id.isNotEmpty && id != myUserId.toLowerCase())
      .toSet();

  Future<void> _onRawPacketReceived(Uint8List rawBytes) async {
    final me = _crypto.currentIdentity;
    if (me == null) return;

    final packet = MeshPacket.tryDecode(rawBytes);
    if (packet == null) return;

    if (packet.senderIdHex == me.userId) return;

    // 1. Deduplicate (stops loops & broadcast storms). A message id only counts as
    // seen once a copy passed decryption: otherwise anyone could send junk under a
    // real id and make us ignore the real message. Copies we cannot check are
    // recognised by a hash of everything except the hop counter.
    final msgId = packet.msgIdHex;
    final fingerprint = await Sha256().hash([
      ...packet.aadBytes,
      ...packet.nonce,
      ...packet.mac,
      ...packet.ciphertext,
    ]);
    final firstCopy =
        _seenCache.markIfNew(ByteCodec.toHex(Uint8List.fromList(fingerprint.bytes)));
    final isForMe = packet.packetType != MeshPacketType.groupChat &&
        packet.recipientIdHex == me.userId;
    if (_seenCache.contains(msgId)) {
      // The sender tries again because our first receipt was lost: confirm once more
      // without surfacing a duplicate message in the UI.
      if (packet.packetType == MeshPacketType.chat && isForMe) {
        await _resendDeliveryAckForDuplicate(packet);
      } else if (packet.packetType == MeshPacketType.groupChat &&
          firstCopy &&
          packet.hopCount == 1) {
        await _tryDecryptGroupPacket(packet, isDuplicate: true);
      }
      return;
    }
    if (!firstCopy) return;

    // 2. Group Broadcast Packet: decrypt if we belong to group, forward live AND store in Data Mule!
    // Ephemeral low-TTL control packets (initialTtl <= 2, e.g. read receipts) skip Data Mule custody.
    if (packet.packetType == MeshPacketType.groupChat) {
      final mayRelay = await _tryDecryptGroupPacket(packet);
      if (mayRelay && enableMultiHopRelay && packet.ttl > 1) {
        if (packet.initialTtl > 2) {
          unawaited(_dataMule?.acceptCustody(packet.decrementTtl()));
        }
        unawaited(_relayToMeshNeighbors(packet, myUserId: me.userId));
      }
      return;
    }

    // 3. Direct / Multi-Hop 1-to-1 Packet addressed to us
    if (isForMe) {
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

  /// Returns false only for a forged message from inside the group. Anything we
  /// cannot read (not our group, or a newer group key) is still worth passing on.
  Future<bool> _tryDecryptGroupPacket(
    MeshPacket packet, {
    bool isDuplicate = false,
  }) async {
    final groupId = packet.recipientIdHex;
    final groupKey = await _groupKeyLookup(groupId);
    if (groupKey == null) return true;

    final String clearText;
    try {
      clearText = await _crypto.decryptFromGroup(
        payload: EncryptedPayload(
          nonce: packet.nonce,
          mac: packet.mac,
          ciphertext: packet.ciphertext,
        ),
        groupId: groupId,
        senderUserId: packet.senderIdHex,
        groupSecretKeyBytes: groupKey,
        msgIdBytes: packet.msgIdBytes,
        aad: packet.aadBytes,
      );
    } catch (e) {
      debugPrint('Group AEAD verification failed for ${packet.msgIdHex}: $e');
      return true;
    }

    try {
      final signerKey = await _crypto.verifyGroupPayload(
        payload: clearText,
        groupId: groupId,
        msgIdHex: packet.msgIdHex,
        senderUserId: packet.senderIdHex,
      );
      if (!await _groupSignerCheck(groupId, packet.senderIdHex, signerKey)) {
        throw const FormatException('Not signed by the claimed sender');
      }
    } catch (e) {
      debugPrint('Dropped forged group message ${packet.msgIdHex}: $e');
      return false;
    }

    if (!_seenCache.markIfNew(packet.msgIdHex) && !isDuplicate) return false;
    _messageController.add(
      IncomingDecryptedMessage(
        msgId: packet.msgIdHex,
        senderUserId: packet.senderIdHex,
        groupId: groupId,
        envelope: RichPayloadEnvelope.decodeFromPlaintext(clearText),
        hopCount: packet.hopCount,
        receivedAt: DateTime.now(),
        isDuplicate: isDuplicate,
      ),
    );
    return true;
  }

  Future<String> _openDirectPacket(MeshPacket packet, Uint8List senderKey) =>
      _crypto.decryptFromPeer(
        payload: EncryptedPayload(
          nonce: packet.nonce,
          mac: packet.mac,
          ciphertext: packet.ciphertext,
        ),
        senderUserId: packet.senderIdHex,
        senderPublicKeyBytes: senderKey,
        aad: packet.aadBytes,
      );

  Future<void> _handleDirectPacketForMe(MeshPacket packet) async {
    final friendKey = await _peerKeyLookup(packet.senderIdHex);
    // Someone we only share a group with may confirm receipt or hand over a new
    // group key, but cannot start a chat.
    final senderPubKey = friendKey ?? await _memberKeyLookup(packet.senderIdHex);
    if (senderPubKey == null) {
      debugPrint(
        'Dropped packet ${packet.msgIdHex} from unpaired sender ${packet.senderIdHex}',
      );
      return;
    }

    try {
      final clearText = await _openDirectPacket(packet, senderPubKey);

      if (packet.packetType == MeshPacketType.chat) {
        final env = RichPayloadEnvelope.decodeFromPlaintext(clearText);
        if (friendKey == null && env.control?['rk'] == null) return;
        if (!_seenCache.markIfNew(packet.msgIdHex)) return;
        _messageController.add(
          IncomingDecryptedMessage(
            msgId: packet.msgIdHex,
            senderUserId: packet.senderIdHex,
            envelope: env,
            hopCount: packet.hopCount,
            receivedAt: DateTime.now(),
          ),
        );
        if (_wantsAck(env)) {
          await _sendDeliveryAck(
            toUserId: packet.senderIdHex,
            toPublicKeyBytes: senderPubKey,
            ackedMsgIdHex: packet.msgIdHex,
            carry: true,
          );
        }
      } else if (packet.packetType == MeshPacketType.deliveryAck) {
        if (!_seenCache.markIfNew(packet.msgIdHex)) return;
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
    } on PrekeyMissingException {
      if (friendKey != null) _prekeyMissController.add(packet.senderIdHex);
    } catch (e) {
      debugPrint(
        'AEAD authentication/decryption failed for ${packet.msgIdHex}: $e',
      );
    }
  }

  /// Re-sends a deliveryAck when a sender retries a 1-to-1 packet we already received
  /// (e.g. our previous ACK was dropped over BLE), so the sender never gets stuck on "awaiting delivery".
  Future<void> _resendDeliveryAckForDuplicate(MeshPacket packet) async {
    final senderPubKey = await _peerKeyLookup(packet.senderIdHex) ??
        await _memberKeyLookup(packet.senderIdHex);
    if (senderPubKey == null) return;
    try {
      final env = RichPayloadEnvelope.decodeFromPlaintext(
        await _openDirectPacket(packet, senderPubKey),
      );
      if (_wantsAck(env)) {
        await _sendDeliveryAck(
          toUserId: packet.senderIdHex,
          toPublicKeyBytes: senderPubKey,
          ackedMsgIdHex: packet.msgIdHex,
        );
      }
    } catch (_) {}
  }

  /// With [carry], a receipt for a sender out of range travels back the way messages
  /// do: kept here and handed to passersby until it reaches them.
  Future<void> _sendDeliveryAck({
    required String toUserId,
    required Uint8List toPublicKeyBytes,
    required String ackedMsgIdHex,
    bool carry = false,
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
        try {
          await _transport.sendDirectPacket(
            targetUserId: toUserId,
            packetBytes: encoded,
          );
          return;
        } catch (_) {
          // They just walked away: fall through and let it be carried.
        }
      }
      if (!enableMultiHopRelay) return;
      final reached = _nearbyUserIds(me.userId);
      final sent = _transport.hasAnyNearbyPeers
          ? await _transport.broadcastPacket(
              packetBytes: encoded,
              excludeUserIds: {me.userId},
            )
          : 0;
      if (carry && ackPacket.initialTtl > 2) {
        await _dataMule?.acceptCustody(
          ackPacket,
          alreadySprayedPeers: sent > 0 ? reached : null,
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
    await _prekeyMissController.close();
    await _relayRewardController.close();
  }
}
