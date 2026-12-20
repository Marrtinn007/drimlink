import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:drimlink_ble/drimlink_ble.dart';
import 'package:flutter/foundation.dart';

import '../../ble_transport/ble_transport_service.dart';
import '../../identity_crypto/crypto_service.dart';
import '../../identity_crypto/identity_models.dart';
import '../../identity_crypto/key_storage.dart';
import '../../mesh_router/data_mule_service.dart';
import '../../mesh_router/mesh_packet.dart';
import '../../mesh_router/mesh_router_service.dart';
import '../storage/drim_database.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';
import 'notification_policy.dart';

/// Result returned when scanning either a 1-to-1 Friend Pass or a Group Room Pass.
class QrScanOutcome {
  final PeerContact? peer;
  final GroupRoom? group;

  const QrScanOutcome.peer(this.peer) : group = null;
  const QrScanOutcome.group(this.group) : peer = null;
}

/// Application-wide state coordinator connecting UI, SQLite v4, Crypto, BLE Burst,
/// Phase 3 Data Mule Custody Buffer, Background Local Notifications, E2EE Groups & Cancel/Unsend.
class DrimController extends ChangeNotifier {
  static const _kPrefFinish = 'equipped_finish_v1';
  static const _kPrefAvatar = 'local_avatar_b64_v1';
  static const _kPrefMultiHop = 'mesh_multihop_enabled_v1';
  static const _kPrefBleReceive = 'ble_receive_enabled_v1';
  static const _kPrefRelayed = 'mesh_relayed_count_v1';
  static const _kPrefSparks = 'drim_sparks_balance_v1';

  final DrimDatabase _db;
  final CryptoService _crypto;
  final BleTransportService _ble;
  late final DataMuleService _dataMule;
  late final MeshRouterService _router;

  bool _isBootstrapping = true;
  LocalIdentity? _identity;
  Uint8List? _localAvatarBytes;
  DrimFinish _activeFinish = DrimFinish.voltField;

  bool _bleReceiveEnabled = true;
  bool _multiHopEnabled = true;
  bool _reduceTransparency = false;
  bool _reduceMotion = false;
  int _relayedCount = 0;
  int _sparkBalance = 25;
  double? _activeTransferProgress;

  List<PeerContact> _contacts = const [];
  List<GroupRoom> _groups = const [];
  List<NearbyBlePeer> _nearbyPeers = const [];
  Set<String> _lastKnownNearbyIds = const {};
  DrimBleStateEvent _bleState = const DrimBleStateEvent(
    centralState: 'idle',
    peripheralState: 'idle',
    isScanning: false,
    isAdvertising: false,
  );

  String? _activeConversationKey;
  final Map<String, List<ChatMessage>> _messagesByConv = {};
  final Map<String, List<GroupMember>> _membersByGroup = {};
  final Map<String, Map<String, int>> _groupReadCountsByGroup = {};
  final Map<String, String> _lastReadSentByConv = {};
  final Set<String> _cancelledMsgIds = {};
  final Map<String, DateTime> _lastGroupHelloAt = {};
  final StreamController<String> _groupDisbandedController =
      StreamController<String>.broadcast();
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
    _dataMule = DataMuleService(
      storage: SqfliteCustodyStorage(_db),
      enabled: true,
    );
    _router = MeshRouterService(
      crypto: _crypto,
      transport: _ble,
      peerKeyLookup: _db.getPeerPublicKey,
      groupKeyLookup: _db.getGroupSecretKey,
      dataMule: _dataMule,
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
  bool get bleReceiveEnabled => _bleReceiveEnabled;
  bool get multiHopEnabled => _multiHopEnabled;
  bool get reduceTransparency => _reduceTransparency;
  bool get reduceMotion => _reduceMotion;
  int get defaultTtl => _router.defaultTtl;
  int get relayedCount => _relayedCount;
  int get custodyCount => _dataMule.cachedCount;
  int get sparkBalance => _sparkBalance;
  double? get activeTransferProgress => _activeTransferProgress;
  DrimLinkBle get nativePlatform => _ble.nativePlatform;
  Stream<String> get groupDisbandedStream => _groupDisbandedController.stream;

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

  List<GroupMember> membersForGroup(String groupId) {
    final gId = groupId.toLowerCase();
    final cached = _membersByGroup[gId] ?? const [];
    final me = _identity;
    if (me == null) return cached;

    final myId = me.userId.toLowerCase();
    GroupMember? existingSelf;
    final others = <GroupMember>[];
    for (final m in cached) {
      if (m.userId.toLowerCase() == myId) {
        existingSelf = m;
      } else {
        others.add(m);
      }
    }

    final now = DateTime.now();
    final selfMember = GroupMember(
      groupId: gId,
      userId: me.userId,
      nickname: me.nickname,
      avatarBytes: _localAvatarBytes,
      joinedAt: existingSelf?.joinedAt ?? now,
      lastSeenAt: now,
    );
    return [selfMember, ...others];
  }

  int groupReadCountFor(String groupId, String msgId) =>
      (_groupReadCountsByGroup[groupId.toLowerCase()]?[msgId.toLowerCase()]) ??
      0;

  bool isMemberOnline(String userId) {
    final me = _identity;
    if (me != null && userId.toLowerCase() == me.userId.toLowerCase()) {
      return true;
    }
    return _ble.isUserNearby(userId);
  }

  int onlineMemberCount(String groupId) {
    final members = membersForGroup(groupId);
    if (members.isEmpty) return _ble.hasAnyNearbyPeers ? 1 : 0;
    return members.where((m) => isMemberOnline(m.userId)).length;
  }

  /// Counts reachable group members excluding the current user (used for green online dot).
  int otherOnlineMemberCount(String groupId) {
    final myId = _identity?.userId.toLowerCase();
    final members = membersForGroup(groupId);
    return members
        .where(
          (m) =>
              (myId == null || m.userId.toLowerCase() != myId) &&
              _ble.isUserNearby(m.userId),
        )
        .length;
  }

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
  Future<({PeerContact peer, GroupRoom group})> seedScreenshotTourData() async {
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

    final groupCreds = _crypto.generateGroupCredentials(
      groupName: 'Main Stage Squad',
      creatorId: _identity!.userId,
    );
    await _db.upsertGroup(
      groupId: groupCreds.groupId,
      name: groupCreds.groupName,
      secretKeyBytes: groupCreds.secretKeyBytes,
      creatorId: groupCreds.creatorId,
    );
    await _db.upsertGroupMember(
      groupId: groupCreds.groupId,
      userId: _identity!.userId,
      nickname: _identity!.nickname,
    );
    await _db.upsertGroupMember(
      groupId: groupCreds.groupId,
      userId: peerId,
      nickname: 'Mint',
    );
    await _db.upsertGroupMember(
      groupId: groupCreds.groupId,
      userId: peer2Id,
      nickname: 'Ken',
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
      ChatMessage(
        msgId: 'aa00000000000005',
        conversationId: peerId,
        isOutgoing: true,
        kind: RichMessageKind.pin,
        spotLabel: 'Sound Booth',
        body: 'กำลังเดินเข้าไปหา อีก 2 นาทีถึง',
        hopCount: 2,
        createdAt: todayBase.add(const Duration(minutes: 27)),
        status: ChatMessageStatus.read,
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
        msgId: 'cc00000000000000',
        conversationId: groupCreds.groupId,
        isGroup: true,
        isOutgoing: false,
        kind: RichMessageKind.system,
        body: 'Mint เข้าร่วมกลุ่ม',
        createdAt: todayBase.add(const Duration(minutes: 15)),
        status: ChatMessageStatus.delivered,
      ),
    );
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
    await _db.insertMessage(
      ChatMessage(
        msgId: 'cc00000000000002',
        conversationId: groupCreds.groupId,
        isGroup: true,
        isOutgoing: true,
        senderUserId: _identity!.userId,
        senderName: _identity!.nickname,
        body: 'โอเค กำลังเดินไปครับ',
        createdAt: todayBase.add(const Duration(minutes: 22)),
        status: ChatMessageStatus.delivered,
      ),
    );

    await _db.recordGroupReadReceipt(
      groupId: groupCreds.groupId,
      upToMsgId: 'cc00000000000002',
      readerUserId: peerId,
      readAt: todayBase.add(const Duration(minutes: 23)),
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
    await _reloadConversation(groupCreds.groupId, isGroup: true);
    _membersByGroup[groupCreds.groupId.toLowerCase()] =
        await _db.getGroupMembers(groupCreds.groupId);
    _groupReadCountsByGroup[groupCreds.groupId.toLowerCase()] =
        await _db.getGroupReadCounts(groupCreds.groupId);
    final mint = await _db.getPeerById(peerId);
    final grp = await _db.getGroupById(groupCreds.groupId);
    return (peer: mint!, group: grp!);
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

      final bleRxRaw = await _db.getPref(_kPrefBleReceive);
      _bleReceiveEnabled = bleRxRaw == null ? true : bleRxRaw == '1';

      final mhRaw = await _db.getPref(_kPrefMultiHop);
      _multiHopEnabled = mhRaw == null ? true : mhRaw == '1';
      _router.enableMultiHopRelay = _multiHopEnabled;
      _dataMule.enabled = _multiHopEnabled;
      await _dataMule.refreshCount();

      _relayedCount =
          int.tryParse((await _db.getPref(_kPrefRelayed)) ?? '') ?? 0;
      _sparkBalance =
          int.tryParse((await _db.getPref(_kPrefSparks)) ?? '') ?? 25;

      _identity = await _crypto.initialize();
      _contacts = await _db.getPeersWithLatestMessage();
      _groups = await _db.getGroupsWithLatestMessage();
      final me = _identity;
      for (final g in _groups) {
        if (me != null) {
          await _db.upsertGroupMember(
            groupId: g.groupId,
            userId: me.userId,
            nickname: me.nickname,
            avatarBytes: _localAvatarBytes,
          );
        }
        _membersByGroup[g.groupId.toLowerCase()] =
            await _db.getGroupMembers(g.groupId);
      }

      if (_identity != null) {
        await _startMeshStack(_identity!);
        unawaited(_ble.nativePlatform.requestNotificationPermission());
      }
      unawaited(refreshUiPreferences());
    } finally {
      _isBootstrapping = false;
      notifyListeners();
    }
  }

  Future<void> refreshUiPreferences() async {
    final prefs = await _ble.nativePlatform.getUiPreferences();
    if (prefs.reduceTransparency != _reduceTransparency ||
        prefs.reduceMotion != _reduceMotion) {
      _reduceTransparency = prefs.reduceTransparency;
      _reduceMotion = prefs.reduceMotion;
      notifyListeners();
    }
  }

  Future<void> selectFinish(DrimFinish finish) async {
    if (_activeFinish == finish) return;
    _activeFinish = finish;
    notifyListeners();
    await _db.setPref(_kPrefFinish, finish.id);
  }

  Future<void> setBleReceiveEnabled(bool value) async {
    if (_bleReceiveEnabled == value) return;
    _bleReceiveEnabled = value;
    notifyListeners();
    await _db.setPref(_kPrefBleReceive, value ? '1' : '0');

    final me = _identity;
    if (me == null) return;
    if (value) {
      await _ble.start(localUserId: me.userId);
      unawaited(_flushQueuedOutbox());
    } else {
      _nearbyPeers = const [];
      await _ble.stop();
      notifyListeners();
    }
  }

  Future<void> setMultiHopEnabled(bool value) async {
    _multiHopEnabled = value;
    _router.enableMultiHopRelay = value;
    _dataMule.enabled = value;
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
    unawaited(_ble.nativePlatform.requestNotificationPermission());
  }

  /// Updates the user's profile avatar and syncs it encrypted over BLE to nearby friends.
  Future<void> updateProfileAvatar(Uint8List? jpegBytes) async {
    _localAvatarBytes = jpegBytes;
    notifyListeners();
    await _db.setPref(
      _kPrefAvatar,
      jpegBytes != null ? base64Encode(jpegBytes) : '',
    );
    await _syncSelfAcrossGroupRosters();
    unawaited(_broadcastProfileSyncToNearbyFriends());
  }

  Future<void> updateDisplayHandle(String nickname) async {
    final updated = await _crypto.updateDisplayHandle(nickname);
    _identity = updated;
    notifyListeners();
    await _syncSelfAcrossGroupRosters();
    unawaited(_broadcastProfileSyncToNearbyFriends());
  }

  Future<void> _syncSelfAcrossGroupRosters() async {
    final me = _identity;
    if (me == null) return;
    for (final g in _groups) {
      await _db.upsertGroupMember(
        groupId: g.groupId,
        userId: me.userId,
        nickname: me.nickname,
        avatarBytes: _localAvatarBytes,
      );
      _membersByGroup[g.groupId.toLowerCase()] =
          await _db.getGroupMembers(g.groupId);
    }
    notifyListeners();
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
      final newIds = list
          .map((p) => p.userId?.toLowerCase() ?? p.peripheralId)
          .toSet();
      final hasNewPeer = newIds.any((id) => !_lastKnownNearbyIds.contains(id));
      _lastKnownNearbyIds = newIds;
      _nearbyPeers = list;
      notifyListeners();
      if (hasNewPeer && list.isNotEmpty) {
        unawaited(_router.onNearbyPeersChanged(list));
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
      const Duration(seconds: 5),
      (_) {
        if (!_bleReceiveEnabled) return;
        unawaited(_ble.syncConnectedPeers());
        unawaited(_router.onNearbyPeersChanged(_nearbyPeers));
        unawaited(_flushQueuedOutbox());
      },
    );

    _router.startListening();
    if (_bleReceiveEnabled) {
      await _ble.start(localUserId: me.userId);
    }
  }

  Future<void> refreshBleRadar() async {
    if (!_bleReceiveEnabled) return;
    await _ble.refreshDiscovery();
    unawaited(_router.onNearbyPeersChanged(_nearbyPeers));
    unawaited(_flushQueuedOutbox());
  }

  // MARK: - Pairing & Group Creation

  Future<GroupRoom> createGroupRoom(String groupName) async {
    final me = _identity;
    final creds = _crypto.generateGroupCredentials(
      groupName: groupName,
      creatorId: me?.userId,
    );
    await _db.upsertGroup(
      groupId: creds.groupId,
      name: creds.groupName,
      secretKeyBytes: creds.secretKeyBytes,
      creatorId: creds.creatorId,
    );
    if (me != null) {
      await _db.upsertGroupMember(
        groupId: creds.groupId,
        userId: me.userId,
        nickname: me.nickname,
        avatarBytes: _localAvatarBytes,
      );
      _membersByGroup[creds.groupId.toLowerCase()] =
          await _db.getGroupMembers(creds.groupId);
    }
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
        creatorId: groupInvite.creatorId,
      );
      await _db.upsertGroupMember(
        groupId: groupInvite.groupId,
        userId: me.userId,
        nickname: me.nickname,
        avatarBytes: _localAvatarBytes,
      );
      _membersByGroup[groupInvite.groupId.toLowerCase()] =
          await _db.getGroupMembers(groupInvite.groupId);
      _groups = await _db.getGroupsWithLatestMessage();
      notifyListeners();

      final joined = await _db.getGroupById(groupInvite.groupId);
      if (joined == null) {
        throw const FormatException('Could not save group pass');
      }

      // Immediately refresh BLE & broadcast join announcement so members see who joined
      unawaited(_announceGroupJoin(joined));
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
    if (_bleReceiveEnabled) {
      unawaited(_ble.refreshDiscovery());
      if (_localAvatarBytes != null && _ble.isUserNearby(peer.userId)) {
        unawaited(_broadcastProfileSyncToNearbyFriends());
      }
    }
    return QrScanOutcome.peer(peer);
  }

  Future<void> _announceGroupJoin(GroupRoom group) async {
    final me = _identity;
    if (me == null || !_bleReceiveEnabled) return;
    try {
      await _ble.refreshDiscovery();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await _router.sendGroupEnvelope(
        groupId: group.groupId,
        groupSecretKeyBytes: group.secretKeyBytes,
        envelope: RichPayloadEnvelope(
          kind: RichMessageKind.groupJoin,
          senderName: me.nickname,
          avatarBytes: _localAvatarBytes,
          text: '${me.nickname} เข้าร่วมกลุ่ม',
        ),
      );
    } catch (_) {
      // Best-effort announcement when joining offline
    }
  }

  Future<void> _sendGroupHelloThrottled(GroupRoom group) async {
    final me = _identity;
    if (me == null || !_bleReceiveEnabled) return;
    final key = group.groupId.toLowerCase();
    final last = _lastGroupHelloAt[key];
    if (last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 6)) {
      return;
    }
    _lastGroupHelloAt[key] = DateTime.now();
    try {
      await _router.sendGroupEnvelope(
        groupId: group.groupId,
        groupSecretKeyBytes: group.secretKeyBytes,
        envelope: RichPayloadEnvelope(
          kind: RichMessageKind.groupHello,
          senderName: me.nickname,
          avatarBytes: _localAvatarBytes,
        ),
      );
    } catch (_) {}
  }

  // MARK: - Conversation Lifecycle

  Future<void> openConversation(String id, {required bool isGroup}) async {
    final key = _convKey(id, isGroup: isGroup);
    _activeConversationKey = key;
    await _db.clearUnread(id, isGroup: isGroup);
    _messagesByConv[key] =
        await _db.getMessagesForConversation(id, isGroup: isGroup);
    if (isGroup) {
      final me = _identity;
      if (me != null) {
        await _db.upsertGroupMember(
          groupId: id,
          userId: me.userId,
          nickname: me.nickname,
          avatarBytes: _localAvatarBytes,
        );
      }
      _membersByGroup[id.toLowerCase()] = await _db.getGroupMembers(id);
      _groupReadCountsByGroup[id.toLowerCase()] =
          await _db.getGroupReadCounts(id);
      if (_bleReceiveEnabled) {
        unawaited(_ble.syncConnectedPeers());
        final grp = await _db.getGroupById(id);
        if (grp != null) {
          unawaited(_sendGroupHelloThrottled(grp));
        }
      }
    }
    await _refreshLists();
    unawaited(_sendReadReceiptIfNeeded(id, isGroup: isGroup));
  }

  /// Coalesced low-TTL read receipt sender: emits at most 1 tiny packet referencing
  /// the latest incoming message ID (never queued in Data Mule custody).
  Future<void> _sendReadReceiptIfNeeded(
    String id, {
    required bool isGroup,
  }) async {
    final me = _identity;
    if (me == null || !_bleReceiveEnabled) return;
    final key = _convKey(id, isGroup: isGroup);
    final msgs = _messagesByConv[key] ?? const [];

    ChatMessage? latestIncoming;
    for (var i = msgs.length - 1; i >= 0; i--) {
      final m = msgs[i];
      if (!m.isOutgoing &&
          m.kind != RichMessageKind.system &&
          m.kind != RichMessageKind.profile &&
          m.kind != RichMessageKind.groupHello &&
          m.kind != RichMessageKind.readReceipt &&
          m.status != ChatMessageStatus.recalled) {
        latestIncoming = m;
        break;
      }
    }
    if (latestIncoming == null) return;
    if (_lastReadSentByConv[key] == latestIncoming.msgId.toLowerCase()) return;

    final env = RichPayloadEnvelope(
      kind: RichMessageKind.readReceipt,
      text: latestIncoming.msgId.toLowerCase(),
      senderName: me.nickname,
    );

    try {
      if (isGroup) {
        final grp = await _db.getGroupById(id);
        if (grp == null) return;
        _lastReadSentByConv[key] = latestIncoming.msgId.toLowerCase();
        await _router.sendGroupEnvelope(
          groupId: grp.groupId,
          groupSecretKeyBytes: grp.secretKeyBytes,
          envelope: env,
          ttlOverride: 2,
        );
      } else {
        final peer = await _db.getPeerById(id);
        if (peer == null) return;
        _lastReadSentByConv[key] = latestIncoming.msgId.toLowerCase();
        await _router.sendDirectEnvelope(
          recipientUserId: peer.userId,
          recipientPublicKeyBytes: peer.publicKeyBytes,
          envelope: env,
          ttlOverride: 2,
        );
      }
    } catch (_) {
      // Best-effort ephemeral receipt; allow retry next time user opens chat
      _lastReadSentByConv.remove(key);
    }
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
    _lastReadSentByConv.remove(_convKey(id, isGroup: false));
    await _refreshLists();
  }

  Future<void> deleteGroup(String groupId) async {
    final id = groupId.toLowerCase();
    await _db.deleteGroupAndHistory(id);
    _messagesByConv.remove(_convKey(id, isGroup: true));
    _membersByGroup.remove(id);
    _groupReadCountsByGroup.remove(id);
    _lastReadSentByConv.remove(_convKey(id, isGroup: true));
    await _refreshLists();
  }

  Future<void> leaveGroup(String groupId) => deleteGroup(groupId);

  Future<void> disbandGroup(String groupId) async {
    final me = _identity;
    final grp = await _db.getGroupById(groupId);
    if (grp == null) return;
    if (me != null && grp.creatorId != null && grp.creatorId == me.userId) {
      try {
        await _router.sendGroupEnvelope(
          groupId: grp.groupId,
          groupSecretKeyBytes: grp.secretKeyBytes,
          envelope: RichPayloadEnvelope(
            kind: RichMessageKind.groupDisband,
            senderName: me.nickname,
            text: 'หัวกลุ่มยุบกลุ่มแล้ว',
          ),
        );
      } catch (_) {}
    }
    await deleteGroup(groupId);
  }

  // MARK: - Sending Messages, Photos, Stage Pins & SOS Alerts

  Future<void> sendToPeer({
    required PeerContact peer,
    RichMessageKind kind = RichMessageKind.text,
    String text = '',
    Uint8List? imageBytes,
    String? spotLabel,
    String? replyToMsgId,
    String? replyToPreview,
    String? replyToSenderName,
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
      replyToMsgId: replyToMsgId,
      replyToPreview: replyToPreview,
      replyToSenderName: replyToSenderName,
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
    String? replyToMsgId,
    String? replyToPreview,
    String? replyToSenderName,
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
      replyToMsgId: replyToMsgId,
      replyToPreview: replyToPreview,
      replyToSenderName: replyToSenderName,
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

  /// Cancels a pending/queued message immediately, or sends an encrypted Unsend
  /// control packet for an already sent/delivered message.
  Future<void> cancelOrUnsendMessage(ChatMessage message) async {
    if (!message.isOutgoing) return;
    final msgId = message.msgId.toLowerCase();

    if (message.status == ChatMessageStatus.sending ||
        message.status == ChatMessageStatus.queued ||
        message.status == ChatMessageStatus.failed) {
      _cancelledMsgIds.add(msgId);
      await _db.deleteMessage(msgId);
      await _reloadConversation(message.conversationId, isGroup: message.isGroup);
      return;
    }

    if (message.status == ChatMessageStatus.recalled) return;
    await _db.markMessageRecalled(msgId);
    await _reloadConversation(message.conversationId, isGroup: message.isGroup);

    final me = _identity;
    if (me == null || !_bleReceiveEnabled) return;

    final env = RichPayloadEnvelope(
      kind: RichMessageKind.unsend,
      text: msgId,
      senderName: me.nickname,
    );
    try {
      if (message.isGroup) {
        final grp = await _db.getGroupById(message.conversationId);
        if (grp != null) {
          await _router.sendGroupEnvelope(
            groupId: grp.groupId,
            groupSecretKeyBytes: grp.secretKeyBytes,
            envelope: env,
          );
        }
      } else {
        final peer = await _db.getPeerById(message.conversationId);
        if (peer != null) {
          await _router.sendDirectEnvelope(
            recipientUserId: peer.userId,
            recipientPublicKeyBytes: peer.publicKeyBytes,
            envelope: env,
          );
        }
      }
    } catch (_) {
      // Peer offline: local message is already recalled
    }
  }

  Future<void> _transmitPeerMessage({
    required PeerContact peer,
    required ChatMessage message,
  }) async {
    final me = _identity;
    if (me == null) return;
    if (_cancelledMsgIds.contains(message.msgId.toLowerCase())) return;

    final envelope = RichPayloadEnvelope(
      kind: message.kind,
      text: message.body,
      senderName: me.nickname,
      imageBytes: message.imageBytes,
      spotLabel: message.spotLabel,
      replyToMsgId: message.replyToMsgId,
      replyToPreview: message.replyToPreview,
      replyToSenderName: message.replyToSenderName,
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

      if (_cancelledMsgIds.contains(message.msgId.toLowerCase())) return;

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
      if (_cancelledMsgIds.contains(message.msgId.toLowerCase())) return;
      debugPrint('Queued message ${message.msgId} in Store-and-Forward outbox: $e');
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
    if (_cancelledMsgIds.contains(message.msgId.toLowerCase())) return;

    final envelope = RichPayloadEnvelope(
      kind: message.kind,
      text: message.body,
      senderName: me.nickname,
      imageBytes: message.imageBytes,
      spotLabel: message.spotLabel,
      replyToMsgId: message.replyToMsgId,
      replyToPreview: message.replyToPreview,
      replyToSenderName: message.replyToSenderName,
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
      if (_cancelledMsgIds.contains(message.msgId.toLowerCase())) return;
      await _db.updateMessageStatus(message.msgId, ChatMessageStatus.sent);
    } catch (e) {
      if (_cancelledMsgIds.contains(message.msgId.toLowerCase())) return;
      debugPrint('Queued group message ${message.msgId} in outbox: $e');
      await _db.updateMessageStatus(message.msgId, ChatMessageStatus.queued);
    } finally {
      _activeTransferProgress = null;
      await _reloadConversation(group.groupId, isGroup: true);
    }
  }

  Future<void> _flushQueuedOutbox() async {
    if (_flushingOutbox || !_bleReceiveEnabled || _nearbyPeers.isEmpty) return;
    _flushingOutbox = true;
    try {
      final pending = await _db.getQueuedOutgoingMessages();
      for (final msg in pending) {
        if (_nearbyPeers.isEmpty || !_bleReceiveEnabled) break;
        if (_cancelledMsgIds.contains(msg.msgId.toLowerCase())) continue;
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

    // Update group member roster on any group packet
    if (isGroup) {
      await _db.upsertGroupMember(
        groupId: convId,
        userId: senderId,
        nickname: resolvedName,
        avatarBytes: env.avatarBytes,
        seenAt: incoming.receivedAt,
      );
      _membersByGroup[convId] = await _db.getGroupMembers(convId);
    }

    // Handle remote Unsend control packet
    if (env.kind == RichMessageKind.unsend) {
      final targetId = env.text.trim().toLowerCase();
      if (targetId.isNotEmpty) {
        final existing = await _db.getMessageById(targetId);
        if (existing != null &&
            (existing.senderUserId?.toLowerCase() == senderId ||
                (!existing.isGroup && !existing.isOutgoing))) {
          await _db.markMessageRecalled(targetId);
          await _reloadConversation(convId, isGroup: isGroup);
        }
      }
      return;
    }

    // Handle ephemeral Read Receipt control packet
    if (env.kind == RichMessageKind.readReceipt) {
      final targetId = env.text.trim().toLowerCase();
      if (targetId.isNotEmpty) {
        if (isGroup) {
          await _db.recordGroupReadReceipt(
            groupId: convId,
            upToMsgId: targetId,
            readerUserId: senderId,
            readAt: incoming.receivedAt,
          );
          _groupReadCountsByGroup[convId] =
              await _db.getGroupReadCounts(convId);
          notifyListeners();
        } else {
          await _db.markPeerMessagesReadUpTo(
            peerUserId: senderId,
            upToMsgId: targetId,
          );
          await _reloadConversation(senderId, isGroup: false);
        }
      }
      return;
    }

    // Handle silent group member hello
    if (env.kind == RichMessageKind.groupHello && isGroup) {
      notifyListeners();
      return;
    }

    // Handle group disband from creator
    if (env.kind == RichMessageKind.groupDisband && isGroup) {
      final grp = await _db.getGroupById(convId);
      if (grp != null && grp.creatorId != null && grp.creatorId == senderId) {
        await _maybeNotify(
          incoming: incoming,
          resolvedSenderName: resolvedName,
          groupName: grp.name,
        );
        await deleteGroup(convId);
        if (!_groupDisbandedController.isClosed) {
          _groupDisbandedController.add(convId);
        }
      }
      return;
    }

    // Handle group join notification -> save system message & reply silently with groupHello
    if (env.kind == RichMessageKind.groupJoin && isGroup) {
      final grp = await _db.getGroupById(convId);
      final sysMsg = ChatMessage(
        msgId: incoming.msgId,
        conversationId: convId,
        isGroup: true,
        isOutgoing: false,
        kind: RichMessageKind.system,
        body: '$resolvedName เข้าร่วมกลุ่ม',
        senderUserId: senderId,
        senderName: resolvedName,
        hopCount: incoming.hopCount,
        createdAt: incoming.receivedAt,
        status: ChatMessageStatus.delivered,
      );
      await _db.insertMessage(sysMsg);
      await _reloadConversation(convId, isGroup: true);
      if (grp != null) {
        unawaited(_sendGroupHelloThrottled(grp));
        await _maybeNotify(
          incoming: incoming,
          resolvedSenderName: resolvedName,
          groupName: grp.name,
        );
      }
      return;
    }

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
      replyToMsgId: env.replyToMsgId,
      replyToPreview: env.replyToPreview,
      replyToSenderName: env.replyToSenderName,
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

    final inForeground = await _ble.nativePlatform.isAppInForeground();
    if (_activeConversationKey == key && inForeground) {
      unawaited(_sendReadReceiptIfNeeded(convId, isGroup: isGroup));
    }

    GroupRoom? grp;
    if (isGroup) {
      grp = await _db.getGroupById(convId);
    }
    await _maybeNotify(
      incoming: incoming,
      resolvedSenderName: resolvedName,
      groupName: grp?.name,
    );
  }

  Future<void> _maybeNotify({
    required IncomingDecryptedMessage incoming,
    required String resolvedSenderName,
    String? groupName,
  }) async {
    final inForeground = await _ble.nativePlatform.isAppInForeground();
    final isThai =
        ui.PlatformDispatcher.instance.locale.languageCode.toLowerCase() ==
            'th';
    final payload = NotificationDecisionEngine.evaluate(
      bleReceiveEnabled: _bleReceiveEnabled,
      isAppInForeground: inForeground,
      activeConversationKey: _activeConversationKey,
      incoming: incoming,
      resolvedSenderName: resolvedSenderName,
      groupName: groupName,
      isRelayedForStranger: false,
      isThai: isThai,
    );
    if (payload == null) return;
    await _ble.nativePlatform.showLocalNotification(
      id: payload.id,
      title: payload.title,
      body: payload.body,
      conversationId: payload.conversationId,
      isGroup: payload.isGroup,
      isSos: payload.isSos,
    );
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
    _groupDisbandedController.close();
    _router.dispose();
    _ble.dispose();
    super.dispose();
  }
}
