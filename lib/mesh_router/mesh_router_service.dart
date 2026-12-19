import 'dart:async';
import 'package:flutter/foundation.dart';

import '../ble_transport/ble_transport_service.dart';
import '../identity_crypto/crypto_service.dart';
import '../identity_crypto/identity_models.dart';
import 'dedup_cache.dart';
import 'mesh_packet.dart';

/// Callback signature resolving a known friend's 32-byte X25519 public key by User ID.
typedef PeerPublicKeyLookup = Future<Uint8List?> Function(String userId);

class IncomingDecryptedMessage {
  final String msgId;
  final String senderUserId;
  final String plaintext;
  final DateTime receivedAt;

  const IncomingDecryptedMessage({
    required this.msgId,
    required this.senderUserId,
    required this.plaintext,
    required this.receivedAt,
  });
}

class DeliveryReceiptEvent {
  final String acknowledgedMsgId;
  final String fromUserId;
  final DateTime receivedAt;

  const DeliveryReceiptEvent({
    required this.acknowledgedMsgId,
    required this.fromUserId,
    required this.receivedAt,
  });
}

/// Coordinates packet encryption, deduplication, direct BLE delivery (Phase 1),
/// and multi-hop TTL forwarding (Phase 2 ready).
class MeshRouterService {
  final CryptoService _crypto;
  final BleTransportService _transport;
  final PeerPublicKeyLookup _peerKeyLookup;
  final SeenMessageCache _seenCache;

  /// Phase 1: Direct P2P (`enableMultiHopRelay = false`, `defaultTtl = 1`).
  /// Phase 2: Flip `enableMultiHopRelay = true` & `defaultTtl = 5`.
  final bool enableMultiHopRelay;
  final int defaultTtl;

  final StreamController<IncomingDecryptedMessage> _messageController =
      StreamController<IncomingDecryptedMessage>.broadcast();
  final StreamController<DeliveryReceiptEvent> _ackController =
      StreamController<DeliveryReceiptEvent>.broadcast();

  StreamSubscription<Uint8List>? _packetSub;

  MeshRouterService({
    required CryptoService crypto,
    required BleTransportService transport,
    required PeerPublicKeyLookup peerKeyLookup,
    SeenMessageCache? seenCache,
    this.enableMultiHopRelay = false,
    this.defaultTtl = 1,
  })  : _crypto = crypto,
        _transport = transport,
        _peerKeyLookup = peerKeyLookup,
        _seenCache = seenCache ?? SeenMessageCache();

  Stream<IncomingDecryptedMessage> get incomingMessages =>
      _messageController.stream;
  Stream<DeliveryReceiptEvent> get deliveryReceipts => _ackController.stream;

  void startListening() {
    _packetSub ??= _transport.incomingPacketsStream.listen(_onRawPacketReceived);
  }

  /// Encrypts [plaintext] end-to-end for [recipientUserId] and sends over BLE.
  /// Returns the generated 16-char hex `msgId`.
  Future<String> sendEncryptedChat({
    required String recipientUserId,
    required Uint8List recipientPublicKeyBytes,
    required String plaintext,
    String? existingMsgIdHex,
  }) async {
    final me = _crypto.currentIdentity;
    if (me == null) {
      throw StateError('Identity not initialized');
    }

    final msgIdBytes = existingMsgIdHex != null
        ? ByteCodec.fromHex(existingMsgIdHex)
        : MeshPacket.generateRandomMsgId();
    final msgIdHex = ByteCodec.toHex(msgIdBytes);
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
      plaintext: plaintext,
      recipientUserId: recipientUserId,
      recipientPublicKeyBytes: recipientPublicKeyBytes,
      aad: aad,
    );

    final packet = MeshPacket(
      packetType: MeshPacketType.chat,
      ttl: defaultTtl,
      msgIdBytes: msgIdBytes,
      senderIdBytes: senderIdBytes,
      recipientIdBytes: recipientIdBytes,
      nonce: encrypted.nonce,
      mac: encrypted.mac,
      ciphertext: encrypted.ciphertext,
    );

    _seenCache.markIfNew(msgIdHex);
    final encoded = packet.encode();

    if (enableMultiHopRelay && !_transport.isUserNearby(recipientUserId)) {
      final sent = await _transport.broadcastPacket(
        packetBytes: encoded,
        excludeUserIds: {me.userId},
      );
      if (sent == 0) {
        throw StateError('No nearby DrimLink nodes in range to relay.');
      }
    } else {
      await _transport.sendDirectPacket(
        targetUserId: recipientUserId,
        packetBytes: encoded,
      );
    }

    return msgIdHex;
  }

  Future<void> _onRawPacketReceived(Uint8List rawBytes) async {
    final me = _crypto.currentIdentity;
    if (me == null) return;

    final packet = MeshPacket.tryDecode(rawBytes);
    if (packet == null) return;

    // Drop duplicates immediately (prevents replay & mesh storms)
    if (!_seenCache.markIfNew(packet.msgIdHex)) {
      return;
    }

    // Ignore packets originating from ourselves
    if (packet.senderIdHex == me.userId) {
      return;
    }

    // Case 1: Packet is addressed to us -> Authenticate & Decrypt
    if (packet.recipientIdHex == me.userId) {
      await _handlePacketForMe(packet);
      return;
    }

    // Case 2: Addressed to another node (Phase 2 Multi-Hop Relay hook)
    if (enableMultiHopRelay && packet.ttl > 1) {
      final relayed = packet.decrementTtl();
      await _transport.broadcastPacket(
        packetBytes: relayed.encode(),
        excludeUserIds: {me.userId, packet.senderIdHex},
      );
    }
  }

  Future<void> _handlePacketForMe(MeshPacket packet) async {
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
        _messageController.add(
          IncomingDecryptedMessage(
            msgId: packet.msgIdHex,
            senderUserId: packet.senderIdHex,
            plaintext: clearText,
            receivedAt: DateTime.now(),
          ),
        );
        // Send authenticated E2EE delivery receipt back to sender (best-effort)
        unawaited(_sendDeliveryAck(
          toUserId: packet.senderIdHex,
          toPublicKeyBytes: senderPubKey,
          ackedMsgIdHex: packet.msgIdHex,
        ));
      } else if (packet.packetType == MeshPacketType.deliveryAck) {
        if (clearText.length == 16) {
          _ackController.add(
            DeliveryReceiptEvent(
              acknowledgedMsgId: clearText.toLowerCase(),
              fromUserId: packet.senderIdHex,
              receivedAt: DateTime.now(),
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('AEAD authentication/decryption failed for ${packet.msgIdHex}: $e');
    }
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
      final ackPacket = MeshPacket(
        packetType: MeshPacketType.deliveryAck,
        ttl: defaultTtl,
        msgIdBytes: ackPacketId,
        senderIdBytes: me.userIdBytes,
        recipientIdBytes: ByteCodec.fromHex(toUserId),
        nonce: encrypted.nonce,
        mac: encrypted.mac,
        ciphertext: encrypted.ciphertext,
      );
      _seenCache.markIfNew(ackPacket.msgIdHex);
      await _transport.sendDirectPacket(
        targetUserId: toUserId,
        packetBytes: ackPacket.encode(),
      );
    } catch (_) {
      // Delivery receipt is best-effort; never disrupt incoming message flow
    }
  }

  Future<void> dispose() async {
    await _packetSub?.cancel();
    await _messageController.close();
    await _ackController.close();
  }
}
