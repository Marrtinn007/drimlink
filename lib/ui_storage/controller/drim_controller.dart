import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:drimlink_ble/drimlink_ble.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' show getDatabasesPath;

import '../../ble_transport/ble_transport_service.dart';
import '../../identity_crypto/backup_service.dart';
import '../../identity_crypto/crypto_service.dart';
import '../../identity_crypto/identity_models.dart';
import '../../identity_crypto/key_storage.dart';
import '../../mesh_router/data_mule_service.dart';
import '../../mesh_router/mesh_packet.dart';
import '../../mesh_router/mesh_router_service.dart';
import '../storage/drim_database.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';
import '../widgets/notification_avatar_renderer.dart';
import 'notification_policy.dart';

/// Per-conversation visual appearance (Theme, Wallpaper, Blur/Dim, Album Photo & Bubble Style).
/// Stored independently for every DM and Group chat so each chat has its own unique look.
/// Theme and wallpaper are shared with everyone in the chat; the bubble style stays personal.
class ChatAppearance {
  /// Starting dim for a new chat's wallpaper, so messages stay readable over it.
  static const double defaultWallpaperDim = 0.25;

  final DrimFinish finish;
  final DrimChatWallpaper wallpaper;
  final DrimBubbleStyle bubbleStyle;
  final bool wallpaperBlur;
  final double wallpaperDim;
  final String? customWallpaperPath;

  /// Change counter of the shared look (0 = never set). The highest one wins.
  final int rev;

  /// Whether this device made the latest change, so one member answers for a group.
  final bool setByMe;

  const ChatAppearance({
    this.finish = DrimFinish.voltField,
    this.wallpaper = DrimChatWallpaper.pureOled,
    this.bubbleStyle = DrimBubbleStyle.matteClassic,
    this.wallpaperBlur = false,
    this.wallpaperDim = 0.0,
    this.customWallpaperPath,
    this.rev = 0,
    this.setByMe = false,
  });

  ChatAppearance copyWith({
    DrimFinish? finish,
    DrimChatWallpaper? wallpaper,
    DrimBubbleStyle? bubbleStyle,
    bool? wallpaperBlur,
    double? wallpaperDim,
    String? customWallpaperPath,
    bool clearCustomWallpaper = false,
    int? rev,
    bool? setByMe,
  }) {
    return ChatAppearance(
      finish: finish ?? this.finish,
      wallpaper: wallpaper ?? this.wallpaper,
      bubbleStyle: bubbleStyle ?? this.bubbleStyle,
      wallpaperBlur: wallpaperBlur ?? this.wallpaperBlur,
      wallpaperDim: wallpaperDim ?? this.wallpaperDim,
      customWallpaperPath: clearCustomWallpaper
          ? null
          : (customWallpaperPath ?? this.customWallpaperPath),
      rev: rev ?? this.rev,
      setByMe: setByMe ?? this.setByMe,
    );
  }

  /// The part of the look everyone in the chat shares. `cw` is the byte length of
  /// the album photo, which travels separately in the envelope's image field.
  Map<String, dynamic> toShared() {
    if (rev == 0) {
      return const {
        'r': 0,
        'f': 'volt',
        'w': 'oled_void',
        'bl': false,
        'dm': 0.0,
      };
    }
    final photo =
        customWallpaperPath == null ? null : File(customWallpaperPath!);
    return {
      'r': rev,
      'f': finish.id,
      'w': wallpaper.id,
      'bl': wallpaperBlur,
      'dm': wallpaperDim,
      if (photo != null && photo.existsSync()) 'cw': photo.lengthSync(),
    };
  }

  static int _revOf(Map<String, dynamic> shared) {
    final r = shared['r'];
    return r is int && r >= 0 && r < 0x40000000 ? r : 0;
  }

  /// Orders two shared looks the same way on every device, so members who change
  /// the theme while out of range of each other still end up with the same one.
  static int compareShared(Map<String, dynamic> a, Map<String, dynamic> b) {
    final byRev = _revOf(a).compareTo(_revOf(b));
    if (byRev != 0 || _revOf(a) == 0) return byRev;
    String look(Map<String, dynamic> m) {
      final dim = m['dm'];
      return '${m['f']}|${m['w']}|${m['bl'] == true}|'
          '${(dim is num ? dim : 0).toStringAsFixed(2)}|${m['cw'] ?? 0}';
    }

    return look(a).compareTo(look(b));
  }

  /// Takes over the look another member set, keeping my own bubble style.
  ChatAppearance adoptShared(Map<String, dynamic> shared, {String? photoPath}) {
    final f = shared['f'], w = shared['w'], dim = shared['dm'];
    return ChatAppearance(
      finish: DrimFinish.fromId(f is String ? f : null),
      wallpaper: DrimChatWallpaper.fromId(w is String ? w : null),
      bubbleStyle: bubbleStyle,
      wallpaperBlur: shared['bl'] == true,
      wallpaperDim: (dim is num ? dim.toDouble() : 0.0).clamp(0.0, 0.7),
      customWallpaperPath: photoPath,
      rev: _revOf(shared),
    );
  }

  Map<String, dynamic> toJson() => {
        'f': finish.id,
        'w': wallpaper.id,
        'b': bubbleStyle.id,
        'bl': wallpaperBlur,
        'dm': wallpaperDim,
        if (customWallpaperPath != null && customWallpaperPath!.isNotEmpty)
          'cw': customWallpaperPath,
        'r': rev,
        'me': setByMe,
      };

  static ChatAppearance fromJson(Map<String, dynamic> map) {
    final cw = map['cw'] as String?;
    final validCw =
        (cw != null && cw.isNotEmpty && File(cw).existsSync()) ? cw : null;
    final finish = DrimFinish.fromId(map['f'] as String?);
    final wallpaper = DrimChatWallpaper.fromId(map['w'] as String?);
    // Looks saved before themes were shared have no counter: share them if customised.
    final customised = finish != DrimFinish.voltField ||
        wallpaper != DrimChatWallpaper.pureOled ||
        validCw != null;
    return ChatAppearance(
      finish: finish,
      wallpaper: wallpaper,
      bubbleStyle: DrimBubbleStyle.fromId(map['b'] as String?),
      wallpaperBlur: map['bl'] == true,
      wallpaperDim: ((map['dm'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 0.7),
      customWallpaperPath: validCw,
      rev: (map['r'] as num?)?.toInt() ?? (customised ? 1 : 0),
      setByMe: map['me'] as bool? ?? customised,
    );
  }
}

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
  static const _kPrefBackgroundReceive = 'background_receive_v1';
  static const _kPrefFieldTest = 'field_test_v1';
  static const _kPrefRelayed = 'mesh_relayed_count_v1';
  static const _kPrefSparks = 'drim_sparks_balance_v1';
  static const _kPrefLanguage = 'app_language_v1';
  static const _kPrefReadReceipts = 'send_read_receipts_v1';
  static const _kPrefHidePreviews = 'hide_notification_previews_v1';
  static const _kPrefHideSwitcher = 'hide_app_switcher_v1';
  static const _kPrefWifiBurst = 'wifi_burst_enabled_v1';
  static const _kPrefRetentionDays = 'message_retention_days_v1';
  static const _kPrefQrStyle = 'equipped_qr_style_v1';
  static const _kPrefAvatarFrame = 'equipped_avatar_frame_v1';
  static const _kPrefBubbleStyle = 'equipped_bubble_style_v1';
  static const _kPrefWallpaper = 'equipped_chat_wallpaper_v1';
  static const _kPrefWallpaperBlur = 'chat_wallpaper_blur_v1';
  static const _kPrefWallpaperDim = 'chat_wallpaper_dim_v1';
  static const _kPrefCustomWallpaper = 'chat_custom_wallpaper_path_v1';
  static const _kPrefChatStyles = 'per_chat_styles_v1';
  static const _kPrefChatSounds = 'per_chat_notif_sounds_v1';
  static const _kPrefUnlockedShop = 'unlocked_shop_items_v1';
  static const _kPrefBiometricLock = 'biometric_app_lock_v1';
  static const _kPrefBiometricTimeoutSec = 'biometric_lock_timeout_sec_v1';
  static const _kPrefPermissionsDone = 'permissions_setup_done_v1';
  static const _kPrefStatusText = 'local_status_text_v1';

  /// Fixed deterministic room ID & key for Nearby public `#mesh` broadcast chat.
  static const String publicMeshGroupId = '0000000000000001';
  static final Uint8List publicMeshKeyBytes = Uint8List.fromList(
    List<int>.generate(32, (i) => (i * 37 + 0x5A) & 0xFF),
  );
  static const int _maxPublicMeshMessages = 150;

  final DrimDatabase _db;
  final CryptoService _crypto;
  final BleTransportService _ble;
  late final DataMuleService _dataMule;
  late final MeshRouterService _router;

  bool _isBootstrapping = true;
  LocalIdentity? _identity;
  Uint8List? _localAvatarBytes;
  DrimFinish _activeFinish = DrimFinish.voltField;
  DrimQrStyle _activeQrStyle = DrimQrStyle.obsidian;
  DrimAvatarFrame _activeAvatarFrame = DrimAvatarFrame.none;
  DrimBubbleStyle _activeBubbleStyle = DrimBubbleStyle.matteClassic;
  DrimChatWallpaper _activeWallpaper = DrimChatWallpaper.pureOled;
  bool _wallpaperBlur = false;
  double _wallpaperDim = 0.0;
  String? _customWallpaperPath;
  final Map<String, ChatAppearance> _chatAppearances = {};
  final Map<String, DrimNotificationSound> _chatNotifSounds = {};
  final Map<String, Timer> _themeShareTimers = {};
  final Map<String, DateTime> _lastThemeSendAt = {};
  final Map<String, ({String id, bool isGroup, DateTime? failedAt})>
      _unsentLooks = {};
  Set<String> _unlockedShopKeys = {
    DrimFinish.voltField.shopKey,
    DrimQrStyle.obsidian.shopKey,
    DrimAvatarFrame.none.shopKey,
    DrimBubbleStyle.matteClassic.shopKey,
    DrimChatWallpaper.pureOled.shopKey,
  };
  bool _biometricLockEnabled = false;
  // Grace period in seconds before re-prompting Face ID on resume (0 = launch only).
  int _biometricTimeoutSeconds = 300;
  bool _permissionsSetupDone = false;
  String _localStatusText = '';
  final Map<String, String> _peerStatusById = {};
  final StreamController<String> _incomingNudgeController =
      StreamController<String>.broadcast();

  bool _bleReceiveEnabled = true;

  /// Off: nothing runs while the app is not on screen. Swiping the app away always stops it.
  bool _backgroundReceive = true;
  int _hiddenTicks = 0;
  bool _onScreen = true;
  bool _meshStarted = false;
  bool _multiHopEnabled = true;
  bool _wifiBurstEnabled = true;
  bool _sendReadReceiptsEnabled = true;
  bool _hideNotificationPreviews = false;
  bool _hideScreenInAppSwitcher = false;
  String _appLanguage = 'system'; // 'system' | 'en' | 'th'
  int _retentionDays = 30; // 0 = never, 1 = 24h, 7 = 7d, 30 = 30d
  DrimStorageStats _storageStats = const DrimStorageStats();
  bool _reduceTransparency = false;
  bool _reduceMotion = false;
  int _relayedCount = 0;
  int _sparkBalance = 25;
  double? _activeTransferProgress;
  String? _playingVoiceMsgId;

  List<PeerContact> _contacts = const [];
  List<PeerContact> _blockedContacts = const [];
  Set<String> _blockedIds = const {};
  List<GroupRoom> _groups = const [];
  List<NearbyBlePeer> _nearbyPeers = const [];
  final List<PublicMeshMessage> _publicMeshMessages = [];
  final Map<String, List<DateTime>> _publicMeshRateBySender = {};
  final Map<String, DateTime> _lastMutualPingAt = {};
  final Map<String, DateTime> _lastPresencePingAt = {};
  final Map<String, int> _unackedResendCount = {};
  final Map<String, DateTime> _lastResendAt = {};
  bool _flushRequested = false;
  Set<String> _lastKnownNearbyIds = const {};
  DrimBleStateEvent _bleState = const DrimBleStateEvent(
    centralState: 'idle',
    peripheralState: 'idle',
    isScanning: false,
    isAdvertising: false,
  );

  String? _activeConversationKey;
  final Map<String, List<ChatMessage>> _messagesByConv = {};
  final Map<String, Map<String, List<MessageReaction>>> _reactionsByConv = {};
  final Map<String, List<GroupMember>> _membersByGroup = {};
  final Map<String, Map<String, int>> _groupReadCountsByGroup = {};
  final Map<String, String> _lastReadSentByConv = {};

  /// Group id -> message id -> members who confirmed it.
  final Map<String, Map<String, Set<String>>> _groupAcks = {};

  /// Receipts waiting to go out together, keyed by `groupId|authorId`.
  final Map<String, Set<String>> _pendingGroupAcks = {};
  final Map<String, Timer> _groupAckTimers = {};
  final Map<String, DateTime> _lastKeyNoticeAt = {};
  final Map<String, _OpenSos> _openSos = {};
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
  StreamSubscription<String>? _prekeyMissSub;
  StreamSubscription<double>? _progressSub;
  StreamSubscription<Set<String>>? _wifiPeersSub;
  StreamSubscription<String>? _voiceEndedSub;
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
      peerKeyLookup: (uid) async {
        if (await _db.isPeerBlocked(uid)) return null;
        return _db.getPeerPublicKey(uid);
      },
      groupKeyLookup: (gid) async {
        if (gid.toLowerCase() == publicMeshGroupId) {
          return publicMeshKeyBytes;
        }
        return _db.getGroupSecretKey(gid);
      },
      memberKeyLookup: _db.getMemberPublicKey,
      peerPrekeyLookup: _usablePrekeyFor,
      groupSignerCheck: _isGenuineGroupSender,
      dataMule: _dataMule,
      enableMultiHopRelay: true,
      defaultTtl: 6,
    );
  }

  bool get isBootstrapping => _isBootstrapping;
  LocalIdentity? get identity => _identity;
  Uint8List? get localAvatarBytes => _localAvatarBytes;
  bool get isOnboarded => _identity != null;
  bool get needsPermissionsSetup => _identity != null && !_permissionsSetupDone;
  bool get usingHardwareKeychain => _crypto.usingHardwareKeychain;
  DrimFinish get activeFinish => _activeFinish;
  DrimQrStyle get activeQrStyle => _activeQrStyle;
  DrimAvatarFrame get activeAvatarFrame => _activeAvatarFrame;
  DrimBubbleStyle get activeBubbleStyle => _activeBubbleStyle;
  DrimChatWallpaper get activeWallpaper => _activeWallpaper;
  bool get wallpaperBlur => _wallpaperBlur;
  double get wallpaperDim => _wallpaperDim;
  String? get customWallpaperPath => _customWallpaperPath;

  /// Returns the independent Theme/Wallpaper/Bubble configured for a specific DM or Group.
  /// Untouched chats inherit the user's personal Spark Shop wallpaper and bubble defaults
  /// without marking `rev > 0` (so personal shop defaults never overwrite shared room themes).
  ChatAppearance appearanceForChat(String conversationId, {required bool isGroup}) {
    final key = _convKey(conversationId, isGroup: isGroup);
    final saved = _chatAppearances[key];
    final hasPersonalWall = _activeWallpaper != DrimChatWallpaper.pureOled ||
        (_customWallpaperPath != null && _customWallpaperPath!.isNotEmpty);
    final defaultDim = hasPersonalWall
        ? (_wallpaperDim > 0 ? _wallpaperDim : ChatAppearance.defaultWallpaperDim)
        : _wallpaperDim;
    if (saved == null) {
      return ChatAppearance(
        finish: DrimFinish.voltField,
        wallpaper: _activeWallpaper,
        bubbleStyle: _activeBubbleStyle,
        wallpaperBlur: _wallpaperBlur,
        wallpaperDim: defaultDim,
        customWallpaperPath: _customWallpaperPath,
      );
    }
    if (saved.rev == 0) {
      return saved.copyWith(
        wallpaper: _activeWallpaper,
        bubbleStyle: _activeBubbleStyle,
        wallpaperBlur: _wallpaperBlur,
        wallpaperDim: defaultDim,
        customWallpaperPath: _customWallpaperPath,
        clearCustomWallpaper:
            _customWallpaperPath == null || _customWallpaperPath!.isEmpty,
      );
    }
    return saved.copyWith(bubbleStyle: _activeBubbleStyle);
  }
  DrimNotificationSound notificationSoundFor(
    String conversationId, {
    required bool isGroup,
  }) {
    final key = _convKey(conversationId, isGroup: isGroup);
    return _chatNotifSounds[key] ?? DrimNotificationSound.defaultTone;
  }

  Future<void> setNotificationSound({
    required String conversationId,
    required bool isGroup,
    required DrimNotificationSound sound,
  }) async {
    final key = _convKey(conversationId, isGroup: isGroup);
    if (sound == DrimNotificationSound.defaultTone) {
      _chatNotifSounds.remove(key);
    } else {
      _chatNotifSounds[key] = sound;
    }
    notifyListeners();
    await _persistChatNotifSounds();
  }

  Future<void> previewNotificationSound(DrimNotificationSound sound) async {
    await _ble.nativePlatform.previewNotificationSound(sound.id);
  }

  Future<void> _persistChatNotifSounds() async {
    final map = <String, String>{
      for (final e in _chatNotifSounds.entries) e.key: e.value.id,
    };
    await _db.setPref(_kPrefChatSounds, jsonEncode(map));
  }

  Set<String> get unlockedShopKeys => Set.unmodifiable(_unlockedShopKeys);
  bool get biometricLockEnabled => _biometricLockEnabled;
  int get biometricTimeoutSeconds => _biometricTimeoutSeconds;
  static const List<int> biometricTimeoutOptions = [0, 60, 300, 900, 3600];

  /// Pure decision helper for whether returning from background should re-lock.
  /// Cold launch still locks separately in `DrimLinkApp._initApp`.
  static bool shouldRelockBiometricsOnResume({
    required bool enabled,
    required bool isOnboarded,
    required DateTime? backgroundedAt,
    required int timeoutSeconds,
    required DateTime now,
  }) {
    if (!enabled || !isOnboarded || backgroundedAt == null) return false;
    if (timeoutSeconds <= 0) return false;
    return now.difference(backgroundedAt).inSeconds >= timeoutSeconds;
  }
  String get localStatusText => _localStatusText;
  String? statusForPeer(String userId) {
    final s = _peerStatusById[userId.toLowerCase()];
    return (s != null && s.isNotEmpty) ? s : null;
  }
  Stream<String> get incomingNudgeStream => _incomingNudgeController.stream;
  bool isShopItemUnlocked(String shopKey) =>
      _unlockedShopKeys.contains(shopKey);
  bool get bleReceiveEnabled => _bleReceiveEnabled;
  bool get backgroundReceive => _backgroundReceive;
  bool get multiHopEnabled => _multiHopEnabled;
  bool get wifiBurstEnabled => _wifiBurstEnabled;
  bool get sendReadReceiptsEnabled => _sendReadReceiptsEnabled;
  bool get hideNotificationPreviews => _hideNotificationPreviews;
  bool get hideScreenInAppSwitcher => _hideScreenInAppSwitcher;
  String get appLanguage => _appLanguage;
  int get retentionDays => _retentionDays;
  DrimStorageStats get storageStats => _storageStats;
  ui.Locale? get localeOverride {
    if (_appLanguage == 'th') return const ui.Locale('th');
    if (_appLanguage == 'en') return const ui.Locale('en');
    return null;
  }
  int get connectedWifiPeerCount => _ble.connectedWifiPeerIds.length;
  int get wifiBurstCount => _ble.wifiBurstCount;
  bool get isWifiBurstActive => _bleReceiveEnabled && _wifiBurstEnabled;
  String? get playingVoiceMsgId => _playingVoiceMsgId;
  bool get reduceTransparency => _reduceTransparency;
  bool get reduceMotion => _reduceMotion;
  int get defaultTtl => _router.defaultTtl;
  int get relayedCount => _relayedCount;
  int get custodyCount => _dataMule.cachedCount;
  int get sparkBalance => _sparkBalance;
  double? get activeTransferProgress => _activeTransferProgress;
  DrimLinkBle get nativePlatform => _ble.nativePlatform;
  Stream<String> get groupDisbandedStream => _groupDisbandedController.stream;
  Stream<DrimNotificationTappedEvent> get notificationTapStream =>
      _ble.notificationTapStream;

  List<PeerContact> get contacts => _contacts;
  List<PeerContact> get mutualFriends =>
      _contacts.where((c) => c.isMutual).toList();
  List<PeerContact> get blockedContacts => _blockedContacts;
  Set<String> get blockedIds => _blockedIds;
  List<GroupRoom> get groups => _groups;
  List<NearbyBlePeer> get nearbyPeers => _nearbyPeers;
  List<PublicMeshMessage> get publicMeshMessages =>
      List.unmodifiable(_publicMeshMessages);
  DrimBleStateEvent get bleState => _bleState;

  static String _convKey(String id, {required bool isGroup}) =>
      '${isGroup ? "g" : "p"}:${id.toLowerCase()}';

  List<ChatMessage> messagesForPeer(String peerUserId) =>
      _messagesByConv[_convKey(peerUserId, isGroup: false)] ?? const [];

  List<ChatMessage> messagesForGroup(String groupId) =>
      _messagesByConv[_convKey(groupId, isGroup: true)] ?? const [];

  List<MessageReaction> reactionsFor(
    String conversationId,
    String msgId, {
    required bool isGroup,
  }) =>
      _reactionsByConv[_convKey(conversationId, isGroup: isGroup)]
          ?[msgId.toLowerCase()] ??
      const [];

  GroupRoom? findGroup(String groupId) {
    final target = groupId.toLowerCase();
    for (final g in _groups) {
      if (g.groupId.toLowerCase() == target) return g;
    }
    return null;
  }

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

  /// How many of the other members confirmed [msgId], and how many there are.
  ({int reached, int total}) groupReachFor(String groupId, String msgId) {
    final gid = groupId.toLowerCase();
    final myId = _identity?.userId.toLowerCase();
    final others = (_membersByGroup[gid] ?? const <GroupMember>[])
        .map((m) => m.userId.toLowerCase())
        .where((id) => id != myId)
        .toSet();
    final acked = _groupAcks[gid]?[msgId.toLowerCase()] ?? const <String>{};
    return (reached: acked.intersection(others).length, total: others.length);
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
      avatarFrameId: DrimAvatarFrame.catEarsNeon.id,
    );
    await _db.markPeerMutual(peerId);
    await _db.setPeerPinned(peerId, pinned: true);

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
        bubbleStyleId: DrimBubbleStyle.frostGlacier.id,
        createdAt: yesterdayBase.add(const Duration(minutes: 1)),
        status: ChatMessageStatus.delivered,
      ),
      ChatMessage(
        msgId: 'aa00000000000003',
        conversationId: peerId,
        isOutgoing: false,
        body: 'ถึงหน้าเวทีฝั่งซ้ายแล้ว คนแน่นมากแต่สัญญาณชัดเลย',
        bubbleStyleId: DrimBubbleStyle.cyberVisor.id,
        createdAt: todayBase,
        status: ChatMessageStatus.delivered,
      ),
      ChatMessage(
        msgId: 'aa00000000000004',
        conversationId: peerId,
        isOutgoing: false,
        body: 'อยู่แถวหน้าบูธซาวด์นะ',
        bubbleStyleId: DrimBubbleStyle.sakuraSilk.id,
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
    await _db.setMessageReaction(
      conversationId: peerId,
      msgId: 'aa00000000000004',
      reactorUserId: _identity!.userId,
      emoji: '❤️',
    );
    _sparkBalance = 65;
    _localStatusText = 'Front row ⚡';
    _peerStatusById[peerId] = 'หน้าบูธซาวด์';
    _activeFinish = DrimFinish.voltField;
    _activeQrStyle = DrimQrStyle.newYearQr;
    _activeAvatarFrame = DrimAvatarFrame.goldCrown;
    _activeBubbleStyle = DrimBubbleStyle.frostGlacier;
    _activeWallpaper = DrimChatWallpaper.winterSnow;
    // Per-chat independent themes: Mint DM = Winter Snow, Group = New Year Eve!
    _chatAppearances[_convKey(peerId, isGroup: false)] = const ChatAppearance(
      finish: DrimFinish.winterSnow,
      wallpaper: DrimChatWallpaper.winterSnow,
      bubbleStyle: DrimBubbleStyle.frostGlacier,
      wallpaperDim: ChatAppearance.defaultWallpaperDim,
    );
    _chatAppearances[_convKey(groupCreds.groupId, isGroup: true)] =
        const ChatAppearance(
      finish: DrimFinish.newYearEve,
      wallpaper: DrimChatWallpaper.newYearEve,
      bubbleStyle: DrimBubbleStyle.midnightSpark,
      wallpaperDim: ChatAppearance.defaultWallpaperDim,
    );
    _unlockedShopKeys = {
      ..._defaultFreeShopKeys(),
      DrimFinish.winterSnow.shopKey,
      DrimFinish.newYearEve.shopKey,
      DrimQrStyle.newYearQr.shopKey,
      DrimAvatarFrame.goldCrown.shopKey,
      DrimAvatarFrame.frostWings.shopKey,
      DrimAvatarFrame.catEarsNeon.shopKey,
      DrimBubbleStyle.frostGlacier.shopKey,
      DrimBubbleStyle.midnightSpark.shopKey,
      DrimChatWallpaper.winterSnow.shopKey,
      DrimChatWallpaper.newYearEve.shopKey,
      DrimChatWallpaper.sakuraNight.shopKey,
    };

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
        bubbleStyleId: DrimBubbleStyle.midnightSpark.id,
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

      final savedQrStyle = await _db.getPref(_kPrefQrStyle);
      _activeQrStyle = DrimQrStyle.fromId(savedQrStyle);

      final savedFrame = await _db.getPref(_kPrefAvatarFrame);
      _activeAvatarFrame = DrimAvatarFrame.fromId(savedFrame);

      final savedBubble = await _db.getPref(_kPrefBubbleStyle);
      _activeBubbleStyle = DrimBubbleStyle.fromId(savedBubble);

      final savedWall = await _db.getPref(_kPrefWallpaper);
      _activeWallpaper = DrimChatWallpaper.fromId(savedWall);

      _wallpaperBlur = (await _db.getPref(_kPrefWallpaperBlur)) == '1';
      _wallpaperDim =
          double.tryParse((await _db.getPref(_kPrefWallpaperDim)) ?? '')
                  ?.clamp(0.0, 0.7) ??
              0.0;
      final savedCustomWall = await _db.getPref(_kPrefCustomWallpaper);
      if (savedCustomWall != null &&
          savedCustomWall.isNotEmpty &&
          File(savedCustomWall).existsSync()) {
        _customWallpaperPath = savedCustomWall;
      }

      final chatStylesRaw = await _db.getPref(_kPrefChatStyles);
      if (chatStylesRaw != null && chatStylesRaw.isNotEmpty) {
        try {
          final parsed = jsonDecode(chatStylesRaw);
          if (parsed is Map) {
            _chatAppearances.clear();
            for (final entry in parsed.entries) {
              if (entry.key is String && entry.value is Map) {
                _chatAppearances[entry.key as String] = ChatAppearance.fromJson(
                  Map<String, dynamic>.from(entry.value as Map),
                );
              }
            }
          }
        } catch (_) {}
      }

      final chatSoundsRaw = await _db.getPref(_kPrefChatSounds);
      if (chatSoundsRaw != null && chatSoundsRaw.isNotEmpty) {
        try {
          final parsed = jsonDecode(chatSoundsRaw);
          if (parsed is Map) {
            _chatNotifSounds.clear();
            for (final entry in parsed.entries) {
              if (entry.key is String && entry.value is String) {
                _chatNotifSounds[entry.key as String] =
                    DrimNotificationSound.fromId(entry.value as String);
              }
            }
          }
        } catch (_) {}
      }

      final bioRaw = await _db.getPref(_kPrefBiometricLock);
      _biometricLockEnabled = bioRaw == '1';
      final bioTimeoutRaw = await _db.getPref(_kPrefBiometricTimeoutSec);
      final parsedBioTimeout = int.tryParse(bioTimeoutRaw ?? '');
      if (parsedBioTimeout != null &&
          biometricTimeoutOptions.contains(parsedBioTimeout)) {
        _biometricTimeoutSeconds = parsedBioTimeout;
      } else {
        _biometricTimeoutSeconds = 300;
      }

      _localStatusText = (await _db.getPref(_kPrefStatusText))?.trim() ?? '';

      final permRaw = await _db.getPref(_kPrefPermissionsDone);

      _unlockedShopKeys = _defaultFreeShopKeys()..add(_activeFinish.shopKey);
      final unlockedRaw = await _db.getPref(_kPrefUnlockedShop);
      if (unlockedRaw != null && unlockedRaw.isNotEmpty) {
        try {
          final parsed = jsonDecode(unlockedRaw);
          if (parsed is List) {
            for (final item in parsed) {
              if (item is String && item.isNotEmpty) {
                _unlockedShopKeys.add(item);
              }
            }
          }
        } catch (_) {}
      }
      _unlockedShopKeys
        ..add(_activeQrStyle.shopKey)
        ..add(_activeAvatarFrame.shopKey)
        ..add(_activeBubbleStyle.shopKey)
        ..add(_activeWallpaper.shopKey);

      final avRaw = await _db.getPref(_kPrefAvatar);
      if (avRaw != null && avRaw.isNotEmpty) {
        try {
          _localAvatarBytes = Uint8List.fromList(base64Decode(avRaw));
        } catch (_) {}
      }

      final bleRxRaw = await _db.getPref(_kPrefBleReceive);
      _bleReceiveEnabled = bleRxRaw == null ? true : bleRxRaw == '1';

      _backgroundReceive =
          await _db.getPref(_kPrefBackgroundReceive) != '0';

      final mhRaw = await _db.getPref(_kPrefMultiHop);
      _multiHopEnabled = mhRaw == null ? true : mhRaw == '1';
      _router.enableMultiHopRelay = _multiHopEnabled;
      _dataMule.enabled = _multiHopEnabled;
      await _dataMule.refreshCount();

      final wifiRaw = await _db.getPref(_kPrefWifiBurst);
      _wifiBurstEnabled = wifiRaw == null ? true : wifiRaw == '1';
      await _ble.setWifiBurstEnabled(_wifiBurstEnabled);

      final rrRaw = await _db.getPref(_kPrefReadReceipts);
      _sendReadReceiptsEnabled = rrRaw == null ? true : rrRaw == '1';

      final hpRaw = await _db.getPref(_kPrefHidePreviews);
      _hideNotificationPreviews = hpRaw == '1';

      final hsRaw = await _db.getPref(_kPrefHideSwitcher);
      _hideScreenInAppSwitcher = hsRaw == '1';

      final langRaw = await _db.getPref(_kPrefLanguage);
      if (langRaw == 'en' || langRaw == 'th' || langRaw == 'system') {
        _appLanguage = langRaw!;
      } else {
        _appLanguage = 'system';
      }

      final retRaw = int.tryParse((await _db.getPref(_kPrefRetentionDays)) ?? '');
      if (retRaw == 0 || retRaw == 1 || retRaw == 7 || retRaw == 30) {
        _retentionDays = retRaw!;
      } else {
        _retentionDays = 30;
      }
      if (_retentionDays > 0) {
        await _db.pruneExpiredMessages(retentionDays: _retentionDays);
      }
      _storageStats = await _db.getStorageStats();

      _relayedCount =
          int.tryParse((await _db.getPref(_kPrefRelayed)) ?? '') ?? 0;
      _sparkBalance =
          int.tryParse((await _db.getPref(_kPrefSparks)) ?? '') ?? 25;

      _identity = await _crypto.initialize();
      if (_identity != null) {
        await _db.unlock(await _crypto.databaseKey(_identity!));
      }
      // Upgrading users who already have an identity skip first-install permissions wizard.
      _permissionsSetupDone =
          permRaw == '1' || (_identity != null && permRaw == null);
      await _db.requeueStaleSendingMessages();
      _contacts = await _db.getPeersWithLatestMessage();
      _blockedContacts = await _db.getBlockedPeers();
      _blockedIds = _blockedContacts.map((b) => b.userId.toLowerCase()).toSet();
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

      if (_identity != null && _permissionsSetupDone) {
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

  static Set<String> _defaultFreeShopKeys() => {
        for (final f in DrimFinish.values)
          if (f.sparkCost == 0) f.shopKey,
        for (final q in DrimQrStyle.values)
          if (q.sparkCost == 0) q.shopKey,
        for (final a in DrimAvatarFrame.values)
          if (a.sparkCost == 0) a.shopKey,
        for (final b in DrimBubbleStyle.values)
          if (b.sparkCost == 0) b.shopKey,
        for (final w in DrimChatWallpaper.values)
          if (w.sparkCost == 0) w.shopKey,
      };

  Future<void> _persistUnlockedShop() async {
    await _db.setPref(
      _kPrefUnlockedShop,
      jsonEncode(_unlockedShopKeys.toList()..sort()),
    );
  }

  Future<void> selectFinish(DrimFinish finish) async {
    await unlockOrEquipFinish(finish);
  }

  /// Unlocks a Spark Shop item into the user's wardrobe without immediately
  /// overwriting any room or global setting (used for Chat Themes & Wallpapers
  /// before choosing which chat to apply them to).
  Future<bool> unlockShopItem({
    required String shopKey,
    required int cost,
  }) async {
    if (cost <= 0 || _unlockedShopKeys.contains(shopKey)) return true;
    if (_sparkBalance < cost) return false;
    _sparkBalance -= cost;
    _unlockedShopKeys.add(shopKey);
    notifyListeners();
    await _db.setPref(_kPrefSparks, '$_sparkBalance');
    await _persistUnlockedShop();
    return true;
  }

  Future<bool> unlockOrEquipFinish(DrimFinish finish) async {
    final unlocked =
        finish.sparkCost == 0 || _unlockedShopKeys.contains(finish.shopKey);
    if (!unlocked) {
      if (_sparkBalance < finish.sparkCost) return false;
      _sparkBalance -= finish.sparkCost;
      _unlockedShopKeys.add(finish.shopKey);
      await _db.setPref(_kPrefSparks, '$_sparkBalance');
      await _persistUnlockedShop();
    }
    _activeFinish = finish;
    notifyListeners();
    await _db.setPref(_kPrefFinish, finish.id);
    return true;
  }

  Future<bool> unlockOrEquipQrStyle(DrimQrStyle style) async {
    final unlocked =
        style.sparkCost == 0 || _unlockedShopKeys.contains(style.shopKey);
    if (!unlocked) {
      if (_sparkBalance < style.sparkCost) return false;
      _sparkBalance -= style.sparkCost;
      _unlockedShopKeys.add(style.shopKey);
      await _db.setPref(_kPrefSparks, '$_sparkBalance');
      await _persistUnlockedShop();
    }
    _activeQrStyle = style;
    notifyListeners();
    await _db.setPref(_kPrefQrStyle, style.id);
    return true;
  }

  Future<bool> unlockOrEquipAvatarFrame(DrimAvatarFrame frame) async {
    final unlocked =
        frame.sparkCost == 0 || _unlockedShopKeys.contains(frame.shopKey);
    if (!unlocked) {
      if (_sparkBalance < frame.sparkCost) return false;
      _sparkBalance -= frame.sparkCost;
      _unlockedShopKeys.add(frame.shopKey);
      await _db.setPref(_kPrefSparks, '$_sparkBalance');
      await _persistUnlockedShop();
    }
    _activeAvatarFrame = frame;
    notifyListeners();
    await _db.setPref(_kPrefAvatarFrame, frame.id);
    unawaited(_broadcastProfileSyncToNearbyFriends());
    return true;
  }

  Future<bool> unlockOrEquipBubbleStyle(DrimBubbleStyle style) async {
    final unlocked =
        style.sparkCost == 0 || _unlockedShopKeys.contains(style.shopKey);
    if (!unlocked) {
      if (_sparkBalance < style.sparkCost) return false;
      _sparkBalance -= style.sparkCost;
      _unlockedShopKeys.add(style.shopKey);
      await _db.setPref(_kPrefSparks, '$_sparkBalance');
      await _persistUnlockedShop();
    }
    _activeBubbleStyle = style;
    notifyListeners();
    await _db.setPref(_kPrefBubbleStyle, style.id);
    return true;
  }

  Future<bool> unlockOrEquipWallpaper(DrimChatWallpaper wall) async {
    final unlocked =
        wall.sparkCost == 0 || _unlockedShopKeys.contains(wall.shopKey);
    if (!unlocked) {
      if (_sparkBalance < wall.sparkCost) return false;
      _sparkBalance -= wall.sparkCost;
      _unlockedShopKeys.add(wall.shopKey);
      await _db.setPref(_kPrefSparks, '$_sparkBalance');
      await _persistUnlockedShop();
    }
    _activeWallpaper = wall;
    _customWallpaperPath = null;
    notifyListeners();
    await _db.setPref(_kPrefWallpaper, wall.id);
    await _db.setPref(_kPrefCustomWallpaper, '');
    return true;
  }

  Future<void> setWallpaperBlur(bool enabled) async {
    _wallpaperBlur = enabled;
    notifyListeners();
    await _db.setPref(_kPrefWallpaperBlur, enabled ? '1' : '0');
  }

  Future<void> setWallpaperDim(double dim) async {
    _wallpaperDim = dim.clamp(0.0, 0.7);
    notifyListeners();
    await _db.setPref(_kPrefWallpaperDim, _wallpaperDim.toStringAsFixed(2));
  }

  Future<void> setCustomWallpaperBytes(Uint8List bytes) async {
    if (bytes.isEmpty) return;
    final dir = await getDatabasesPath();
    final dst = File(p.join(dir, 'drim_custom_wallpaper.jpg'));
    await dst.writeAsBytes(bytes, flush: true);
    _customWallpaperPath = dst.path;
    notifyListeners();
    await _db.setPref(_kPrefCustomWallpaper, dst.path);
  }

  Future<void> clearCustomWallpaper() async {
    _customWallpaperPath = null;
    notifyListeners();
    await _db.setPref(_kPrefCustomWallpaper, '');
  }

  Future<void> _persistChatAppearances() async {
    final encoded = jsonEncode({
      for (final e in _chatAppearances.entries) e.key: e.value.toJson(),
    });
    await _db.setPref(_kPrefChatStyles, encoded);
  }

  /// Saves a theme/wallpaper change made here and shares it with the chat.
  Future<void> _updateSharedLook(
    String conversationId, {
    required bool isGroup,
    required ChatAppearance next,
  }) async {
    final key = _convKey(conversationId, isGroup: isGroup);
    _chatAppearances[key] = next.copyWith(rev: next.rev + 1, setByMe: true);
    _unsentLooks[key] =
        (id: conversationId, isGroup: isGroup, failedAt: null);
    notifyListeners();
    // Debounced: the dim slider reports every drag step.
    _themeShareTimers[key]?.cancel();
    _themeShareTimers[key] = Timer(
      const Duration(milliseconds: 800),
      () => unawaited(_sendSharedLook(conversationId, isGroup: isGroup)),
    );
    await _persistChatAppearances();
  }

  /// Retries looks that could not be sent when they were changed.
  Future<void> _flushUnsentLooks() async {
    for (final e in _unsentLooks.entries.toList()) {
      final failed = e.value.failedAt;
      if (_themeShareTimers[e.key]?.isActive == true ||
          (failed != null &&
              DateTime.now().difference(failed) <
                  const Duration(seconds: 20))) {
        continue;
      }
      await _sendSharedLook(e.value.id, isGroup: e.value.isGroup);
    }
  }

  /// Members who miss this packet catch up from the next presence packet.
  Future<void> _sendSharedLook(String id, {required bool isGroup}) async {
    final me = _identity;
    if (me == null || !_bleReceiveEnabled || !_ble.hasAnyNearbyPeers) return;
    if (!isGroup && _blockedIds.contains(id.toLowerCase())) return;
    final key = _convKey(id, isGroup: isGroup);
    _unsentLooks.remove(key);
    _lastThemeSendAt[key] = DateTime.now();
    try {
      final look = appearanceForChat(id, isGroup: isGroup);
      final shared = look.toShared();
      final envelope = RichPayloadEnvelope(
        kind: isGroup ? RichMessageKind.groupHello : RichMessageKind.profile,
        senderName: me.nickname,
        chatTheme: shared,
        imageBytes: shared['cw'] == null
            ? null
            : await File(look.customWallpaperPath!).readAsBytes(),
      );
      if (isGroup) {
        final grp = await _db.getGroupById(id);
        if (grp == null) return;
        await _router.sendGroupEnvelope(
          groupId: grp.groupId,
          groupSecretKeyBytes: grp.secretKeyBytes,
          envelope: envelope,
        );
      } else {
        final peer = await _db.getPeerById(id);
        if (peer == null) return;
        await _router.sendDirectEnvelope(
          recipientUserId: peer.userId,
          recipientPublicKeyBytes: peer.publicKeyBytes,
          envelope: envelope,
        );
      }
    } catch (e) {
      _unsentLooks[key] =
          (id: id, isGroup: isGroup, failedAt: DateTime.now());
      debugPrint('Chat theme not shared yet: $e');
    }
  }

  /// Applies a newer look from another member, or answers with ours if theirs is older.
  Future<void> _mergeSharedLook(
    RichPayloadEnvelope env,
    String convId, {
    required bool isGroup,
  }) async {
    final theirs = env.chatTheme;
    if (theirs == null) return;
    final key = _convKey(convId, isGroup: isGroup);
    final mine = appearanceForChat(convId, isGroup: isGroup);
    final order = ChatAppearance.compareShared(theirs, mine.toShared());
    if (order == 0) return;

    if (order < 0) {
      final last = _lastThemeSendAt[key];
      if ((isGroup && !mine.setByMe) ||
          (last != null &&
              DateTime.now().difference(last) < const Duration(seconds: 20))) {
        return;
      }
      unawaited(_sendSharedLook(convId, isGroup: isGroup));
      return;
    }

    String? photoPath;
    if (theirs['cw'] != null) {
      // Photo missing: stay on the old look, and our next ping makes them resend it.
      final photo = env.imageBytes;
      if (photo == null || photo.length != theirs['cw']) return;
      photoPath = await _writeChatWallpaper(key, photo);
    }
    // Read again: the look may have changed here while the photo was being saved.
    final current = appearanceForChat(convId, isGroup: isGroup);
    if (ChatAppearance.compareShared(theirs, current.toShared()) <= 0) return;
    _chatAppearances[key] = current.adoptShared(theirs, photoPath: photoPath);
    notifyListeners();
    await _persistChatAppearances();
    await _deleteOldWallpaper(current.customWallpaperPath, keep: photoPath);
  }

  /// A new file name per photo, because Flutter caches decoded images by path.
  Future<String> _writeChatWallpaper(String key, Uint8List bytes) async {
    final dir = await getDatabasesPath();
    final safeKey = key.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final dst = File(p.join(dir, 'drim_wall_${safeKey}_$stamp.jpg'));
    await dst.writeAsBytes(bytes, flush: true);
    return dst.path;
  }

  Future<void> _deleteOldWallpaper(String? path, {String? keep}) async {
    if (path == null || path == keep || path == _customWallpaperPath) return;
    try {
      await File(path).delete();
    } catch (_) {}
  }

  Future<bool> unlockOrEquipChatFinish({
    required String conversationId,
    required bool isGroup,
    required DrimFinish finish,
  }) async {
    final unlocked =
        finish.sparkCost == 0 || _unlockedShopKeys.contains(finish.shopKey);
    if (!unlocked) {
      if (_sparkBalance < finish.sparkCost) return false;
      _sparkBalance -= finish.sparkCost;
      _unlockedShopKeys.add(finish.shopKey);
      await _db.setPref(_kPrefSparks, '$_sparkBalance');
      await _persistUnlockedShop();
    }
    final cur = appearanceForChat(conversationId, isGroup: isGroup);
    await _updateSharedLook(
      conversationId,
      isGroup: isGroup,
      next: cur.copyWith(finish: finish),
    );
    return true;
  }

  Future<bool> unlockOrEquipChatWallpaper({
    required String conversationId,
    required bool isGroup,
    required DrimChatWallpaper wall,
  }) async {
    final unlocked =
        wall.sparkCost == 0 || _unlockedShopKeys.contains(wall.shopKey);
    if (!unlocked) {
      if (_sparkBalance < wall.sparkCost) return false;
      _sparkBalance -= wall.sparkCost;
      _unlockedShopKeys.add(wall.shopKey);
      await _db.setPref(_kPrefSparks, '$_sparkBalance');
      await _persistUnlockedShop();
    }
    final cur = appearanceForChat(conversationId, isGroup: isGroup);
    await _updateSharedLook(
      conversationId,
      isGroup: isGroup,
      next: cur.copyWith(wallpaper: wall, clearCustomWallpaper: true),
    );
    await _deleteOldWallpaper(cur.customWallpaperPath);
    return true;
  }

  Future<bool> unlockOrEquipChatBubble({
    required String conversationId,
    required bool isGroup,
    required DrimBubbleStyle style,
  }) async {
    final unlocked =
        style.sparkCost == 0 || _unlockedShopKeys.contains(style.shopKey);
    if (!unlocked) {
      if (_sparkBalance < style.sparkCost) return false;
      _sparkBalance -= style.sparkCost;
      _unlockedShopKeys.add(style.shopKey);
      await _db.setPref(_kPrefSparks, '$_sparkBalance');
      await _persistUnlockedShop();
    }
    final key = _convKey(conversationId, isGroup: isGroup);
    final existing = _chatAppearances[key];
    _chatAppearances[key] =
        (existing ?? const ChatAppearance()).copyWith(bubbleStyle: style);
    notifyListeners();
    await _persistChatAppearances();
    return true;
  }

  Future<void> setChatWallpaperBlur({
    required String conversationId,
    required bool isGroup,
    required bool enabled,
  }) async {
    final cur = appearanceForChat(conversationId, isGroup: isGroup);
    await _updateSharedLook(
      conversationId,
      isGroup: isGroup,
      next: cur.copyWith(wallpaperBlur: enabled),
    );
  }

  Future<void> setChatWallpaperDim({
    required String conversationId,
    required bool isGroup,
    required double dim,
  }) async {
    final cur = appearanceForChat(conversationId, isGroup: isGroup);
    await _updateSharedLook(
      conversationId,
      isGroup: isGroup,
      next: cur.copyWith(wallpaperDim: dim.clamp(0.0, 0.7)),
    );
  }

  Future<void> setChatCustomWallpaperBytes({
    required String conversationId,
    required bool isGroup,
    required Uint8List bytes,
  }) async {
    if (bytes.isEmpty) return;
    final path = await _writeChatWallpaper(
      _convKey(conversationId, isGroup: isGroup),
      bytes,
    );
    final cur = appearanceForChat(conversationId, isGroup: isGroup);
    await _updateSharedLook(
      conversationId,
      isGroup: isGroup,
      next: cur.copyWith(customWallpaperPath: path),
    );
    await _deleteOldWallpaper(cur.customWallpaperPath);
  }

  Future<void> setBiometricLockEnabled(bool value) async {
    _biometricLockEnabled = value;
    notifyListeners();
    await _db.setPref(_kPrefBiometricLock, value ? '1' : '0');
  }

  Future<void> setBiometricTimeoutSeconds(int seconds) async {
    final normalized =
        biometricTimeoutOptions.contains(seconds) ? seconds : 300;
    _biometricTimeoutSeconds = normalized;
    notifyListeners();
    await _db.setPref(_kPrefBiometricTimeoutSec, '$normalized');
  }

  Future<void> updateLocalStatus(String text) async {
    final clean = text.trim();
    final clipped = clean.length > 36 ? clean.substring(0, 36) : clean;
    _localStatusText = clipped;
    notifyListeners();
    await _db.setPref(_kPrefStatusText, clipped);
    unawaited(_broadcastProfileSyncToNearbyFriends());
  }

  /// Sends a tactile 1-tap Offline Nudge (`⚡`) to buzz a friend's phone over BLE mesh.
  Future<void> sendNudge(PeerContact peer) async {
    await sendToPeer(
      peer: peer,
      kind: RichMessageKind.nudge,
      text: '⚡',
    );
  }

  Future<void> togglePinPeer(String userId) async {
    final peer = findContact(userId);
    if (peer == null) return;
    await _db.setPeerPinned(peer.userId, pinned: !peer.isPinned);
    await _refreshLists();
  }

  Future<void> togglePinGroup(String groupId) async {
    final grp = findGroup(groupId);
    if (grp == null) return;
    await _db.setGroupPinned(grp.groupId, pinned: !grp.isPinned);
    await _refreshLists();
  }

  Future<bool> renameGroup(String groupId, String newName) async {
    final me = _identity;
    final clean = newName.trim();
    if (me == null || clean.length < 2) return false;
    final grp = await _db.getGroupById(groupId);
    if (grp == null) return false;
    if (grp.creatorId != null &&
        grp.creatorId!.toLowerCase() != me.userId.toLowerCase()) {
      return false;
    }
    await _db.renameGroup(grp.groupId, clean);
    final sysMsg = ChatMessage(
      msgId: ByteCodec.toHex(MeshPacket.generateRandomMsgId()),
      conversationId: grp.groupId,
      isGroup: true,
      isOutgoing: true,
      kind: RichMessageKind.system,
      body: '${me.nickname} → $clean',
      senderUserId: me.userId,
      senderName: me.nickname,
      createdAt: DateTime.now(),
      status: ChatMessageStatus.delivered,
    );
    await _db.insertMessage(sysMsg);
    await _reloadConversation(grp.groupId, isGroup: true);

    if (_bleReceiveEnabled) {
      try {
        await _router.sendGroupEnvelope(
          groupId: grp.groupId,
          groupSecretKeyBytes: grp.secretKeyBytes,
          envelope: RichPayloadEnvelope(
            kind: RichMessageKind.groupRename,
            text: clean,
            senderName: me.nickname,
          ),
        );
      } catch (_) {}
    }
    return true;
  }

  /// Toggles or switches the local user's emoji reaction on a message and syncs it E2EE.
  Future<void> toggleReaction({
    required String conversationId,
    required bool isGroup,
    required String targetMsgId,
    required String emoji,
  }) async {
    final me = _identity;
    if (me == null) return;
    final convLower = conversationId.toLowerCase();
    final msgLower = targetMsgId.toLowerCase();
    final myId = me.userId.toLowerCase();
    final key = _convKey(convLower, isGroup: isGroup);

    final existing = _reactionsByConv[key]?[msgLower] ?? const [];
    String? currentMine;
    for (final r in existing) {
      if (r.reactorUserId.toLowerCase() == myId) {
        currentMine = r.emoji;
        break;
      }
    }
    final nextEmoji = currentMine == emoji ? '' : emoji;
    await _db.setMessageReaction(
      conversationId: convLower,
      msgId: msgLower,
      reactorUserId: myId,
      emoji: nextEmoji,
    );
    _reactionsByConv[key] = await _db.getReactionsForConversation(convLower);
    notifyListeners();

    if (!_bleReceiveEnabled) return;
    final env = RichPayloadEnvelope(
      kind: RichMessageKind.reaction,
      text: nextEmoji,
      replyToMsgId: msgLower,
      senderName: me.nickname,
    );
    try {
      if (isGroup) {
        final grp = await _db.getGroupById(convLower);
        if (grp != null) {
          await _router.sendGroupEnvelope(
            groupId: grp.groupId,
            groupSecretKeyBytes: grp.secretKeyBytes,
            envelope: env,
            ttlOverride: 4,
          );
        }
      } else {
        final peer = await _db.getPeerById(convLower);
        if (peer != null) {
          await _router.sendDirectEnvelope(
            recipientUserId: peer.userId,
            recipientPublicKeyBytes: peer.publicKeyBytes,
            envelope: env,
            ttlOverride: 4,
          );
        }
      }
    } catch (_) {
      // Best-effort offline sync
    }
  }

  /// Exports encrypted offline backup string (`DRIMBACKUP1:...`) containing identity keys,
  /// friends, groups, Spark balance, and unlocked cosmetics.
  Future<String> exportEncryptedBackup(String passphrase) async {
    final me = _identity;
    if (me == null) {
      throw StateError('No local identity to export');
    }
    final allPeers = await _db.getPeersWithLatestMessage(includeBlocked: true);
    final allGroups = await _db.getGroupsWithLatestMessage();
    final payload = DrimBackupPayload(
      identity: me,
      localAvatarBytes: _localAvatarBytes,
      sparkBalance: _sparkBalance,
      relayedCount: _relayedCount,
      finishId: _activeFinish.id,
      qrStyleId: _activeQrStyle.id,
      avatarFrameId: _activeAvatarFrame.id,
      bubbleStyleId: _activeBubbleStyle.id,
      wallpaperId: _activeWallpaper.id,
      wallpaperBlur: _wallpaperBlur,
      wallpaperDim: _wallpaperDim,
      statusText: _localStatusText,
      chatStyles: {
        for (final e in _chatAppearances.entries)
          e.key: (Map<String, dynamic>.from(e.value.toJson())..remove('cw')),
      },
      unlockedItemIds: _unlockedShopKeys.toList()..sort(),
      peers: allPeers
          .map(
            (p) => DrimBackupPeer(
              userId: p.userId,
              nickname: p.nickname,
              publicKeyBytes: p.publicKeyBytes,
              avatarBytes: p.avatarBytes,
              isMutual: p.isMutual,
              isBlocked: p.isBlocked,
              isPinned: p.isPinned,
              avatarFrameId: p.avatarFrameId,
            ),
          )
          .toList(),
      groups: allGroups
          .map(
            (g) => DrimBackupGroup(
              groupId: g.groupId,
              name: g.name,
              secretKeyBytes: g.secretKeyBytes,
              creatorId: g.creatorId,
              creatorSignKey: g.creatorSignKey,
              keyEpoch: g.keyEpoch,
              isPinned: g.isPinned,
            ),
          )
          .toList(),
    );
    return DrimBackupService.encryptBackup(
      payload: payload,
      passphrase: passphrase,
    );
  }

  /// Decrypts and restores identity keys, friends, groups, Spark balance, and cosmetics offline.
  Future<({int peers, int groups})> restoreEncryptedBackup({
    required String backupString,
    required String passphrase,
  }) async {
    final payload = await DrimBackupService.decryptBackup(
      encoded: backupString,
      passphrase: passphrase,
    );

    await stopVoicePlayback();
    await _ble.stop();

    final databaseKey = await _crypto.databaseKey(payload.identity);
    await _db.allowIdentityKey(databaseKey);
    await _crypto.restoreIdentity(payload.identity);
    _identity = payload.identity;
    await _db.unlock(databaseKey);

    _localAvatarBytes = payload.localAvatarBytes;
    await _db.setPref(
      _kPrefAvatar,
      _localAvatarBytes != null ? base64Encode(_localAvatarBytes!) : '',
    );

    _sparkBalance = payload.sparkBalance;
    _relayedCount = payload.relayedCount;
    _activeFinish = DrimFinish.fromId(payload.finishId);
    _activeQrStyle = DrimQrStyle.fromId(payload.qrStyleId);
    _activeAvatarFrame = DrimAvatarFrame.fromId(payload.avatarFrameId);
    _activeBubbleStyle = DrimBubbleStyle.fromId(payload.bubbleStyleId);
    _activeWallpaper = DrimChatWallpaper.fromId(payload.wallpaperId);
    _wallpaperBlur = payload.wallpaperBlur;
    _wallpaperDim = payload.wallpaperDim.clamp(0.0, 0.7);
    _localStatusText = payload.statusText.trim();
    _chatAppearances
      ..clear()
      ..addEntries(
        payload.chatStyles.entries.map(
          (e) => MapEntry(e.key, ChatAppearance.fromJson(e.value)),
        ),
      );
    _unlockedShopKeys = {
      ..._defaultFreeShopKeys(),
      ...payload.unlockedItemIds,
      _activeFinish.shopKey,
      _activeQrStyle.shopKey,
      _activeAvatarFrame.shopKey,
      _activeBubbleStyle.shopKey,
      _activeWallpaper.shopKey,
    };

    await _db.setPref(_kPrefSparks, '$_sparkBalance');
    await _db.setPref(_kPrefRelayed, '$_relayedCount');
    await _db.setPref(_kPrefFinish, _activeFinish.id);
    await _db.setPref(_kPrefQrStyle, _activeQrStyle.id);
    await _db.setPref(_kPrefAvatarFrame, _activeAvatarFrame.id);
    await _db.setPref(_kPrefBubbleStyle, _activeBubbleStyle.id);
    await _db.setPref(_kPrefWallpaper, _activeWallpaper.id);
    await _db.setPref(_kPrefWallpaperBlur, _wallpaperBlur ? '1' : '0');
    await _db.setPref(_kPrefWallpaperDim, _wallpaperDim.toStringAsFixed(2));
    await _db.setPref(_kPrefStatusText, _localStatusText);
    await _persistChatAppearances();
    await _persistUnlockedShop();

    for (final p in payload.peers) {
      await _db.upsertPeer(
        userId: p.userId,
        nickname: p.nickname,
        publicKeyBytes: p.publicKeyBytes,
        avatarBytes: p.avatarBytes,
        avatarFrameId: p.avatarFrameId,
      );
      if (p.isMutual) await _db.markPeerMutual(p.userId);
      if (p.isBlocked) await _db.setPeerBlocked(p.userId, blocked: true);
      if (p.isPinned) await _db.setPeerPinned(p.userId, pinned: true);
    }

    for (final g in payload.groups) {
      await _db.upsertGroup(
        groupId: g.groupId,
        name: g.name,
        secretKeyBytes: g.secretKeyBytes,
        creatorId: g.creatorId,
        keyEpoch: g.keyEpoch,
      );
      if (g.creatorId != null && g.creatorSignKey != null) {
        await _db.saveSigningKey(
          scope: g.groupId,
          userId: g.creatorId!,
          publicKey: g.creatorSignKey!,
          overwrite: true,
        );
      }
      if (g.isPinned) await _db.setGroupPinned(g.groupId, pinned: true);
      await _db.upsertGroupMember(
        groupId: g.groupId,
        userId: payload.identity.userId,
        nickname: payload.identity.nickname,
        avatarBytes: _localAvatarBytes,
      );
      _membersByGroup[g.groupId.toLowerCase()] =
          await _db.getGroupMembers(g.groupId);
    }

    await _refreshLists();
    if (_bleReceiveEnabled && _permissionsSetupDone) {
      await _startMeshStack(payload.identity);
    }
    notifyListeners();
    return (peers: payload.peers.length, groups: payload.groups.length);
  }

  Future<void> setBleReceiveEnabled(bool value) async {
    if (_bleReceiveEnabled == value) return;
    _bleReceiveEnabled = value;
    notifyListeners();
    await _db.setPref(_kPrefBleReceive, value ? '1' : '0');

    final me = _identity;
    if (me == null) return;
    await _syncRadio();
    if (value) unawaited(_flushQueuedOutbox());
  }

  Future<void> setBackgroundReceive(bool value) async {
    if (_backgroundReceive == value) return;
    _backgroundReceive = value;
    notifyListeners();
    await _db.setPref(_kPrefBackgroundReceive, value ? '1' : '0');
    // Android has to start or stop its background service while the app is on screen.
    if (_ble.isRunning) {
      await _ble.start(localUserId: _identity!.userId, inBackground: value);
    }
  }

  Future<void> _radioQueue = Future.value();

  /// Turns Bluetooth and the periodic work on or off to match the settings and whether
  /// the app is on screen. Runs one change at a time.
  Future<void> _syncRadio() =>
      _radioQueue = _radioQueue.then((_) => _applyRadio()).catchError((Object e) {
        debugPrint('Radio change failed: $e');
      });

  bool get _wantsRadio =>
      _meshStarted &&
      _identity != null &&
      _bleReceiveEnabled &&
      (_onScreen || _backgroundReceive);

  Future<void> _applyRadio() async {
    if (_wantsRadio) {
      _outboxTimer ??=
          Timer.periodic(const Duration(seconds: 3), (_) => _periodicWork());
      if (!_ble.isRunning) {
        await _ble.start(
          localUserId: _identity!.userId,
          inBackground: _backgroundReceive,
        );
      }
      return;
    }
    if (_ble.isRunning) {
      // Someone who sends and at once locks the phone expects the message to go out.
      await _ble.waitUntilSent(const Duration(seconds: 5));
      if (_wantsRadio) return;
    }
    _outboxTimer?.cancel();
    _outboxTimer = null;
    if (_ble.isRunning) await _ble.stop();
  }

  void _periodicWork() {
    // Meeting someone already triggers sending at once; off screen, save battery.
    if (!_onScreen && ++_hiddenTicks % 5 != 0) return;
    unawaited(() async {
      await _remindOpenSos();
      if (!_ble.hasAnyNearbyPeers && _ble.connectedWifiPeerIds.isEmpty) return;
      await _flushQueuedOutbox();
      await _flushGroupKeyNotices();
      await _flushUnsentLooks();
      await _router.onNearbyPeersChanged(_nearbyPeers);
    }());
  }

  /// The app left the screen: go on receiving with less power, or stop if so chosen.
  Future<void> onAppHidden() async {
    if (!_onScreen) return;
    _onScreen = false;
    _ble.onScreen = false;
    if (!_backgroundReceive) await stopVoicePlayback();
    await _syncRadio();
  }

  Future<void> setMultiHopEnabled(bool value) async {
    _multiHopEnabled = value;
    _router.enableMultiHopRelay = value;
    _dataMule.enabled = value;
    notifyListeners();
    await _db.setPref(_kPrefMultiHop, value ? '1' : '0');
  }

  Future<void> setWifiBurstEnabled(bool value) async {
    _wifiBurstEnabled = value;
    notifyListeners();
    await _db.setPref(_kPrefWifiBurst, value ? '1' : '0');
    await _ble.setWifiBurstEnabled(value);
  }

  Future<void> setSendReadReceiptsEnabled(bool value) async {
    _sendReadReceiptsEnabled = value;
    notifyListeners();
    await _db.setPref(_kPrefReadReceipts, value ? '1' : '0');
  }

  Future<void> setHideNotificationPreviews(bool value) async {
    _hideNotificationPreviews = value;
    notifyListeners();
    await _db.setPref(_kPrefHidePreviews, value ? '1' : '0');
  }

  Future<void> setHideScreenInAppSwitcher(bool value) async {
    _hideScreenInAppSwitcher = value;
    notifyListeners();
    await _db.setPref(_kPrefHideSwitcher, value ? '1' : '0');
  }

  Future<void> setAppLanguage(String code) async {
    if (code != 'system' && code != 'en' && code != 'th') return;
    _appLanguage = code;
    notifyListeners();
    await _db.setPref(_kPrefLanguage, code);
  }

  Future<void> refreshStorageStats() async {
    _storageStats = await _db.getStorageStats();
    notifyListeners();
  }

  Future<int> setRetentionDays(int days) async {
    if (days != 0 && days != 1 && days != 7 && days != 30) return 0;
    _retentionDays = days;
    await _db.setPref(_kPrefRetentionDays, '$days');
    var pruned = 0;
    if (days > 0) {
      pruned = await _db.pruneExpiredMessages(retentionDays: days);
    }
    _messagesByConv.clear();
    _storageStats = await _db.getStorageStats();
    await _refreshLists();
    return pruned;
  }

  Future<int> clearStoredMedia() async {
    final removed = await _db.clearAllMediaBlobs();
    _messagesByConv.clear();
    _storageStats = await _db.getStorageStats();
    await _refreshLists();
    return removed;
  }

  Future<void> blockPeer(String userId) async {
    final id = userId.toLowerCase();
    await _db.setPeerBlocked(id, blocked: true);
    _publicMeshMessages.removeWhere((m) => m.senderUserId.toLowerCase() == id);
    await _refreshLists();
  }

  Future<void> unblockPeer(String userId) async {
    final id = userId.toLowerCase();
    await _db.setPeerBlocked(id, blocked: false);
    await _refreshLists();
  }

  Future<void> togglePlayVoice(String msgId, Uint8List bytes) async {
    final id = msgId.toLowerCase();
    if (_playingVoiceMsgId == id) {
      await stopVoicePlayback();
      return;
    }
    _playingVoiceMsgId = id;
    notifyListeners();
    final ok = await _ble.nativePlatform.playVoiceBytes(bytes: bytes, msgId: id);
    if (!ok && _playingVoiceMsgId == id) {
      _playingVoiceMsgId = null;
      notifyListeners();
    }
  }

  Future<void> stopVoicePlayback() async {
    _playingVoiceMsgId = null;
    notifyListeners();
    await _ble.nativePlatform.stopVoicePlayback();
  }

  void clearPublicMeshMessages() {
    _publicMeshMessages.clear();
    notifyListeners();
  }

  Future<void> sendPublicMeshMessage({
    RichMessageKind kind = RichMessageKind.text,
    String text = '',
    Uint8List? audioBytes,
    int? audioDurationMs,
    String? spotLabel,
  }) async {
    final me = _identity;
    if (me == null) return;
    final cleanText = text.trim();
    if (kind == RichMessageKind.text && cleanText.isEmpty) return;

    final msgId = ByteCodec.toHex(MeshPacket.generateRandomMsgId());
    final env = RichPayloadEnvelope(
      kind: kind,
      text: cleanText,
      senderName: me.nickname,
      audioBytes: audioBytes,
      audioDurationMs: audioDurationMs,
      spotLabel: spotLabel,
    );

    _appendPublicMeshMessage(
      PublicMeshMessage(
        msgId: msgId,
        senderUserId: me.userId,
        senderName: me.nickname,
        isOutgoing: true,
        kind: kind,
        body: cleanText,
        audioBytes: audioBytes,
        audioDurationMs: audioDurationMs,
        spotLabel: spotLabel,
        hopCount: 1,
        createdAt: DateTime.now(),
      ),
    );
    notifyListeners();

    await _router.sendGroupEnvelope(
      groupId: publicMeshGroupId,
      groupSecretKeyBytes: publicMeshKeyBytes,
      envelope: env,
      existingMsgIdHex: msgId,
      ttlOverride: 4,
    );
  }

  void _appendPublicMeshMessage(PublicMeshMessage msg) {
    _publicMeshMessages.add(msg);
    if (_publicMeshMessages.length > _maxPublicMeshMessages) {
      _publicMeshMessages.removeRange(
        0,
        _publicMeshMessages.length - _maxPublicMeshMessages,
      );
    }
  }

  /// Irreversibly wipes all local chats, friends, groups, custody packets, prefs, and identity keys.
  Future<void> panicWipe() async {
    for (final t in _themeShareTimers.values) {
      t.cancel();
    }
    _themeShareTimers.clear();
    for (final t in _groupAckTimers.values) {
      t.cancel();
    }
    _groupAckTimers.clear();

    await stopVoicePlayback();
    _meshStarted = false;
    await _ble.stop();
    await _syncRadio();
    await _db.wipeAllData();
    await _crypto.clearIdentity();
    _router.clearSeenCache();

    // Remove any stored custom chat wallpaper image files on disk
    try {
      final dbDir = Directory(await getDatabasesPath());
      if (await dbDir.exists()) {
        await for (final entity in dbDir.list()) {
          if (entity is File) {
            final base = p.basename(entity.path);
            if (base == 'drim_custom_wallpaper.jpg' ||
                (base.startsWith('drim_wall_') && base.endsWith('.jpg'))) {
              try {
                await entity.delete();
              } catch (_) {}
            }
          }
        }
      }
    } catch (_) {}

    _identity = null;
    _localAvatarBytes = null;
    _activeFinish = DrimFinish.voltField;
    _activeQrStyle = DrimQrStyle.obsidian;
    _activeAvatarFrame = DrimAvatarFrame.none;
    _activeBubbleStyle = DrimBubbleStyle.matteClassic;
    _activeWallpaper = DrimChatWallpaper.pureOled;
    _wallpaperBlur = false;
    _wallpaperDim = 0.0;
    _customWallpaperPath = null;
    _chatAppearances.clear();
    _chatNotifSounds.clear();
    _unsentLooks.clear();
    _lastThemeSendAt.clear();
    _unlockedShopKeys = _defaultFreeShopKeys();
    _biometricLockEnabled = false;
    _biometricTimeoutSeconds = 300;
    _permissionsSetupDone = false;
    _localStatusText = '';
    _peerStatusById.clear();
    _bleReceiveEnabled = true;
    _backgroundReceive = true;
    _meshStarted = false;
    _multiHopEnabled = true;
    _wifiBurstEnabled = true;
    _sendReadReceiptsEnabled = true;
    _hideNotificationPreviews = false;
    _hideScreenInAppSwitcher = false;
    _appLanguage = 'system';
    _retentionDays = 30;
    _storageStats = const DrimStorageStats();
    _relayedCount = 0;
    _sparkBalance = 25;
    _activeConversationKey = null;
    _contacts = const [];
    _blockedContacts = const [];
    _blockedIds = const {};
    _groups = const [];
    _nearbyPeers = const [];
    _lastKnownNearbyIds = const {};
    _messagesByConv.clear();
    _reactionsByConv.clear();
    _membersByGroup.clear();
    _groupReadCountsByGroup.clear();
    _lastReadSentByConv.clear();
    _groupAcks.clear();
    _pendingGroupAcks.clear();
    _unackedResendCount.clear();
    _lastResendAt.clear();
    _lastKeyNoticeAt.clear();
    _openSos.clear();
    _cancelledMsgIds.clear();
    _lastGroupHelloAt.clear();
    _lastMutualPingAt.clear();
    _lastPresencePingAt.clear();
    _publicMeshMessages.clear();
    _publicMeshRateBySender.clear();
    await _dataMule.refreshCount();
    notifyListeners();
  }

  Future<void> completeOnboarding(
    String nickname, {
    Uint8List? avatarBytes,
  }) async {
    final created = await _crypto.createIdentity(nickname: nickname);
    _identity = created;
    await _db.unlock(await _crypto.databaseKey(created));
    _permissionsSetupDone = false;
    await _db.setPref(_kPrefPermissionsDone, '0');
    if (avatarBytes != null && avatarBytes.isNotEmpty) {
      _localAvatarBytes = avatarBytes;
      await _db.setPref(_kPrefAvatar, base64Encode(avatarBytes));
    }
    notifyListeners();
  }

  /// Marks the first-launch Permissions Setup wizard complete and starts the BLE mesh stack.
  Future<void> completePermissionsSetup() async {
    _permissionsSetupDone = true;
    await _db.setPref(_kPrefPermissionsDone, '1');
    notifyListeners();
    final me = _identity;
    if (me != null) {
      await _startMeshStack(me);
    }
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
      avatarFrameId: _activeAvatarFrame.id,
      statusText: _localStatusText,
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
        // A friend just opened the app / came back into BLE range: reset unacked retry
        // counters so any waiting/unacked messages get delivered immediately!
        _unackedResendCount.clear();
        _lastResendAt.clear();
        // Priority: deliver the user's waiting outbox FIRST, then relay custody & announce presence
        // so friends holding queued messages for us flush them right on the Chats home screen!
        unawaited(() async {
          await _flushQueuedOutbox();
          await _router.onNearbyPeersChanged(list);
          await _announcePresenceToNearbyFriends();
        }());
      }
    });
    _wifiPeersSub ??= _ble.wifiPeersStream.listen((wifiPeers) {
      notifyListeners();
      if (wifiPeers.isNotEmpty && _bleReceiveEnabled) {
        _unackedResendCount.clear();
        _lastResendAt.clear();
        unawaited(() async {
          await _flushQueuedOutbox();
          await _announcePresenceToNearbyFriends();
        }());
      }
    });
    _voiceEndedSub ??= _ble.voicePlaybackEndedStream.listen((msgId) {
      if (_playingVoiceMsgId != null &&
          (msgId.isEmpty || _playingVoiceMsgId == msgId.toLowerCase())) {
        _playingVoiceMsgId = null;
        notifyListeners();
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
    _prekeyMissSub ??= _router.prekeyMisses.listen((userId) async {
      final friend = findContact(userId);
      final last = _lastPresencePingAt[userId];
      if (friend == null ||
          (last != null &&
              DateTime.now().difference(last) < const Duration(seconds: 5))) {
        return;
      }
      _lastPresencePingAt[userId] = DateTime.now();
      await _sendMutualProfileHandshake(friend);
    });
    // Lets group passes shown on this phone include our own signing key.
    await _db.saveSigningKey(
      scope: DrimDatabase.friendScope,
      userId: me.userId,
      publicKey: await _crypto.signingPublicKey(),
      overwrite: true,
    );
    for (final g in _groups) {
      _groupAcks[g.groupId] = await _db.getGroupAcks(g.groupId);
    }
    _progressSub ??= _ble.transferProgressStream.listen((p) {
      _activeTransferProgress = p >= 0.995 ? null : p;
      notifyListeners();
    });
    _router.startListening();
    _meshStarted = true;
    await _syncRadio();
    if (_ble.isRunning) {
      // Announce presence & flush outbox shortly after cold launch so messages arrive on Home Chats
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 1200), () async {
          if (!_ble.isRunning || _identity == null) return;
          await _ble.syncConnectedPeers();
          await _flushQueuedOutbox();
          await _announcePresenceToNearbyFriends();
        }),
      );
    }
  }

  Future<void> refreshBleRadar() async {
    if (!_bleReceiveEnabled) return;
    await _ble.refreshDiscovery();
    unawaited(_router.onNearbyPeersChanged(_nearbyPeers));
    unawaited(_flushQueuedOutbox());
    unawaited(_announcePresenceToNearbyFriends());
  }

  /// Called when the user brings DrimLink back to the foreground (even right on the Home Chats screen).
  /// Refreshes BLE discovery, flushes any queued outbox messages, and sends a tiny encrypted
  /// presence ping to nearby paired friends so they immediately flush any messages queued for us!
  Future<void> onAppResumed() async {
    unawaited(refreshUiPreferences());
    _onScreen = true;
    _ble.onScreen = true;
    await _syncRadio();
    if (_identity == null || !_bleReceiveEnabled) return;
    _unackedResendCount.clear();
    _lastResendAt.clear();
    await _ble.refreshDiscovery();
    unawaited(() async {
      await _flushQueuedOutbox();
      await _router.onNearbyPeersChanged(_nearbyPeers);
      await _announcePresenceToNearbyFriends(force: true);
    }());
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
        keyEpoch: groupInvite.keyEpoch,
      );
      if (groupInvite.creatorId != null && groupInvite.creatorSignKey != null) {
        await _db.saveSigningKey(
          scope: groupInvite.groupId,
          userId: groupInvite.creatorId!,
          publicKey: groupInvite.creatorSignKey!,
          overwrite: true,
        );
      }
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
      if (_ble.isUserNearby(peer.userId)) {
        unawaited(_sendMutualProfileHandshake(peer));
      }
    }
    return QrScanOutcome.peer(peer);
  }

  Future<void> _sendMutualProfileHandshake(PeerContact peer) async {
    final me = _identity;
    if (me == null || !_bleReceiveEnabled) return;
    if (_blockedIds.contains(peer.userId.toLowerCase())) return;
    try {
      await _router.sendDirectEnvelope(
        recipientUserId: peer.userId,
        recipientPublicKeyBytes: peer.publicKeyBytes,
        envelope: RichPayloadEnvelope(
          kind: RichMessageKind.profile,
          senderName: me.nickname,
          avatarBytes: _localAvatarBytes,
          avatarFrameId: _activeAvatarFrame.id,
          statusText: _localStatusText,
          chatTheme:
              appearanceForChat(peer.userId, isGroup: false).toShared(),
          control: {
            ...(await _crypto.currentPrekey()).toControl(),
            'sp': ByteCodec.toBase64UrlNoPad(await _crypto.signingPublicKey()),
          },
        ),
        ttlOverride: 2,
      );
    } catch (_) {}
  }

  /// Sends a tiny encrypted presence ping (`profile`, TTL 2) to nearby paired friends
  /// (both mutual and pending-mutual) when the app opens or a peer enters range,
  /// waking the friend's outbox immediately on the Chats Home screen without needing to open the chat!
  Future<void> _announcePresenceToNearbyFriends({bool force = false}) async {
    final now = DateTime.now();
    for (final friend in _contacts) {
      if (friend.isBlocked) continue;
      if (!_ble.isUserNearby(friend.userId)) continue;
      final id = friend.userId.toLowerCase();
      final last = _lastPresencePingAt[id];
      if (!force && last != null && now.difference(last) < const Duration(seconds: 12)) {
        continue;
      }
      _lastPresencePingAt[id] = now;
      _lastMutualPingAt[id] = now;
      await _sendMutualProfileHandshake(friend);
    }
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
          avatarFrameId: _activeAvatarFrame.id,
          text: '${me.nickname} เข้าร่วมกลุ่ม',
          control: await _groupIntroduction(group.groupId),
        ),
        carryIfAlone: true,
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
          avatarFrameId: _activeAvatarFrame.id,
          chatTheme:
              appearanceForChat(group.groupId, isGroup: true).toShared(),
          control: await _groupIntroduction(group.groupId),
        ),
      );
    } catch (_) {}
  }

  // MARK: - Verified senders, group receipts & group key changes

  /// Tells the group our public key (needed to hand us a new group key) and when we
  /// joined (so nobody re-sends us messages from before that).
  Future<Map<String, dynamic>> _groupIntroduction(String groupId) async {
    final me = _identity!;
    final members = await _db.getGroupMembers(groupId);
    final joinedAt = members
        .where((m) => m.userId == me.userId.toLowerCase())
        .map((m) => m.joinedAt.millisecondsSinceEpoch)
        .firstOrNull;
    return {
      'xp': ByteCodec.toBase64UrlNoPad(me.publicKeyBytes),
      if (joinedAt != null) 'j': joinedAt,
    };
  }

  /// The friend's rotating key, unless it is so old they may have erased it.
  Future<PeerPrekey?> _usablePrekeyFor(String userId) async {
    final prekey = await _db.getPeerPrekey(userId);
    if (prekey == null) return null;
    final age = DateTime.now().millisecondsSinceEpoch - prekey.createdAtMs;
    return age < const Duration(days: 3).inMilliseconds ? prekey : null;
  }

  /// A member who has ever signed must sign from then on, always with the same key.
  Future<bool> _isGenuineGroupSender(
    String groupId,
    String userId,
    Uint8List? signerKey,
  ) async {
    if (groupId.toLowerCase() == publicMeshGroupId) return true;
    final known = await _db.getSigningKey(groupId: groupId, userId: userId);
    if (known != null) return signerKey != null && listEquals(known, signerKey);
    if (signerKey != null) {
      await _db.saveSigningKey(
        scope: groupId,
        userId: userId,
        publicKey: signerKey,
      );
    }
    return true;
  }

  Future<void> _rememberFriendKeys(
    String friendId,
    Map<String, dynamic>? control,
  ) async {
    if (control == null) return;
    final prekey = PeerPrekey.fromControl(control);
    final latestPlausible = DateTime.now()
        .add(CryptoService.prekeyRotation)
        .millisecondsSinceEpoch;
    if (prekey != null && prekey.createdAtMs < latestPlausible) {
      await _db.savePeerPrekey(friendId, prekey);
    }
    final signingKey = _keyFrom(control['sp']);
    if (signingKey != null) {
      await _db.saveSigningKey(
        scope: DrimDatabase.friendScope,
        userId: friendId,
        publicKey: signingKey,
        overwrite: true,
      );
    }
  }

  static Uint8List? _keyFrom(Object? encoded) {
    if (encoded is! String) return null;
    try {
      final bytes = ByteCodec.fromBase64Url(encoded);
      return bytes.length == 32 ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  /// Confirms a group message to its author. Receipts are collected for a moment so a
  /// burst of messages costs one packet.
  void _queueGroupAck(String groupId, String authorId, String msgId) {
    final key = '$groupId|$authorId';
    _pendingGroupAcks.putIfAbsent(key, () => {}).add(msgId.toLowerCase());
    _groupAckTimers[key] ??= Timer(
      Duration(milliseconds: 900 + math.Random().nextInt(900)),
      () => unawaited(_sendGroupAcks(groupId, authorId)),
    );
  }

  Future<void> _sendGroupAcks(String groupId, String authorId) async {
    final key = '$groupId|$authorId';
    _groupAckTimers.remove(key);
    final ids = _pendingGroupAcks.remove(key);
    final me = _identity;
    if (ids == null || me == null) return;
    final group = await _db.getGroupById(groupId);
    if (group == null) return;
    final env = RichPayloadEnvelope(
      kind: RichMessageKind.groupHello,
      senderName: me.nickname,
      control: {
        ...await _groupIntroduction(groupId),
        'ack': ids.toList(),
      },
    );
    if (_ble.isUserNearby(authorId)) {
      try {
        await _router.sendGroupEnvelope(
          groupId: group.groupId,
          groupSecretKeyBytes: group.secretKeyBytes,
          envelope: env,
          targetUserId: authorId,
        );
        return;
      } catch (_) {
        // The author just left: let others carry the receipt instead.
      }
    }
    try {
      await _router.sendGroupEnvelope(
        groupId: group.groupId,
        groupSecretKeyBytes: group.secretKeyBytes,
        envelope: env,
        carryIfAlone: true,
      );
    } catch (_) {}
  }

  Future<void> _handleGroupAcks(
    String groupId,
    String memberId,
    List<dynamic> msgIds,
  ) async {
    for (final raw in msgIds.take(100)) {
      final msgId = '$raw'.toLowerCase();
      final isMine = await _db.recordGroupAck(
        groupId: groupId,
        msgId: msgId,
        userId: memberId,
      );
      if (!isMine) continue;
      _groupAcks[groupId] = await _db.getGroupAcks(groupId);
      final reach = groupReachFor(groupId, msgId);
      if (reach.total > 0 && reach.reached == reach.total) {
        await _dataMule.removeCustodyPacket(msgId);
        await _db.updateMessageStatus(msgId, ChatMessageStatus.delivered);
      }
    }
    await _reloadConversation(groupId, isGroup: true);
  }

  /// Members in range who still miss [message]. Only those whose version confirms
  /// messages, otherwise we would repeat ourselves to them forever.
  Future<List<String>> _nearbyMembersMissing(PendingMessage message) async {
    final myId = _identity?.userId.toLowerCase();
    final acked = _groupAcks[message.conversationId]?[message.msgId] ?? const {};
    return [
      for (final m in await _db.getGroupMembers(message.conversationId))
        if (m.userId != myId &&
            m.publicKeyBytes != null &&
            !m.joinedAt.isAfter(message.createdAt) &&
            !acked.contains(m.userId) &&
            _ble.isUserNearby(m.userId))
          m.userId,
    ];
  }

  /// Creator only: removes [userId] and gives everyone else a new group key, so the
  /// removed person cannot read anything sent from now on. Returns the members whose
  /// app is too old to receive the key; they have to scan the group pass again.
  Future<List<String>> removeGroupMember(String groupId, String userId) async {
    final me = _identity;
    final grp = await _db.getGroupById(groupId);
    if (me == null ||
        grp == null ||
        grp.creatorId?.toLowerCase() != me.userId.toLowerCase() ||
        userId.toLowerCase() == me.userId.toLowerCase()) {
      return const [];
    }
    final gid = grp.groupId;
    final unreachable = [
      for (final m in await _db.getGroupMembers(gid))
        if (m.publicKeyBytes == null &&
            m.userId != me.userId.toLowerCase() &&
            m.userId != userId.toLowerCase())
          m.nickname,
    ];
    await _db.removeMemberAndRotateKey(
      groupId: gid,
      removedUserId: userId,
      myUserId: me.userId,
      newKey: _crypto.generateGroupKey(),
      // Clock based, so a creator who restored an old backup still moves forward.
      epoch: math.max(
        grp.keyEpoch + 1,
        DateTime.now().millisecondsSinceEpoch,
      ),
      newNoticeId: () => ByteCodec.toHex(MeshPacket.generateRandomMsgId()),
    );
    _membersByGroup[gid] = await _db.getGroupMembers(gid);
    await _refreshLists();
    unawaited(_flushGroupKeyNotices());
    return unreachable;
  }

  /// Hands the current group key to each member privately until they confirm it.
  Future<void> _flushGroupKeyNotices() async {
    if (!_bleReceiveEnabled || !_ble.hasAnyNearbyPeers) return;
    final now = DateTime.now();
    for (final notice in await _db.getGroupKeyNotices()) {
      final direct = _ble.isUserNearby(notice.userId);
      final last = _lastKeyNoticeAt[notice.msgId];
      final wait =
          direct ? const Duration(seconds: 10) : const Duration(minutes: 10);
      if (last != null && now.difference(last) < wait) continue;
      final grp = await _db.getGroupById(notice.groupId);
      // A disbanded group is already gone here.
      if (grp == null && !notice.isRemoved) continue;
      _lastKeyNoticeAt[notice.msgId] = now;
      try {
        await _router.sendDirectEnvelope(
          recipientUserId: notice.userId,
          recipientPublicKeyBytes: notice.publicKeyBytes,
          existingMsgIdHex: notice.msgId,
          envelope: RichPayloadEnvelope(
            kind: RichMessageKind.profile,
            control: {
              'rk': {
                'g': notice.groupId,
                'e': grp?.keyEpoch ?? now.millisecondsSinceEpoch,
                if (!notice.isRemoved) ...{
                  'k': ByteCodec.toBase64UrlNoPad(grp!.secretKeyBytes),
                  // Whoever is no longer on this list has been removed.
                  'm': [
                    for (final m in await _db.getGroupMembers(grp.groupId))
                      m.userId,
                  ],
                },
              },
            },
          ),
        );
      } catch (_) {}
    }
  }

  /// A key change counts only if it comes from the group's creator (proven by the
  /// 1-to-1 encryption it arrived in) and is newer than the key we have.
  Future<void> _handleGroupKeyNotice(String senderId, Object? raw) async {
    if (raw is! Map) return;
    final groupId = '${raw['g']}'.toLowerCase();
    final epoch = raw['e'];
    final grp = await _db.getGroupById(groupId);
    if (grp == null ||
        epoch is! int ||
        epoch <= grp.keyEpoch ||
        grp.creatorId?.toLowerCase() != senderId) {
      return;
    }
    if (raw['k'] == null) {
      await deleteGroup(groupId);
      if (!_groupDisbandedController.isClosed) {
        _groupDisbandedController.add(groupId);
      }
      return;
    }
    final newKey = _keyFrom(raw['k']);
    final current = raw['m'];
    if (newKey == null || current is! List) return;
    final currentIds = current.map((e) => '$e'.toLowerCase()).toSet();
    final myId = _identity?.userId.toLowerCase();
    await _db.applyNewGroupKey(
      groupId: groupId,
      newKey: newKey,
      epoch: epoch,
      removedUserIds: [
        for (final m in await _db.getGroupMembers(groupId))
          if (m.userId != myId && !currentIds.contains(m.userId)) m.userId,
      ],
    );
    _membersByGroup[groupId] = await _db.getGroupMembers(groupId);
    await _refreshLists();
  }

  // MARK: - Field test

  Future<void> startFieldTest() async {
    await _db.setPref(
      _kPrefFieldTest,
      jsonEncode({
        'at': DateTime.now().millisecondsSinceEpoch,
        'bat': await nativePlatform.getBatteryLevel(),
      }),
    );
  }

  /// Results so far, or null when no field test has been started.
  Future<({DateTime startedAt, FieldTestStats stats, int? batteryUsed})?>
      readFieldTest() async {
    final raw = await _db.getPref(_kPrefFieldTest);
    if (raw == null) return null;
    final saved = jsonDecode(raw) as Map<String, dynamic>;
    final startedAt = DateTime.fromMillisecondsSinceEpoch(saved['at'] as int);
    final before = saved['bat'] as int?;
    final now = await nativePlatform.getBatteryLevel();
    return (
      startedAt: startedAt,
      stats: await _db.getFieldTestStats(startedAt),
      batteryUsed: before == null || now == null ? null : before - now,
    );
  }

  // MARK: - SOS

  /// Repeats the alert on this phone every minute until the user answers the SOS.
  Future<void> _remindOpenSos() async {
    final now = DateTime.now();
    for (final sos in _openSos.values.toList()) {
      if (now.difference(sos.lastAlertAt) < const Duration(minutes: 1)) {
        continue;
      }
      sos.lastAlertAt = now;
      if (++sos.reminders > 10) {
        _openSos.remove(sos.incoming.msgId.toLowerCase());
        continue;
      }
      await _maybeNotify(
        incoming: sos.incoming,
        resolvedSenderName: sos.senderName,
        groupName: sos.groupName,
      );
    }
  }

  // MARK: - Conversation Lifecycle

  Future<void> openConversation(String id, {required bool isGroup}) async {
    final key = _convKey(id, isGroup: isGroup);
    _activeConversationKey = key;
    await _db.clearUnread(id, isGroup: isGroup);
    _messagesByConv[key] =
        await _db.getMessagesForConversation(id, isGroup: isGroup);
    _reactionsByConv[key] = await _db.getReactionsForConversation(id);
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
    if (me == null || !_bleReceiveEnabled || !_sendReadReceiptsEnabled) return;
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
    final key = _convKey(id, isGroup: false);
    _themeShareTimers.remove(key)?.cancel();
    _unsentLooks.remove(key);
    _lastThemeSendAt.remove(key);
    if (_chatNotifSounds.remove(key) != null) {
      await _persistChatNotifSounds();
    }
    final oldLook = _chatAppearances.remove(key);
    if (oldLook != null) {
      await _deleteOldWallpaper(oldLook.customWallpaperPath);
      await _persistChatAppearances();
    }
    _peerStatusById.remove(id);
    await _db.deletePeerAndHistory(id);
    _messagesByConv.remove(key);
    _reactionsByConv.remove(key);
    _lastReadSentByConv.remove(key);
    await _refreshLists();
  }

  Future<void> deleteGroup(String groupId) async {
    final id = groupId.toLowerCase();
    await _db.deleteGroupAndHistory(id);
    await _forgetGroup(id);
  }

  Future<void> _forgetGroup(String groupId) async {
    final id = groupId.toLowerCase();
    final key = _convKey(id, isGroup: true);
    _themeShareTimers.remove(key)?.cancel();
    _unsentLooks.remove(key);
    _lastThemeSendAt.remove(key);
    if (_chatNotifSounds.remove(key) != null) {
      await _persistChatNotifSounds();
    }
    final oldLook = _chatAppearances.remove(key);
    if (oldLook != null) {
      await _deleteOldWallpaper(oldLook.customWallpaperPath);
      await _persistChatAppearances();
    }
    _groupAcks.remove(id);
    _openSos.removeWhere((_, s) => s.incoming.groupId?.toLowerCase() == id);
    _messagesByConv.remove(key);
    _reactionsByConv.remove(key);
    _membersByGroup.remove(id);
    _groupReadCountsByGroup.remove(id);
    _lastReadSentByConv.remove(key);
    await _refreshLists();
  }

  Future<void> leaveGroup(String groupId) => deleteGroup(groupId);

  Future<void> disbandGroup(String groupId) async {
    final me = _identity;
    final grp = await _db.getGroupById(groupId);
    if (grp == null) return;
    if (me != null && grp.creatorId != null && grp.creatorId == me.userId) {
      // Members who are away, or whose radio misses this, get the notices queued below.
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
      await _db.disbandGroup(
        groupId: grp.groupId,
        myUserId: me.userId,
        newNoticeId: () => ByteCodec.toHex(MeshPacket.generateRandomMsgId()),
      );
      unawaited(_flushGroupKeyNotices());
    }
    await _forgetGroup(groupId);
  }

  // MARK: - Sending Messages, Photos, Stage Pins & SOS Alerts

  Future<void> sendToPeer({
    required PeerContact peer,
    RichMessageKind kind = RichMessageKind.text,
    String text = '',
    Uint8List? imageBytes,
    Uint8List? audioBytes,
    int? audioDurationMs,
    String? spotLabel,
    String? replyToMsgId,
    String? replyToPreview,
    String? replyToSenderName,
  }) async {
    final me = _identity;
    if (me == null) return;
    _openSos.remove(replyToMsgId?.toLowerCase());

    // Permanently stamp the user's personal bubble style active at send time.
    // Changing bubble styles later NEVER alters earlier messages!
    // (Over BLE, 'classic' is still omitted automatically = 0 extra bytes.)
    final bubbleId = _activeBubbleStyle.id;

    final msg = ChatMessage(
      msgId: ByteCodec.toHex(MeshPacket.generateRandomMsgId()),
      conversationId: peer.userId,
      isGroup: false,
      isOutgoing: true,
      kind: kind,
      body: text.trim(),
      imageBytes: imageBytes,
      audioBytes: audioBytes,
      audioDurationMs: audioDurationMs,
      spotLabel: spotLabel,
      senderUserId: me.userId,
      senderName: me.nickname,
      replyToMsgId: replyToMsgId,
      replyToPreview: replyToPreview,
      replyToSenderName: replyToSenderName,
      bubbleStyleId: bubbleId,
      createdAt: DateTime.now(),
      status: ChatMessageStatus.sending,
    );

    final livePeer =
        findContact(peer.userId) ?? (await _db.getPeerById(peer.userId)) ?? peer;
    await _db.insertMessage(msg);
    await _reloadConversation(livePeer.userId, isGroup: false);
    await _transmitPeerMessage(peer: livePeer, message: msg);
  }

  Future<void> sendToGroup({
    required GroupRoom group,
    RichMessageKind kind = RichMessageKind.text,
    String text = '',
    Uint8List? imageBytes,
    Uint8List? audioBytes,
    int? audioDurationMs,
    String? spotLabel,
    String? replyToMsgId,
    String? replyToPreview,
    String? replyToSenderName,
  }) async {
    final me = _identity;
    if (me == null) return;
    _openSos.remove(replyToMsgId?.toLowerCase());

    // Permanently stamp the user's personal bubble style active at send time.
    final bubbleId = _activeBubbleStyle.id;

    final msg = ChatMessage(
      msgId: ByteCodec.toHex(MeshPacket.generateRandomMsgId()),
      conversationId: group.groupId,
      isGroup: true,
      isOutgoing: true,
      kind: kind,
      body: text.trim(),
      imageBytes: imageBytes,
      audioBytes: audioBytes,
      audioDurationMs: audioDurationMs,
      spotLabel: spotLabel,
      senderUserId: me.userId,
      senderName: me.nickname,
      replyToMsgId: replyToMsgId,
      replyToPreview: replyToPreview,
      replyToSenderName: replyToSenderName,
      bubbleStyleId: bubbleId,
      createdAt: DateTime.now(),
      status: ChatMessageStatus.sending,
    );

    final liveGroup = findGroup(group.groupId) ??
        (await _db.getGroupById(group.groupId)) ??
        group;
    await _db.insertMessage(msg);
    await _reloadConversation(liveGroup.groupId, isGroup: true);
    await _transmitGroupMessage(group: liveGroup, message: msg);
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
      await _dataMule.removeCustodyPacket(msgId);
      await _db.deleteMessage(msgId);
      await _reloadConversation(message.conversationId, isGroup: message.isGroup);
      return;
    }

    if (message.status == ChatMessageStatus.recalled) return;
    await _dataMule.removeCustodyPacket(msgId);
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
      audioBytes: message.audioBytes,
      audioDurationMs: message.audioDurationMs,
      spotLabel: message.spotLabel,
      replyToMsgId: message.replyToMsgId,
      replyToPreview: message.replyToPreview,
      replyToSenderName: message.replyToSenderName,
      bubbleStyleId: message.bubbleStyleId,
    );

    // Fast path: recipient not reachable -> mark "waiting" instantly instead of a slow BLE timeout
    final reachable = _bleReceiveEnabled &&
        (_ble.isUserNearby(peer.userId) ||
            (_multiHopEnabled && _ble.hasAnyNearbyPeers));
    if (!reachable) {
      await _db.updateMessageStatus(message.msgId, ChatMessageStatus.queued);
      await _reloadConversation(peer.userId, isGroup: false);
      return;
    }

    try {
      _activeTransferProgress =
          (message.imageBytes != null || message.audioBytes != null) ? 0.05 : null;
      notifyListeners();

      await _router.sendDirectEnvelope(
        recipientUserId: peer.userId,
        recipientPublicKeyBytes: peer.publicKeyBytes,
        envelope: envelope,
        existingMsgIdHex: message.msgId,
      );

      if (_cancelledMsgIds.contains(message.msgId.toLowerCase())) return;

      // Check authoritative SQLite state (ACK or Read Receipt may have already arrived!)
      final latestRow = await _db.getMessageById(message.msgId);
      final alreadyConfirmed = latestRow != null &&
          (latestRow.status == ChatMessageStatus.delivered ||
              latestRow.status == ChatMessageStatus.read ||
              latestRow.status == ChatMessageStatus.recalled);
      if (!alreadyConfirmed) {
        await _db.alignMessageToQueueTailIfOvertaken(
          message.msgId,
          peer.userId,
          isGroup: false,
        );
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
    String? onlyTo,
  }) async {
    final me = _identity;
    if (me == null) return;
    if (_cancelledMsgIds.contains(message.msgId.toLowerCase())) return;

    final envelope = RichPayloadEnvelope(
      kind: message.kind,
      text: message.body,
      senderName: me.nickname,
      imageBytes: message.imageBytes,
      audioBytes: message.audioBytes,
      audioDurationMs: message.audioDurationMs,
      spotLabel: message.spotLabel,
      replyToMsgId: message.replyToMsgId,
      replyToPreview: message.replyToPreview,
      replyToSenderName: message.replyToSenderName,
      bubbleStyleId: message.bubbleStyleId,
      control: await _groupIntroduction(group.groupId),
    );

    if (!_bleReceiveEnabled || !_ble.hasAnyNearbyPeers) {
      await _db.updateMessageStatus(message.msgId, ChatMessageStatus.queued);
      await _reloadConversation(group.groupId, isGroup: true);
      return;
    }

    try {
      _activeTransferProgress =
          (message.imageBytes != null || message.audioBytes != null) ? 0.05 : null;
      notifyListeners();

      await _router.sendGroupEnvelope(
        groupId: group.groupId,
        groupSecretKeyBytes: group.secretKeyBytes,
        envelope: envelope,
        existingMsgIdHex: message.msgId,
        targetUserId: onlyTo,
        carry: true,
      );
      if (_cancelledMsgIds.contains(message.msgId.toLowerCase())) return;
      if (onlyTo == null) {
        await _db.alignMessageToQueueTailIfOvertaken(
          message.msgId,
          group.groupId,
          isGroup: true,
        );
      }
      await _db.updateMessageStatus(message.msgId, ChatMessageStatus.sent);
    } catch (e) {
      if (_cancelledMsgIds.contains(message.msgId.toLowerCase())) return;
      // A repeat to one member may fail; the message itself has already gone out.
      if (onlyTo != null) return;
      debugPrint('Queued group message ${message.msgId} in outbox: $e');
      await _db.updateMessageStatus(message.msgId, ChatMessageStatus.queued);
    } finally {
      _activeTransferProgress = null;
      await _reloadConversation(group.groupId, isGroup: true);
    }
  }

  Future<void> _flushQueuedOutbox() async {
    if (!_bleReceiveEnabled) return;
    if (_nearbyPeers.isEmpty && _ble.connectedWifiPeerIds.isEmpty) return;
    if (_flushingOutbox) {
      _flushRequested = true;
      return;
    }
    _flushingOutbox = true;
    try {
      do {
        _flushRequested = false;
        final pending = await _db.getPendingOutgoing();
        // SOS first, then directly reachable friends so a returning friend gets messages instantly
        pending.sort((a, b) {
          if (a.isSos != b.isSos) return a.isSos ? -1 : 1;
          final an = !a.isGroup && _ble.isUserNearby(a.conversationId) ? 0 : 1;
          final bn = !b.isGroup && _ble.isUserNearby(b.conversationId) ? 0 : 1;
          if (an != bn) return an - bn;
          return a.createdAt.compareTo(b.createdAt);
        });
        final now = DateTime.now();
        for (final entry in pending) {
          if (!_bleReceiveEnabled ||
              (_nearbyPeers.isEmpty && _ble.connectedWifiPeerIds.isEmpty)) {
            break;
          }
          final id = entry.msgId;
          if (_cancelledMsgIds.contains(id)) continue;

          var missing = const <String>[];
          if (entry.status == ChatMessageStatus.sent) {
            // Unacknowledged: re-send directly (max 5x per connect session, every 10s)
            // once the friend or group member is in range.
            if (entry.isGroup) {
              missing = await _nearbyMembersMissing(entry);
              if (missing.isEmpty) continue;
            } else if (!_ble.isUserNearby(entry.conversationId)) {
              continue;
            }
            final count = _unackedResendCount[id] ?? 0;
            final last = _lastResendAt[id];
            if (count >= 5 && !entry.isSos) continue;
            if (last != null && now.difference(last) < const Duration(seconds: 10)) {
              continue;
            }
            _unackedResendCount[id] = count + 1;
            _lastResendAt[id] = now;
          }

          if (!entry.isGroup &&
              !_ble.isUserNearby(entry.conversationId) &&
              !(_multiHopEnabled && _ble.hasAnyNearbyPeers)) {
            continue;
          }
          final msg = await _db.getMessageById(id);
          if (msg == null) continue;

          if (msg.isGroup) {
            final grp = await _db.getGroupById(msg.conversationId);
            if (grp == null) continue;
            if (entry.status == ChatMessageStatus.sent) {
              for (final memberId in missing) {
                await _transmitGroupMessage(
                  group: grp,
                  message: msg,
                  onlyTo: memberId,
                );
              }
            } else {
              await _transmitGroupMessage(group: grp, message: msg);
            }
          } else {
            final peer = await _db.getPeerById(msg.conversationId);
            if (peer != null) {
              await _transmitPeerMessage(peer: peer, message: msg);
            }
          }
        }
      } while (_flushRequested &&
          _bleReceiveEnabled &&
          (_nearbyPeers.isNotEmpty || _ble.connectedWifiPeerIds.isNotEmpty));
    } finally {
      _flushingOutbox = false;
    }
  }

  // MARK: - Incoming Packets & Receipts

  Future<void> _handleIncomingMessage(IncomingDecryptedMessage incoming) async {
    final env = incoming.envelope;
    final senderId = incoming.senderUserId.toLowerCase();

    // Before the block check: a blocked creator still runs the group we share.
    if (incoming.groupId == null && env.control?['rk'] != null) {
      await _handleGroupKeyNotice(senderId, env.control!['rk']);
      return;
    }

    // Drop ALL packets from blocked senders silently
    if (_blockedIds.contains(senderId) || await _db.isPeerBlocked(senderId)) {
      return;
    }

    // Public Nearby `#mesh` ephemeral broadcast channel (never stored in SQLite)
    if (incoming.groupId?.toLowerCase() == publicMeshGroupId) {
      if (env.kind == RichMessageKind.profile ||
          env.kind == RichMessageKind.groupHello ||
          env.kind == RichMessageKind.unsend ||
          env.kind == RichMessageKind.readReceipt ||
          env.kind == RichMessageKind.groupDisband ||
          env.kind == RichMessageKind.groupJoin ||
          env.kind == RichMessageKind.groupRename ||
          env.kind == RichMessageKind.reaction ||
          env.kind == RichMessageKind.system) {
        return;
      }
      final now = DateTime.now();
      final recent = _publicMeshRateBySender.putIfAbsent(senderId, () => [])
        ..removeWhere((t) => now.difference(t) > const Duration(seconds: 10));
      if (recent.length >= 5) return; // Spam protection
      recent.add(now);

      final known = findContact(senderId);
      final name = env.senderName?.trim().isNotEmpty == true
          ? env.senderName!.trim()
          : (known?.nickname ?? '#${senderId.substring(0, 6).toUpperCase()}');
      _appendPublicMeshMessage(
        PublicMeshMessage(
          msgId: incoming.msgId,
          senderUserId: senderId,
          senderName: name,
          isOutgoing: false,
          kind: env.kind,
          body: env.text,
          audioBytes: env.audioBytes,
          audioDurationMs: env.audioDurationMs,
          spotLabel: env.spotLabel,
          hopCount: incoming.hopCount,
          createdAt: incoming.receivedAt,
        ),
      );
      notifyListeners();
      return;
    }

    if (incoming.isDuplicate) {
      if (_confirmsReceipt(env.kind)) {
        _queueGroupAck(incoming.groupId!.toLowerCase(), senderId, incoming.msgId);
      }
      return;
    }

    // Mutual QR cryptographic proof: any validly decrypted 1-to-1 packet proves the peer also scanned our QR
    if (incoming.groupId == null) {
      await _db.markPeerMutual(senderId);
    }

    // Sync peer avatar/nickname/frame/status whenever present
    if (env.statusText != null) {
      final cleanStatus = env.statusText!.trim();
      if (cleanStatus.isEmpty) {
        _peerStatusById.remove(senderId);
      } else {
        _peerStatusById[senderId] = cleanStatus;
      }
    }
    if (env.avatarBytes != null ||
        env.avatarFrameId != null ||
        (env.senderName != null && env.senderName!.isNotEmpty)) {
      await _db.updatePeerProfile(
        userId: senderId,
        nickname: env.senderName,
        avatarBytes: env.avatarBytes,
        avatarFrameId: env.avatarFrameId,
      );
    }

    // Pure background profile / presence ping packet -> refresh contact list AND
    // immediately flush any messages queued for this returning friend (even while they sit on Home Chats!)
    if (env.kind == RichMessageKind.profile) {
      if (incoming.groupId == null) {
        await _rememberFriendKeys(senderId, env.control);
        await _mergeSharedLook(env, senderId, isGroup: false);
      }
      await _refreshLists();
      _unackedResendCount.clear();
      _lastResendAt.clear();
      if (!_ble.isUserNearby(senderId)) {
        unawaited(() async {
          await _ble.refreshDiscovery();
          await Future<void>.delayed(const Duration(milliseconds: 450));
          await _flushQueuedOutbox();
        }());
      } else {
        unawaited(_flushQueuedOutbox());
      }
      return;
    }

    final isGroup = incoming.groupId != null;
    final convId = (incoming.groupId ?? senderId).toLowerCase();
    final knownFriend = findContact(senderId);
    final resolvedName =
        env.senderName ?? knownFriend?.nickname ?? '#${senderId.substring(0, 6).toUpperCase()}';

    // Update group member roster on any group packet
    if (isGroup) {
      // The user id is a hash of this key, so a wrong key cannot be passed off as theirs.
      var publicKey = _keyFrom(env.control?['xp']);
      if (publicKey != null &&
          await _crypto.deriveUserIdFromPublicKey(publicKey) != senderId) {
        publicKey = null;
      }
      final joinedMs = env.control?['j'];
      await _db.upsertGroupMember(
        groupId: convId,
        userId: senderId,
        nickname: resolvedName,
        avatarBytes: env.avatarBytes,
        publicKeyBytes: publicKey,
        joinedAt: joinedMs is int
            ? DateTime.fromMillisecondsSinceEpoch(joinedMs)
            : null,
        seenAt: incoming.receivedAt,
      );
      _membersByGroup[convId] = await _db.getGroupMembers(convId);
      // Anyone who can write with the current key no longer has to be sent it.
      await _db.deleteGroupKeyNotice(userId: senderId, groupId: convId);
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

    // Handle emoji reaction sync packet (silent, no notification banner)
    if (env.kind == RichMessageKind.reaction) {
      final targetId = (env.replyToMsgId ?? '').trim().toLowerCase();
      if (targetId.isNotEmpty) {
        await _db.setMessageReaction(
          conversationId: convId,
          msgId: targetId,
          reactorUserId: senderId,
          emoji: env.text.trim(),
          updatedAt: incoming.receivedAt,
        );
        final key = _convKey(convId, isGroup: isGroup);
        _reactionsByConv[key] = await _db.getReactionsForConversation(convId);
        notifyListeners();
      }
      return;
    }

    // Handle group rename from creator
    if (env.kind == RichMessageKind.groupRename && isGroup) {
      final grp = await _db.getGroupById(convId);
      final newName = env.text.trim();
      if (grp != null &&
          newName.length >= 2 &&
          grp.creatorId != null &&
          grp.creatorId!.toLowerCase() == senderId) {
        await _db.renameGroup(convId, newName);
        final sysMsg = ChatMessage(
          msgId: incoming.msgId,
          conversationId: convId,
          isGroup: true,
          isOutgoing: false,
          kind: RichMessageKind.system,
          body: '$resolvedName → $newName',
          senderUserId: senderId,
          senderName: resolvedName,
          hopCount: incoming.hopCount,
          createdAt: incoming.receivedAt,
          status: ChatMessageStatus.delivered,
        );
        await _db.insertMessage(sysMsg);
        await _reloadConversation(convId, isGroup: true);
      }
      return;
    }

    // Handle silent group member hello
    if (env.kind == RichMessageKind.groupHello && isGroup) {
      final acks = env.control?['ack'];
      if (acks is List) await _handleGroupAcks(convId, senderId, acks);
      await _mergeSharedLook(env, convId, isGroup: true);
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

    if (env.kind == RichMessageKind.nudge && !_incomingNudgeController.isClosed) {
      _incomingNudgeController.add(resolvedName);
    }

    final chatMsg = ChatMessage(
      msgId: incoming.msgId,
      conversationId: convId,
      isGroup: isGroup,
      isOutgoing: false,
      kind: env.kind,
      body: env.text,
      imageBytes: env.imageBytes,
      audioBytes: env.audioBytes,
      audioDurationMs: env.audioDurationMs,
      spotLabel: env.spotLabel,
      senderUserId: senderId,
      senderName: resolvedName,
      replyToMsgId: env.replyToMsgId,
      replyToPreview: env.replyToPreview,
      replyToSenderName: env.replyToSenderName,
      bubbleStyleId: env.bubbleStyleId,
      hopCount: incoming.hopCount,
      createdAt: incoming.receivedAt,
      status: ChatMessageStatus.delivered,
    );

    if (isGroup && _confirmsReceipt(env.kind)) {
      _queueGroupAck(convId, senderId, incoming.msgId);
    }

    // Ignore duplicate re-sends (sender retries until it receives our delivery ACK)
    if (await _db.getMessageById(incoming.msgId) != null) {
      return;
    }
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
    if (env.kind == RichMessageKind.sos) {
      _openSos[incoming.msgId.toLowerCase()] = _OpenSos(
        incoming: incoming,
        senderName: resolvedName,
        groupName: grp?.name,
      );
    }
    await _maybeNotify(
      incoming: incoming,
      resolvedSenderName: resolvedName,
      groupName: grp?.name,
    );
  }

  /// Message kinds a person wrote, as opposed to background updates.
  static bool _confirmsReceipt(RichMessageKind kind) => switch (kind) {
        RichMessageKind.text ||
        RichMessageKind.image ||
        RichMessageKind.voice ||
        RichMessageKind.pin ||
        RichMessageKind.sos ||
        RichMessageKind.nudge =>
          true,
        _ => false,
      };

  Future<void> _maybeNotify({
    required IncomingDecryptedMessage incoming,
    required String resolvedSenderName,
    String? groupName,
  }) async {
    final inForeground = await _ble.nativePlatform.isAppInForeground();
    final isThai = _appLanguage == 'th'
        ? true
        : (_appLanguage == 'en'
            ? false
            : ui.PlatformDispatcher.instance.locale.languageCode
                    .toLowerCase() ==
                'th');
    final payload = NotificationDecisionEngine.evaluate(
      bleReceiveEnabled: _bleReceiveEnabled,
      isAppInForeground: inForeground,
      activeConversationKey: _activeConversationKey,
      incoming: incoming,
      resolvedSenderName: resolvedSenderName,
      groupName: groupName,
      isRelayedForStranger: false,
      isThai: isThai,
      hidePreviews: _hideNotificationPreviews,
    );
    if (payload == null) return;
    Uint8List? avatarPng;
    if (!_hideNotificationPreviews) {
      final senderContact = findContact(incoming.senderUserId);
      if (senderContact != null &&
          senderContact.avatarBytes != null &&
          senderContact.avatarBytes!.isNotEmpty) {
        avatarPng = await DrimNotificationAvatarRenderer.renderFramedAvatarPng(
          avatarBytes: senderContact.avatarBytes,
          frame: DrimAvatarFrame.fromId(senderContact.avatarFrameId),
        );
      }
    }
    final notifSound = notificationSoundFor(
      payload.conversationId,
      isGroup: payload.isGroup,
    );
    await _ble.nativePlatform.showLocalNotification(
      id: payload.id,
      title: payload.title,
      body: payload.body,
      conversationId: payload.conversationId,
      isGroup: payload.isGroup,
      isSos: payload.isSos,
      avatarPng: avatarPng,
      senderName: resolvedSenderName,
      senderId: incoming.senderUserId,
      soundName: notifSound.id,
    );
  }

  Future<void> _handleDeliveryReceipt(DeliveryReceiptEvent receipt) async {
    final peerId = receipt.fromUserId.toLowerCase();
    final ackedId = receipt.acknowledgedMsgId.toLowerCase();
    _unackedResendCount.remove(ackedId);
    _lastResendAt.remove(ackedId);
    await _db.deleteGroupKeyNotice(userId: peerId, msgId: ackedId);
    final acked = await _db.getMessageById(ackedId);
    if (acked == null || acked.isGroup || acked.conversationId != peerId) return;
    await _dataMule.removeCustodyPacket(ackedId);
    if (acked.status != ChatMessageStatus.delivered &&
        acked.status != ChatMessageStatus.read &&
        acked.status != ChatMessageStatus.recalled) {
      await _db.alignMessageToQueueTailIfOvertaken(
        acked.msgId,
        peerId,
        isGroup: false,
        enforceAgeWindow: acked.status == ChatMessageStatus.sent,
      );
    }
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
      _reactionsByConv[key] = await _db.getReactionsForConversation(id);
    }
    await _refreshLists();
  }

  Future<void> _refreshLists() async {
    _contacts = await _db.getPeersWithLatestMessage();
    _blockedContacts = await _db.getBlockedPeers();
    _blockedIds = _blockedContacts.map((b) => b.userId.toLowerCase()).toSet();
    _groups = await _db.getGroupsWithLatestMessage();
    notifyListeners();
  }

  @override
  void dispose() {
    _outboxTimer?.cancel();
    for (final t in _themeShareTimers.values) {
      t.cancel();
    }
    _nearbySub?.cancel();
    _stateSub?.cancel();
    _incomingMsgSub?.cancel();
    _ackSub?.cancel();
    _relayRewardSub?.cancel();
    _prekeyMissSub?.cancel();
    for (final t in _groupAckTimers.values) {
      t.cancel();
    }
    _progressSub?.cancel();
    _wifiPeersSub?.cancel();
    _voiceEndedSub?.cancel();
    _groupDisbandedController.close();
    _incomingNudgeController.close();
    _router.dispose();
    _ble.dispose();
    super.dispose();
  }
}

/// An SOS the user of this phone has not answered yet.
class _OpenSos {
  final IncomingDecryptedMessage incoming;
  final String senderName;
  final String? groupName;
  DateTime lastAlertAt = DateTime.now();
  int reminders = 0;

  _OpenSos({
    required this.incoming,
    required this.senderName,
    this.groupName,
  });
}
