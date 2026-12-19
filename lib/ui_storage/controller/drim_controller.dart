import 'dart:async';
import 'dart:convert';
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

/// Result returned when scanning either a 1-to-1 Friend Pass or a Group Room Pass.
class QrScanOutcome {
  final PeerContact? peer;
  final GroupRoom? group;

  const QrScanOutcome.peer(this.peer) : group = null;
  const QrScanOutcome.group(this.group) : peer = null;
}

/// Application-wide state coordinator connecting UI, SQLite v3, Crypto, BLE Burst,
/// Phase 2 Multi-Hop Mesh Router, E2EE Groups, Avatars, and Store-and-Forward Outbox.
class DrimController extends ChangeNotifier {
  static const _kPrefFinish = 'equipped_finish_v1';
  static const _kPrefAvatar = 'local_avatar_b64_v1';
  static const _kPrefMultiHop = 'mesh_multihop_enabled_v1';
  static const _kPrefRelayed = 'mesh_relayed_count_v1';
  static const _kPrefSparks = 'drim_sparks_balance_v1';

  final DrimDatabase _db;
  final CryptoService _crypto;
  final BleTransportService _ble;
  late final MeshRouterService _router;

  bool _isBootstrapping = true;
  LocalIdentity? _identity;
  Uint8List? _localAvatarBytes;
  DrimFinish _activeFinish = DrimFinish.voltField;

  bool _multiHopEnabled = true;
  int _relayedCount = 0;
  int _sparkBalance = 25;
  double? _activeTransferProgress;

  List<PeerContact> _contacts = const [];
  List<GroupRoom> _groups = const [];
  List<NearbyBlePeer> _nearbyPeers = const [];
  DrimBleStateEvent _bleState = const DrimBleStateEvent(
    centralState: 'idle',
    peripheralState: 'idle',
    isScanning: false,
    isAdvertising: false,
  );

  String? _activeConversationKey;
  final Map<String, List<ChatMessage>> _messagesByConv = {};
  bool _flushingOutbox = false;

  StreamSubscription<List<NearbyBlePeer>>? _nearbySub;
  StreamSubscription<DrimBleStateEvent>? _stateSub;
  StreamSubscription<IncomingDecryptedMessage>? _incomingMsgSub;
  StreamSubscription<DeliveryReceiptEvent>? _ackSub;
  StreamSubscription<int>? _relayRewardSub;
  StreamSubscription<double>? _progressSub;
  Timer? _outboxTimer;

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
      groupKeyLookup: _db.getGroupSecretKey,
      enableMultiHopRelay: true,
      defaultTtl: 6,
    );
  }

  bool get isBootstrapping => _isBootstrapping;
  LocalIdentity? get identity => _identity;
  Uint8List? get localAvatarBytes => _localAvatarBytes;
  bool get isOnboarded => _identity != null;
  bool get usingHardwareKeychain => _crypto.usingHardwareKeychain;
  DrimFinish get activeFinish => _activeFinish;
  bool get multiHopEnabled => _multiHopEnabled;
  int get defaultTtl => _router.defaultTtl;
  int get relayedCount => _relayedCount;
  int get sparkBalance => _sparkBalance;
  double? get activeTransferProgress => _activeTransferProgress;

  List<PeerContact> get contacts => _contacts;
  List<GroupRoom> get groups => _groups;
  List<NearbyBlePeer> get nearbyPeers => _nearbyPeers;
  DrimBleStateEvent get bleState => _bleState;

  static String _convKey(String id, {required bool isGroup}) =>
      '${isGroup ? "g" : "p"}:${id.toLowerCase()}';

  List<ChatMessage> messagesForPeer(String peerUserId) =>
      _messagesByConv[_convKey(peerUserId, isGroup: false)] ?? const [];

  List<ChatMessage> messagesForGroup(String groupId) =>
      _messagesByConv[_convKey(groupId, isGroup: true)] ?? const [];

  NearbyBlePeer? nearbyStatusFor(String peerUserId) {
    return _ble.findNearbyPeer(peerUserId);
  }

  PeerContact? findContact(String userId) {
    final target = userId.toLowerCase();
    for (final c in _contacts) {
      if (c.userId == target) return c;
    }
    return null;
  }

  /// Populates realistic conversations (multi-day + 25-min time gap) ONLY when
  /// launched inside CI iOS Simulator with `--dart-define=DRIM_SCREENSHOT_TOUR=true`.
  Future<PeerContact> seedScreenshotTourData() async {
    if (_identity == null) {
      _identity = await _crypto.createIdentity(nickname: 'Martin');
    }
    final fakePeerKey = Uint8List.fromList(
      List<int>.generate(32, (i) => (i * 11 + 7) & 0xFF),
    );
    const peerId = '8f2c1a9044b1e7c2';
    await _db.upsertPeer(
      userId: peerId,
      nickname: 'Mint',
      publicKeyBytes: fakePeerKey,
    );

    const peer2Id = '41d9b02377a5c811';
    await _db.upsertPeer(
      userId: peer2Id,
      nickname: 'Ken',
      publicKeyBytes: Uint8List.fromList(
        List<int>.generate(32, (i) => (i * 19 + 3) & 0xFF),
      ),
    );

    final groupCreds =
        _crypto.generateGroupCredentials(groupName: 'Main Stage Squad');
    await _db.upsertGroup(
      groupId: groupCreds.groupId,
      name: groupCreds.groupName,
      secretKeyBytes: groupCreds.secretKeyBytes,
    );

    final now = DateTime.now();
    final todayBase = DateTime(now.year, now.month, now.day, 21, 5);
    final yesterdayBase = todayBase
        .subtract(const Duration(days: 1))
        .copyWith(hour: 19, minute: 40);

    final sampleMessages = <ChatMessage>[
      ChatMessage(
        msgId: 'aa00000000000001',
        conversationId: peerId,
        isOutgoing: false,
        body: 'พรุ่งนี้ไปเจอกันงานคอนเสิร์ตนะ ถ้าเน็ตล่มทักในนี้เลย',
        createdAt: yesterdayBase,
        status: ChatMessageStatus.delivered,
      ),
      ChatMessage(
        msgId: 'aa00000000000002',
        conversationId: peerId,
        isOutgoing: true,
        body: 'ได้เลย เปิด Bluetooth ไว้ก็คุยได้ตลอด',
        createdAt: yesterdayBase.add(const Duration(minutes: 1)),
        status: ChatMessageStatus.delivered,
      ),
      ChatMessage(
        msgId: 'aa00000000000003',
        conversationId: peerId,
        isOutgoing: false,
        body: 'ถึงหน้าเวทีฝั่งซ้ายแล้ว คนแน่นมากแต่สัญญาณชัดเลย',
        createdAt: todayBase,
        status: ChatMessageStatus.delivered,
      ),
      ChatMessage(
        msgId: 'aa00000000000004',
        conversationId: peerId,
        isOutgoing: false,
        body: 'อยู่แถวหน้าบูธซาวด์นะ',
        createdAt: todayBase.add(const Duration(minutes: 1)),
        status: ChatMessageStatus.delivered,
      ),
      // 27-minute gap -> triggers clean centered time separator (21:32)
      ChatMessage(
        msgId: 'aa00000000000005',
        conversationId: peerId,
        isOutgoing: true,
        kind: RichMessageKind.pin,
        spotLabel: 'Sound Booth',
        body: 'กำลังเดินเข้าไปหา อีก 2 นาทีถึง',
        hopCount: 2,
        createdAt: todayBase.add(const Duration(minutes: 27)),
        status: ChatMessageStatus.delivered,
      ),
    ];

    for (final m in sampleMessages) {
      await _db.insertMessage(m);
    }

    await _db.insertMessage(
      ChatMessage(
        msgId: 'bb00000000000001',
        conversationId: peer2Id,
        isOutgoing: false,
        body: 'เสร็จเพลงนี้แวะไปซื้อน้ำกัน',
        createdAt: todayBase.subtract(const Duration(minutes: 18)),
        status: ChatMessageStatus.delivered,
      ),
    );
    await _db.incrementUnread(peer2Id, isGroup: false);

    await _db.insertMessage(
      ChatMessage(
        msgId: 'cc00000000000001',
        conversationId: groupCreds.groupId,
        isGroup: true,
        isOutgoing: false,
        senderUserId: peerId,
        senderName: 'Mint',
        body: 'ใครมาถึงแล้วรวมตัวหน้าบูธซาวด์นะ',
        createdAt: todayBase.add(const Duration(minutes: 20)),
        status: ChatMessageStatus.delivered,
      ),
    );

    _nearbyPeers = [
      NearbyBlePeer(
        peripheralId: 'sim-mint-ble',
        userId: peerId,
        advName: 'DL-$peerId',
        rssi: -54,
        lastSeenAt: DateTime.now(),
      ),
      NearbyBlePeer(
        peripheralId: 'sim-ken-ble',
        userId: peer2Id,
        advName: 'DL-$peer2Id',
        rssi: -68,
        lastSeenAt: DateTime.now(),
      ),
    ];
    _bleState = const DrimBleStateEvent(
      centralState: 'poweredOn',
      peripheralState: 'poweredOn',
      isScanning: true,
      isAdvertising: true,
    );

    await _reloadConversation(peerId, isGroup: false);
    final mint = await _db.getPeerById(peerId);
    return mint!;
  }

  Future<void> bootstrap() async {
    try {
      await _db.initialize();
      final savedFinish = await _db.getPref(_kPrefFinish);
      _activeFinish = DrimFinish.fromId(savedFinish);

      final avRaw = await _db.getPref(_kPrefAvatar);
      if (avRaw != null && avRaw.isNotEmpty) {
        try {
          _localAvatarBytes = Uint8List.fromList(base64Decode(avRaw));
        } catch (_) {}
      }

      final mhRaw = await _db.getPref(_kPrefMultiHop);
      _multiHopEnabled = mhRaw == null ? true : mhRaw == '1';
      _router.enableMultiHopRelay = _multiHopEnabled;

      _relayedCount =
          int.tryParse((await _db.getPref(_kPrefRelayed)) ?? '') ?? 0;
      _sparkBalance =
          int.tryParse((await _db.getPref(_kPrefSparks)) ?? '') ?? 25;

      _identity = await _crypto.initialize();
      _contacts = await _db.getPeersWithLatestMessage();
      _groups = await _db.getGroupsWithLatestMessage();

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

  Future<void> setMultiHopEnabled(bool value) async {
    _multiHopEnabled = value;
    _router.enableMultiHopRelay = value;
    notifyListeners();
    await _db.setPref(_kPrefMultiHop, value ? '1' : '0');
  }

  Future<void> completeOnboarding(
    String nickname, {
    Uint8List? avatarBytes,
  }) async {
    final created = await _crypto.createIdentity(nickname: nickname);
    _identity = created;
    if (avatarBytes != null && avatarBytes.isNotEmpty) {
      _localAvatarBytes = avatarBytes;
      await _db.setPref(_kPrefAvatar, base64Encode(avatarBytes));
    }
    notifyListeners();
    await _startMeshStack(created);
  }

  /// Updates the user's profile avatar and syncs it encrypted over BLE to nearby friends.
  Future<void> updateProfileAvatar(Uint8List? jpegBytes) async {
    _localAvatarBytes = jpegBytes;
    notifyListeners();
    await _db.setPref(
      _kPrefAvatar,
      jpegBytes != null ? base64Encode(jpegBytes) : '',
    );
    unawaited(_broadcastProfileSyncToNearbyFriends());
  }

  Future<void> updateDisplayHandle(String nickname) async {
    final updated = await _crypto.updateDisplayHandle(nickname);
    _identity = updated;
    notifyListeners();
    unawaited(_broadcastProfileSyncToNearbyFriends());
  }

  Future<void> _broadcastProfileSyncToNearbyFriends() async {
    final me = _identity;
    if (me == null) return;
    final env = RichPayloadEnvelope(
      kind: RichMessageKind.profile,
      senderName: me.nickname,
      avatarBytes: _localAvatarBytes,
    );
    for (final friend in _contacts) {
      if (_ble.isUserNearby(friend.userId)) {
        try {
          await _router.sendDirectEnvelope(
            recipientUserId: friend.userId,
            recipientPublicKeyBytes: friend.publicKeyBytes,
            envelope: env,
          );
        } catch (_) {}
      }
    }
  }

  Future<void> _startMeshStack(LocalIdentity me) async {
    _nearbySub ??= _ble.nearbyPeersStream.listen((list) {
      final hadPeers = _nearbyPeers.isNotEmpty;
      _nearbyPeers = list;
      notifyListeners();
      if (list.isNotEmpty && !hadPeers) {
        unawaited(_flushQueuedOutbox());
      }
    });
    _stateSub ??= _ble.stateStream.listen((st) {
      _bleState = st;
      notifyListeners();
    });
    _incomingMsgSub ??=
        _router.incomingMessages.listen(_handleIncomingMessage);
    _ackSub ??= _router.deliveryReceipts.listen(_handleDeliveryReceipt);
    _relayRewardSub ??= _router.onPacketRelayed.listen((count) async {
      _relayedCount += count;
      _sparkBalance += count;
      notifyListeners();
      await _db.setPref(_kPrefRelayed, '$_relayedCount');
      await _db.setPref(_kPrefSparks, '$_sparkBalance');
    });
    _progressSub ??= _ble.transferProgressStream.listen((p) {
      _activeTransferProgress = p >= 0.995 ? null : p;
      notifyListeners();
    });
    _outboxTimer ??= Timer.periodic(
      const Duration(seconds: 10),
      (_) => _flushQueuedOutbox(),
    );

    _router.startListening();
    await _ble.start(localUserId: me.userId);
  }

  Future<void> refreshBleRadar() async {
    await _ble.refreshDiscovery();
    unawaited(_flushQueuedOutbox());
  }

  // MARK: - Pairing & Group Creation

  Future<GroupRoom> createGroupRoom(String groupName) async {
    final creds = _crypto.generateGroupCredentials(groupName: groupName);
    await _db.upsertGroup(
      groupId: creds.groupId,
      name: creds.groupName,
      secretKeyBytes: creds.secretKeyBytes,
    );
    _groups = await _db.getGroupsWithLatestMessage();
    notifyListeners();

    final room = await _db.getGroupById(creds.groupId);
    if (room == null) {
      throw StateError('Failed to load created group');
    }
    return room;
  }

  /// Processes either a `drimlink://pair?...` (Friend) or `drimlink://group?...` (Group) QR Pass.
  Future<QrScanOutcome> processScannedQr(String rawPayload) async {
    final me = _identity;
    if (me == null) {
      throw const FormatException('Create your pass first');
    }

    // 1. Check Group QR Pass
    final groupInvite = GroupQrInvite.tryParse(rawPayload);
    if (groupInvite != null) {
      await _db.upsertGroup(
        groupId: groupInvite.groupId,
        name: groupInvite.groupName,
        secretKeyBytes: groupInvite.secretKeyBytes,
      );
      _groups = await _db.getGroupsWithLatestMessage();
      notifyListeners();
      final joined = await _db.getGroupById(groupInvite.groupId);
      if (joined == null) {
        throw const FormatException('Could not save group pass');
      }
      return QrScanOutcome.group(joined);
    }

    // 2. Check 1-to-1 Friend QR Pass
    final peerInvite = PeerQrInvite.tryParse(rawPayload);
    if (peerInvite == null) {
      throw const FormatException('Not a valid DrimLink friend or group pass');
    }
    if (peerInvite.userId == me.userId) {
      throw const FormatException('Cannot pair with your own pass');
    }

    final validSignature = await _crypto.verifyInviteIntegrity(peerInvite);
    if (!validSignature) {
      throw const FormatException(
        'Key verification failed: ID does not match X25519 key',
      );
    }

    await _db.upsertPeer(
      userId: peerInvite.userId,
      nickname: peerInvite.nickname,
      publicKeyBytes: peerInvite.publicKeyBytes,
    );
    _contacts = await _db.getPeersWithLatestMessage();
    notifyListeners();

    final peer = await _db.getPeerById(peerInvite.userId);
    if (peer == null) {
      throw const FormatException('Could not load saved contact');
    }
    // Proactively sync our profile avatar if friend is nearby
    if (_localAvatarBytes != null && _ble.isUserNearby(peer.userId)) {
      unawaited(_broadcastProfileSyncToNearbyFriends());
    }
    return QrScanOutcome.peer(peer);
  }

  // MARK: - Conversation Lifecycle

  Future<void> openConversation(String id, {required bool isGroup}) async {
    final key = _convKey(id, isGroup: isGroup);
    _activeConversationKey = key;
    await _db.clearUnread(id, isGroup: isGroup);
    _messagesByConv[key] =
        await _db.getMessagesForConversation(id, isGroup: isGroup);
    await _refreshLists();
  }

  void closeConversation(String id, {required bool isGroup}) {
    final key = _convKey(id, isGroup: isGroup);
    if (_activeConversationKey == key) {
      _activeConversationKey = null;
    }
  }

  Future<void> deleteFriend(String peerUserId) async {
    final id = peerUserId.toLowerCase();
    await _db.deletePeerAndHistory(id);
    _messagesByConv.remove(_convKey(id, isGroup: false));
    await _refreshLists();
  }

  Future<void> deleteGroup(String groupId) async {
    final id = groupId.toLowerCase();
    await _db.deleteGroupAndHistory(id);
    _messagesByConv.remove(_convKey(id, isGroup: true));
    await _refreshLists();
  }

  // MARK: - Sending Messages, Photos, Stage Pins & SOS Alerts

  Future<void> sendToPeer({
    required PeerContact peer,
    RichMessageKind kind = RichMessageKind.text,
    String text = '',
    Uint8List? imageBytes,
    String? spotLabel,
  }) async {
    final me = _identity;
    if (me == null) return;

    final msg = ChatMessage(
      msgId: ByteCodec.toHex(MeshPacket.generateRandomMsgId()),
      conversationId: peer.userId,
      isGroup: false,
      isOutgoing: true,
      kind: kind,
      body: text.trim(),
      imageBytes: imageBytes,
      spotLabel: spotLabel,
      senderUserId: me.userId,
      senderName: me.nickname,
      createdAt: DateTime.now(),
      status: ChatMessageStatus.sending,
    );

    await _db.insertMessage(msg);
    await _reloadConversation(peer.userId, isGroup: false);
    await _transmitPeerMessage(peer: peer, message: msg);
  }

  Future<void> sendToGroup({
    required GroupRoom group,
    RichMessageKind kind = RichMessageKind.text,
    String text = '',
    Uint8List? imageBytes,
    String? spotLabel,
  }) async {
    final me = _identity;
    if (me == null) return;

    final msg = ChatMessage(
      msgId: ByteCodec.toHex(MeshPacket.generateRandomMsgId()),
      conversationId: group.groupId,
      isGroup: true,
      isOutgoing: true,
      kind: kind,
      body: text.trim(),
      imageBytes: imageBytes,
      spotLabel: spotLabel,
      senderUserId: me.userId,
      senderName: me.nickname,
      createdAt: DateTime.now(),
      status: ChatMessageStatus.sending,
    );

    await _db.insertMessage(msg);
    await _reloadConversation(group.groupId, isGroup: true);
    await _transmitGroupMessage(group: group, message: msg);
  }

  Future<void> retryMessage(ChatMessage message) async {
    if (!message.isOutgoing) return;
    await _db.updateMessageStatus(message.msgId, ChatMessageStatus.sending);
    await _reloadConversation(message.conversationId, isGroup: message.isGroup);

    if (message.isGroup) {
      final grp = await _db.getGroupById(message.conversationId);
      if (grp != null) {
        await _transmitGroupMessage(group: grp, message: message);
      }
    } else {
      final peer = await _db.getPeerById(message.conversationId);
      if (peer != null) {
        await _transmitPeerMessage(peer: peer, message: message);
      }
    }
  }

  Future<void> _transmitPeerMessage({
    required PeerContact peer,
    required ChatMessage message,
  }) async {
    final me = _identity;
    if (me == null) return;

    final envelope = RichPayloadEnvelope(
      kind: message.kind,
      text: message.body,
      senderName: me.nickname,
      imageBytes: message.imageBytes,
      spotLabel: message.spotLabel,
    );

    try {
      _activeTransferProgress = message.imageBytes != null ? 0.05 : null;
      notifyListeners();

      await _router.sendDirectEnvelope(
        recipientUserId: peer.userId,
        recipientPublicKeyBytes: peer.publicKeyBytes,
        envelope: envelope,
        existingMsgIdHex: message.msgId,
      );

      final key = _convKey(peer.userId, isGroup: false);
      final currentList = _messagesByConv[key] ?? const [];
      final alreadyDelivered = currentList.any(
        (m) =>
            m.msgId == message.msgId &&
            m.status == ChatMessageStatus.delivered,
      );
      if (!alreadyDelivered) {
        await _db.updateMessageStatus(message.msgId, ChatMessageStatus.sent);
      }
    } catch (e) {
      debugPrint('Queued message ${message.msgId} in Store-and-Forward outbox: $e');
      // Store-and-Forward: queue automatically for delivery when peer/mesh enters range
      await _db.updateMessageStatus(message.msgId, ChatMessageStatus.queued);
    } finally {
      _activeTransferProgress = null;
      await _reloadConversation(peer.userId, isGroup: false);
    }
  }

  Future<void> _transmitGroupMessage({
    required GroupRoom group,
    required ChatMessage message,
  }) async {
    final me = _identity;
    if (me == null) return;

    final envelope = RichPayloadEnvelope(
      kind: message.kind,
      text: message.body,
      senderName: me.nickname,
      imageBytes: message.imageBytes,
      spotLabel: message.spotLabel,
    );

    try {
      _activeTransferProgress = message.imageBytes != null ? 0.05 : null;
      notifyListeners();

      await _router.sendGroupEnvelope(
        groupId: group.groupId,
        groupSecretKeyBytes: group.secretKeyBytes,
        envelope: envelope,
        existingMsgIdHex: message.msgId,
      );
      await _db.updateMessageStatus(message.msgId, ChatMessageStatus.sent);
    } catch (e) {
      debugPrint('Queued group message ${message.msgId} in outbox: $e');
      await _db.updateMessageStatus(message.msgId, ChatMessageStatus.queued);
    } finally {
      _activeTransferProgress = null;
      await _reloadConversation(group.groupId, isGroup: true);
    }
  }

  Future<void> _flushQueuedOutbox() async {
    if (_flushingOutbox || _nearbyPeers.isEmpty) return;
    _flushingOutbox = true;
    try {
      final pending = await _db.getQueuedOutgoingMessages();
      for (final msg in pending) {
        if (_nearbyPeers.isEmpty) break;
        if (msg.isGroup) {
          final grp = await _db.getGroupById(msg.conversationId);
          if (grp != null) {
            await _transmitGroupMessage(group: grp, message: msg);
          }
        } else {
          final canSend = _ble.isUserNearby(msg.conversationId) ||
              (_multiHopEnabled && _ble.hasAnyNearbyPeers);
          if (!canSend) continue;
          final peer = await _db.getPeerById(msg.conversationId);
          if (peer != null) {
            await _transmitPeerMessage(peer: peer, message: msg);
          }
        }
      }
    } finally {
      _flushingOutbox = false;
    }
  }

  // MARK: - Incoming Packets & Receipts

  Future<void> _handleIncomingMessage(IncomingDecryptedMessage incoming) async {
    final env = incoming.envelope;
    final senderId = incoming.senderUserId.toLowerCase();

    // Sync peer avatar/nickname whenever present
    if (env.avatarBytes != null ||
        (env.senderName != null && env.senderName!.isNotEmpty)) {
      await _db.updatePeerProfile(
        userId: senderId,
        nickname: env.senderName,
        avatarBytes: env.avatarBytes,
      );
    }

    // Pure background profile sync packet -> refresh contact list silently
    if (env.kind == RichMessageKind.profile) {
      await _refreshLists();
      return;
    }

    final isGroup = incoming.groupId != null;
    final convId = (incoming.groupId ?? senderId).toLowerCase();
    final knownFriend = findContact(senderId);
    final resolvedName =
        env.senderName ?? knownFriend?.nickname ?? '#${senderId.substring(0, 6).toUpperCase()}';

    final chatMsg = ChatMessage(
      msgId: incoming.msgId,
      conversationId: convId,
      isGroup: isGroup,
      isOutgoing: false,
      kind: env.kind,
      body: env.text,
      imageBytes: env.imageBytes,
      spotLabel: env.spotLabel,
      senderUserId: senderId,
      senderName: resolvedName,
      hopCount: incoming.hopCount,
      createdAt: incoming.receivedAt,
      status: ChatMessageStatus.delivered,
    );

    await _db.insertMessage(chatMsg);
    final key = _convKey(convId, isGroup: isGroup);
    if (_activeConversationKey != key) {
      await _db.incrementUnread(convId, isGroup: isGroup);
    }
    await _reloadConversation(convId, isGroup: isGroup);
  }

  Future<void> _handleDeliveryReceipt(DeliveryReceiptEvent receipt) async {
    final peerId = receipt.fromUserId.toLowerCase();
    await _db.updateMessageStatus(
      receipt.acknowledgedMsgId,
      ChatMessageStatus.delivered,
      hopCount: receipt.hopCount,
    );
    await _reloadConversation(peerId, isGroup: false);
  }

  Future<void> _reloadConversation(String id, {required bool isGroup}) async {
    final key = _convKey(id, isGroup: isGroup);
    if (_activeConversationKey == key || _messagesByConv.containsKey(key)) {
      _messagesByConv[key] =
          await _db.getMessagesForConversation(id, isGroup: isGroup);
    }
    await _refreshLists();
  }

  Future<void> _refreshLists() async {
    _contacts = await _db.getPeersWithLatestMessage();
    _groups = await _db.getGroupsWithLatestMessage();
    notifyListeners();
  }

  @override
  void dispose() {
    _outboxTimer?.cancel();
    _nearbySub?.cancel();
    _stateSub?.cancel();
    _incomingMsgSub?.cancel();
    _ackSub?.cancel();
    _relayRewardSub?.cancel();
    _progressSub?.cancel();
    _router.dispose();
    _ble.dispose();
    super.dispose();
  }
}
