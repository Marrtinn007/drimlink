import 'dart:async';
import 'package:drimlink_ble/drimlink_ble.dart';
import 'package:flutter/foundation.dart';

import '../../ble_transport/ble_transport_service.dart';
import '../../identity_crypto/crypto_service.dart';
import '../../identity_crypto/identity_models.dart';
import '../../identity_crypto/key_storage.dart';
import '../../mesh_router/mesh_packet.dart';
import '../../mesh_router/mesh_router_service.dart';
import '../storage/drim_database.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';

/// Application-wide state coordinator connecting UI, SQLite, Crypto, BLE, and Mesh Router.
class DrimController extends ChangeNotifier {
  static const _kPrefFinish = 'equipped_finish_v1';

  final DrimDatabase _db;
  final CryptoService _crypto;
  final BleTransportService _ble;
  late final MeshRouterService _router;

  bool _isBootstrapping = true;
  LocalIdentity? _identity;
  DrimFinish _activeFinish = DrimFinish.voltField;
  List<PeerContact> _contacts = const [];
  List<NearbyBlePeer> _nearbyPeers = const [];
  DrimBleStateEvent _bleState = const DrimBleStateEvent(
    centralState: 'idle',
    peripheralState: 'idle',
    isScanning: false,
    isAdvertising: false,
  );

  String? _activeOpenChatPeerId;
  final Map<String, List<ChatMessage>> _messagesByPeer = {};

  StreamSubscription<List<NearbyBlePeer>>? _nearbySub;
  StreamSubscription<DrimBleStateEvent>? _stateSub;
  StreamSubscription<IncomingDecryptedMessage>? _incomingMsgSub;
  StreamSubscription<DeliveryReceiptEvent>? _ackSub;

  DrimController({
    DrimDatabase? database,
    CryptoService? cryptoService,
    BleTransportService? bleTransport,
  })  : _db = database ?? DrimDatabase(),
        _crypto = cryptoService ?? CryptoService(keyStorage: SecureKeyStorage()),
        _ble = bleTransport ?? BleTransportService() {
    _router = MeshRouterService(
      crypto: _crypto,
      transport: _ble,
      peerKeyLookup: _db.getPeerPublicKey,
      enableMultiHopRelay: false, // Phase 1 MVP: Direct 2-Device E2EE
      defaultTtl: 1,
    );
  }

  bool get isBootstrapping => _isBootstrapping;
  LocalIdentity? get identity => _identity;
  bool get isOnboarded => _identity != null;
  bool get usingHardwareKeychain => _crypto.usingHardwareKeychain;
  DrimFinish get activeFinish => _activeFinish;
  List<PeerContact> get contacts => _contacts;
  List<NearbyBlePeer> get nearbyPeers => _nearbyPeers;
  DrimBleStateEvent get bleState => _bleState;

  List<ChatMessage> messagesFor(String peerUserId) {
    return _messagesByPeer[peerUserId.toLowerCase()] ?? const [];
  }

  NearbyBlePeer? nearbyStatusFor(String peerUserId) {
    return _ble.findNearbyPeer(peerUserId);
  }

  Future<void> bootstrap() async {
    try {
      await _db.initialize();
      final savedFinish = await _db.getPref(_kPrefFinish);
      _activeFinish = DrimFinish.fromId(savedFinish);
      _identity = await _crypto.initialize();
      _contacts = await _db.getPeersWithLatestMessage();

      if (_identity != null) {
        await _startMeshStack(_identity!);
      }
    } finally {
      _isBootstrapping = false;
      notifyListeners();
    }
  }

  Future<void> selectFinish(DrimFinish finish) async {
    if (_activeFinish == finish) return;
    _activeFinish = finish;
    notifyListeners();
    await _db.setPref(_kPrefFinish, finish.id);
  }

  Future<void> completeOnboarding(String nickname) async {
    final created = await _crypto.createIdentity(nickname: nickname);
    _identity = created;
    notifyListeners();
    await _startMeshStack(created);
  }

  Future<void> _startMeshStack(LocalIdentity me) async {
    _nearbySub ??= _ble.nearbyPeersStream.listen((list) {
      _nearbyPeers = list;
      notifyListeners();
    });
    _stateSub ??= _ble.stateStream.listen((st) {
      _bleState = st;
      notifyListeners();
    });
    _incomingMsgSub ??= _router.incomingMessages.listen(_handleIncomingMessage);
    _ackSub ??= _router.deliveryReceipts.listen(_handleDeliveryReceipt);

    _router.startListening();
    await _ble.start(localUserId: me.userId);
  }

  Future<void> refreshBleRadar() async {
    await _ble.refreshDiscovery();
  }

  /// Validates and saves a friend scanned from a DrimLink QR code.
  Future<PeerContact> addFriendFromQrPayload(String rawPayload) async {
    final me = _identity;
    if (me == null) {
      throw const FormatException('Create your pass first');
    }

    final invite = PeerQrInvite.tryParse(rawPayload);
    if (invite == null) {
      throw const FormatException('Not a valid DrimLink pass QR code');
    }
    if (invite.userId == me.userId) {
      throw const FormatException('Cannot pair with your own pass');
    }

    final validSignature = await _crypto.verifyInviteIntegrity(invite);
    if (!validSignature) {
      throw const FormatException(
        'Key verification failed: ID does not match X25519 key',
      );
    }

    await _db.upsertPeer(
      userId: invite.userId,
      nickname: invite.nickname,
      publicKeyBytes: invite.publicKeyBytes,
    );
    _contacts = await _db.getPeersWithLatestMessage();
    notifyListeners();

    final peer = await _db.getPeerById(invite.userId);
    if (peer == null) {
      throw const FormatException('Could not load saved contact');
    }
    return peer;
  }

  Future<void> openChat(String peerUserId) async {
    final id = peerUserId.toLowerCase();
    _activeOpenChatPeerId = id;
    await _db.clearUnread(id);
    _messagesByPeer[id] = await _db.getMessagesForPeer(id);
    _contacts = await _db.getPeersWithLatestMessage();
    notifyListeners();
  }

  void closeChat(String peerUserId) {
    if (_activeOpenChatPeerId == peerUserId.toLowerCase()) {
      _activeOpenChatPeerId = null;
    }
  }

  Future<void> deleteFriend(String peerUserId) async {
    final id = peerUserId.toLowerCase();
    await _db.deletePeerAndHistory(id);
    _messagesByPeer.remove(id);
    _contacts = await _db.getPeersWithLatestMessage();
    notifyListeners();
  }

  Future<void> sendChatMessage({
    required PeerContact peer,
    required String text,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty) return;

    final msgId = ByteCodec.toHex(MeshPacket.generateRandomMsgId());
    final outgoing = ChatMessage(
      msgId: msgId,
      peerUserId: peer.userId,
      isOutgoing: true,
      body: clean,
      createdAt: DateTime.now(),
      status: ChatMessageStatus.sending,
    );

    await _db.insertMessage(outgoing);
    await _reloadChatAndContacts(peer.userId);

    await _transmitOutgoing(peer: peer, message: outgoing);
  }

  Future<void> retryFailedMessage({
    required PeerContact peer,
    required ChatMessage message,
  }) async {
    if (!message.isOutgoing) return;
    await _db.updateMessageStatus(message.msgId, ChatMessageStatus.sending);
    await _reloadChatAndContacts(peer.userId);
    await _transmitOutgoing(peer: peer, message: message);
  }

  Future<void> _transmitOutgoing({
    required PeerContact peer,
    required ChatMessage message,
  }) async {
    try {
      await _router.sendEncryptedChat(
        recipientUserId: peer.userId,
        recipientPublicKeyBytes: peer.publicKeyBytes,
        plaintext: message.body,
        existingMsgIdHex: message.msgId,
      );
      final currentList = _messagesByPeer[peer.userId] ?? const [];
      final alreadyDelivered = currentList.any(
        (m) =>
            m.msgId == message.msgId &&
            m.status == ChatMessageStatus.delivered,
      );
      if (!alreadyDelivered) {
        await _db.updateMessageStatus(message.msgId, ChatMessageStatus.sent);
      }
    } catch (e) {
      debugPrint('BLE send error to ${peer.userId}: $e');
      await _db.updateMessageStatus(message.msgId, ChatMessageStatus.failed);
    }
    await _reloadChatAndContacts(peer.userId);
  }

  Future<void> _handleIncomingMessage(IncomingDecryptedMessage incoming) async {
    final peerId = incoming.senderUserId.toLowerCase();
    final chatMsg = ChatMessage(
      msgId: incoming.msgId,
      peerUserId: peerId,
      isOutgoing: false,
      body: incoming.plaintext,
      createdAt: incoming.receivedAt,
      status: ChatMessageStatus.delivered,
    );

    await _db.insertMessage(chatMsg);
    if (_activeOpenChatPeerId != peerId) {
      await _db.incrementUnread(peerId);
    }
    await _reloadChatAndContacts(peerId);
  }

  Future<void> _handleDeliveryReceipt(DeliveryReceiptEvent receipt) async {
    final peerId = receipt.fromUserId.toLowerCase();
    await _db.updateMessageStatus(
      receipt.acknowledgedMsgId,
      ChatMessageStatus.delivered,
    );
    await _reloadChatAndContacts(peerId);
  }

  Future<void> _reloadChatAndContacts(String peerUserId) async {
    final id = peerUserId.toLowerCase();
    if (_activeOpenChatPeerId == id || _messagesByPeer.containsKey(id)) {
      _messagesByPeer[id] = await _db.getMessagesForPeer(id);
    }
    _contacts = await _db.getPeersWithLatestMessage();
    notifyListeners();
  }

  @override
  void dispose() {
    _nearbySub?.cancel();
    _stateSub?.cancel();
    _incomingMsgSub?.cancel();
    _ackSub?.cancel();
    _router.dispose();
    _ble.dispose();
    super.dispose();
  }
}
