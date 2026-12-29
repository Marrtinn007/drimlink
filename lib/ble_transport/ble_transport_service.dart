import 'dart:async';
import 'dart:math';
import 'package:drimlink_ble/drimlink_ble.dart';
import 'package:flutter/foundation.dart';

import 'ble_constants.dart';
import 'packet_framer.dart';

/// Live metadata for a discovered nearby DrimLink BLE device.
class NearbyBlePeer {
  final String peripheralId;
  final String? userId;
  final String advName;
  final int rssi;
  final DateTime lastSeenAt;

  const NearbyBlePeer({
    required this.peripheralId,
    required this.userId,
    required this.advName,
    required this.rssi,
    required this.lastSeenAt,
  });

  NearbyBlePeer copyWith({
    String? userId,
    String? advName,
    int? rssi,
    DateTime? lastSeenAt,
  }) {
    return NearbyBlePeer(
      peripheralId: peripheralId,
      userId: userId ?? this.userId,
      advName: advName ?? this.advName,
      rssi: rssi ?? this.rssi,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
    );
  }
}

/// High-level BLE Dual-Role Transport Orchestrator (Central + Peripheral + High-Speed Batch Framing).
class BleTransportService {
  static final Random _rng = Random.secure();

  final DrimLinkBle _nativeBle;
  final ChunkReassembler _reassembler = ChunkReassembler();

  final Map<String, NearbyBlePeer> _nearbyByPeripheral = {};

  final StreamController<List<NearbyBlePeer>> _nearbyController =
      StreamController<List<NearbyBlePeer>>.broadcast();
  final StreamController<DrimBleStateEvent> _stateController =
      StreamController<DrimBleStateEvent>.broadcast();
  final StreamController<Uint8List> _incomingPacketController =
      StreamController<Uint8List>.broadcast();
  final StreamController<double> _txProgressController =
      StreamController<double>.broadcast();
  final StreamController<Set<String>> _wifiPeersController =
      StreamController<Set<String>>.broadcast();
  final StreamController<String> _voiceEndedController =
      StreamController<String>.broadcast();
  final StreamController<DrimNotificationTappedEvent>
      _notificationTapController =
      StreamController<DrimNotificationTappedEvent>.broadcast();

  StreamSubscription<DrimBleEvent>? _eventSub;
  Timer? _pruneTimer;
  final List<({bool urgent, Future<void> Function() run})> _sendQueue = [];
  bool _sending = false;
  String? _localUserId;
  bool _isRunning = false;
  bool _wifiBurstEnabled = true;
  Set<String> _connectedWifiPeerIds = const {};
  int _wifiBurstCount = 0;

  DrimBleStateEvent _lastState = const DrimBleStateEvent(
    centralState: 'idle',
    peripheralState: 'idle',
    isScanning: false,
    isAdvertising: false,
  );

  BleTransportService({DrimLinkBle? nativeBle})
      : _nativeBle = nativeBle ?? DrimLinkBle();

  Stream<List<NearbyBlePeer>> get nearbyPeersStream => _nearbyController.stream;
  Stream<DrimBleStateEvent> get stateStream => _stateController.stream;
  Stream<Uint8List> get incomingPacketsStream =>
      _incomingPacketController.stream;
  Stream<double> get transferProgressStream => _txProgressController.stream;
  Stream<Set<String>> get wifiPeersStream => _wifiPeersController.stream;
  Stream<String> get voicePlaybackEndedStream => _voiceEndedController.stream;
  Stream<DrimNotificationTappedEvent> get notificationTapStream =>
      _notificationTapController.stream;

  DrimBleStateEvent get currentState => _lastState;
  List<NearbyBlePeer> get currentNearbyPeers => _sortedActivePeers();
  bool get hasAnyNearbyPeers => _sortedActivePeers().isNotEmpty;
  bool get wifiBurstEnabled => _wifiBurstEnabled;
  Set<String> get connectedWifiPeerIds => _connectedWifiPeerIds;
  int get wifiBurstCount => _wifiBurstCount;

  bool isWifiPeerConnected(String userId) =>
      _connectedWifiPeerIds.contains(userId.toLowerCase());

  Future<void> setWifiBurstEnabled(bool enabled) async {
    _wifiBurstEnabled = enabled;
    if (!_isRunning || _localUserId == null) return;
    if (!enabled) _connectedWifiPeerIds = const {};
    _syncWifiBurst();
    if (!enabled) {
      if (!_wifiPeersController.isClosed) {
        _wifiPeersController.add(_connectedWifiPeerIds);
      }
    }
  }

  bool isUserNearby(String userId) {
    final target = userId.toLowerCase();
    if (_connectedWifiPeerIds.contains(target)) return true;
    final now = DateTime.now();
    return _nearbyByPeripheral.values.any(
      (p) =>
          p.userId?.toLowerCase() == target &&
          now.difference(p.lastSeenAt) <= _staleAfter,
    );
  }

  NearbyBlePeer? findNearbyPeer(String userId) {
    final target = userId.toLowerCase();
    final now = DateTime.now();
    NearbyBlePeer? best;
    for (final p in _nearbyByPeripheral.values) {
      if (p.userId?.toLowerCase() == target &&
          now.difference(p.lastSeenAt) <= _staleAfter) {
        if (best == null || p.rssi > best.rssi) {
          best = p;
        }
      }
    }
    return best;
  }

  bool get isRunning => _isRunning;

  /// Off screen, phones search less often to save battery, so a silent peer is kept for
  /// longer. Otherwise peers would seem to leave and return all the time.
  bool onScreen = true;
  Duration get _staleAfter => onScreen
      ? BleConstants.peerStaleTimeout
      : BleConstants.peerStaleTimeoutOffScreen;

  /// Completes when nothing is left to send, or after [limit].
  Future<void> waitUntilSent(Duration limit) async {
    final deadline = DateTime.now().add(limit);
    while (_sending && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  /// [inBackground]: keep receiving while the app is not on screen.
  Future<void> start({
    required String localUserId,
    bool inBackground = false,
  }) async {
    _localUserId = localUserId.toLowerCase();
    _eventSub ??= _nativeBle.events.listen(_handleNativeEvent);
    _pruneTimer ??= Timer.periodic(
      const Duration(seconds: 2),
      (_) => _pruneStalePeers(),
    );

    await _nativeBle.startDualRole(
      userId: _localUserId!,
      serviceUuid: BleConstants.serviceUuid,
      ingressCharUuid: BleConstants.ingressCharUuid,
      identityCharUuid: BleConstants.identityCharUuid,
      inBackground: inBackground,
    );
    _isRunning = true;
    _syncWifiBurst();
  }

  bool _wifiBurstOn = false;

  /// Peer-to-peer Wi-Fi costs far more power than Bluetooth, so it only runs while
  /// there is someone to use it with.
  void _syncWifiBurst() {
    final wanted = _isRunning &&
        _wifiBurstEnabled &&
        (_connectedWifiPeerIds.isNotEmpty || _sortedActivePeers().isNotEmpty);
    if (wanted == _wifiBurstOn) return;
    _wifiBurstOn = wanted;
    unawaited(
      (wanted
              ? _nativeBle.startWifiBurst(userId: _localUserId!)
              : _nativeBle.stopWifiBurst())
          .then<void>((_) {}, onError: (Object _) {}),
    );
  }

  DrimLinkBle get nativePlatform => _nativeBle;

  Future<void> refreshDiscovery() async {
    if (!_isRunning) return;
    await _nativeBle.refreshScan();
    await _nativeBle.syncConnectedPeers();
  }

  Future<void> syncConnectedPeers() async {
    if (!_isRunning) return;
    await _nativeBle.syncConnectedPeers();
  }

  Future<void> stop() async {
    _isRunning = false;
    _pruneTimer?.cancel();
    _pruneTimer = null;
    _connectedWifiPeerIds = const {};
    _nearbyByPeripheral.clear();
    _emitNearbyList();
    await _nativeBle.stopDualRole();
    if (!_wifiPeersController.isClosed) {
      _wifiPeersController.add(_connectedWifiPeerIds);
    }
  }

  /// Sends [packetBytes] directly to [targetUserId] over BLE using high-speed batch transfer.
  Future<void> sendDirectPacket({
    required String targetUserId,
    required Uint8List packetBytes,
    bool urgent = false,
  }) {
    return _enqueueSend(
      () => _executeDirectSendWithRetry(
        targetUserId: targetUserId.toLowerCase(),
        packetBytes: packetBytes,
      ),
      urgent: urgent,
    );
  }

  /// The radio sends one packet at a time. [urgent] (SOS) goes ahead of everything
  /// still waiting, though not ahead of the transfer already in progress.
  Future<T> _enqueueSend<T>(
    Future<T> Function() send, {
    required bool urgent,
  }) {
    final completer = Completer<T>();
    final entry = (
      urgent: urgent,
      run: () async {
        try {
          completer.complete(await send());
        } catch (e, st) {
          completer.completeError(e, st);
        }
      },
    );
    final firstNormal = _sendQueue.indexWhere((e) => !e.urgent);
    if (urgent && firstNormal >= 0) {
      _sendQueue.insert(firstNormal, entry);
    } else {
      _sendQueue.add(entry);
    }
    unawaited(_drainSendQueue());
    return completer.future;
  }

  Future<void> _drainSendQueue() async {
    if (_sending) return;
    _sending = true;
    while (_sendQueue.isNotEmpty) {
      await _sendQueue.removeAt(0).run();
    }
    _sending = false;
  }

  /// Broadcasts [packetBytes] to all nearby DrimLink peers (used by Group Chat & Multi-Hop Relay).
  Future<int> broadcastPacket({
    required Uint8List packetBytes,
    Set<String> excludeUserIds = const {},
    bool urgent = false,
  }) {
    return _enqueueSend(
      () => _executeBroadcast(
        packetBytes: packetBytes,
        excludeUserIds: excludeUserIds,
      ),
      urgent: urgent,
    );
  }

  Future<int> _executeBroadcast({
    required Uint8List packetBytes,
    required Set<String> excludeUserIds,
  }) async {
    Future<int> attemptPass() async {
      final peers = _sortedActivePeers();
      var deliveredCount = 0;
      for (final peer in peers) {
        if (peer.userId != null &&
            excludeUserIds.contains(peer.userId!.toLowerCase())) {
          continue;
        }
        try {
          await _writePacketToPeripheral(
            peripheralId: peer.peripheralId,
            packetBytes: packetBytes,
          );
          deliveredCount++;
        } catch (e) {
          debugPrint('BLE broadcast skip ${peer.peripheralId}: $e');
        }
      }
      return deliveredCount;
    }

    var deliveredCount = await attemptPass();
    if (deliveredCount == 0 && _isRunning) {
      // Fix for friend-joins-group "Waiting for range": force-sync live GATT connections & retry once
      await _nativeBle.syncConnectedPeers();
      await Future<void>.delayed(const Duration(milliseconds: 350));
      deliveredCount = await attemptPass();
    }
    return deliveredCount;
  }

  Future<void> _executeDirectSendWithRetry({
    required String targetUserId,
    required Uint8List packetBytes,
  }) async {
    // Fast-path: upgrade large direct payloads (>= 16 KB) to iOS P2P Wi-Fi Burst (AWDL)
    if (_wifiBurstEnabled &&
        packetBytes.length >= 16384 &&
        isWifiPeerConnected(targetUserId)) {
      try {
        final ok = await _nativeBle
            .sendWifiBurst(
              targetUserId: targetUserId,
              bytes: packetBytes,
            )
            .timeout(const Duration(seconds: 6));
        if (ok) {
          _wifiBurstCount++;
          return;
        }
      } catch (_) {
        // Silent automatic fallback to BLE batch transfer
      }
    }

    Object? lastErr;
    for (var attempt = 0; attempt < 2; attempt++) {
      // Fail fast: never burn a 2nd slow attempt when the peer is clearly out of range
      if (attempt > 0 &&
          findNearbyPeer(targetUserId) == null &&
          !_sortedActivePeers()
              .any((p) => p.userId == null || p.userId!.isEmpty)) {
        break;
      }
      if (attempt > 0) {
        // Randomized backoff jitter (160..340ms) mitigates 2.4 GHz crowd collisions
        await Future<void>.delayed(
          Duration(milliseconds: 160 + _rng.nextInt(180)),
        );
      }
      try {
        await _executeDirectSendOnce(
          targetUserId: targetUserId,
          packetBytes: packetBytes,
        );
        return;
      } catch (e) {
        lastErr = e;
      }
    }
    throw lastErr ?? StateError('BLE direct send failed');
  }

  Future<void> _executeDirectSendOnce({
    required String targetUserId,
    required Uint8List packetBytes,
  }) async {
    final known = findNearbyPeer(targetUserId);
    if (known != null) {
      await _writePacketToPeripheral(
        peripheralId: known.peripheralId,
        packetBytes: packetBytes,
      );
      return;
    }

    // Probe unidentified nearby DrimLink peripherals via Identity GATT characteristic
    final unidentified = _sortedActivePeers()
        .where((p) => p.userId == null || p.userId!.isEmpty)
        .toList();

    for (final candidate in unidentified) {
      try {
        final prepared = await _nativeBle
            .connectAndPrepare(peripheralId: candidate.peripheralId)
            .timeout(const Duration(seconds: 5));
        final resolvedId = prepared.userId?.toLowerCase();
        if (resolvedId != null && resolvedId.isNotEmpty) {
          _nearbyByPeripheral[candidate.peripheralId] = candidate.copyWith(
            userId: resolvedId,
            lastSeenAt: DateTime.now(),
          );
          _emitNearbyList();
        }
        if (resolvedId == targetUserId) {
          await _writeBatchWithPrepared(
            peripheralId: candidate.peripheralId,
            maxWriteLength: prepared.maxWriteLength,
            packetBytes: packetBytes,
          );
          return;
        }
      } catch (e) {
        debugPrint('BLE identity probe failed for ${candidate.peripheralId}: $e');
      }
    }

    throw StateError('Peer is not in direct Bluetooth range');
  }

  Future<void> _writePacketToPeripheral({
    required String peripheralId,
    required Uint8List packetBytes,
  }) async {
    final prepared = await _nativeBle
        .connectAndPrepare(peripheralId: peripheralId)
        .timeout(const Duration(seconds: 6));

    if (prepared.userId != null && prepared.userId!.isNotEmpty) {
      final existing = _nearbyByPeripheral[peripheralId];
      if (existing != null) {
        _nearbyByPeripheral[peripheralId] = existing.copyWith(
          userId: prepared.userId!.toLowerCase(),
          lastSeenAt: DateTime.now(),
        );
        _emitNearbyList();
      }
    }

    await _writeBatchWithPrepared(
      peripheralId: peripheralId,
      maxWriteLength: prepared.maxWriteLength,
      packetBytes: packetBytes,
    );
  }

  Future<void> _writeBatchWithPrepared({
    required String peripheralId,
    required int maxWriteLength,
    required Uint8List packetBytes,
  }) async {
    final chunks = PacketFramer.chunkPacket(
      packetBytes,
      maxWriteLength: maxWriteLength,
    );

    // Dynamic timeout scaled to payload size (base 20s + ~100ms per chunk for sharp 1600px photos)
    final timeoutMs = max(20000, 8000 + chunks.length * 100);
    await _nativeBle
        .writeChunksBatch(
          peripheralId: peripheralId,
          chunks: chunks,
        )
        .timeout(Duration(milliseconds: timeoutMs));
  }

  void _handleNativeEvent(DrimBleEvent event) {
    switch (event) {
      case DrimBleStateEvent():
        _lastState = event;
        _stateController.add(event);

      case DrimBlePeerDiscoveredEvent():
        final uid = event.userId?.toLowerCase();
        if (uid != null && uid == _localUserId) return;

        final prev = _nearbyByPeripheral[event.peripheralId];
        // Prevent duplicate radar/list rows when iOS rotates a peer's peripheral UUID.
        if (uid != null && uid.isNotEmpty) {
          _nearbyByPeripheral.removeWhere(
            (key, p) =>
                key != event.peripheralId && p.userId?.toLowerCase() == uid,
          );
        }
        _nearbyByPeripheral[event.peripheralId] = NearbyBlePeer(
          peripheralId: event.peripheralId,
          userId: uid ?? prev?.userId,
          advName: event.advName.isNotEmpty
              ? event.advName
              : (prev?.advName ?? ''),
          rssi: event.rssi,
          lastSeenAt: DateTime.now(),
        );
        _emitNearbyList();

      case DrimBlePeerLostEvent():
        final removedDirect = _nearbyByPeripheral.remove(event.peripheralId);
        var removedAny = removedDirect != null;
        final lostUid = event.userId?.toLowerCase();
        if (lostUid != null && lostUid.isNotEmpty) {
          final before = _nearbyByPeripheral.length;
          _nearbyByPeripheral.removeWhere(
            (_, p) => p.userId?.toLowerCase() == lostUid,
          );
          if (_nearbyByPeripheral.length != before) removedAny = true;
        }
        if (removedAny) {
          _emitNearbyList();
        }

      case DrimBleChunkReceivedEvent():
        // Keep active connected peers alive immediately even when iOS pauses advertisements
        final now = DateTime.now();
        final prevPeer = _nearbyByPeripheral[event.peripheralId];
        if (prevPeer != null) {
          final staleGap = now.difference(prevPeer.lastSeenAt);
          _nearbyByPeripheral[event.peripheralId] =
              prevPeer.copyWith(lastSeenAt: now);
          if (staleGap > const Duration(seconds: 1)) {
            _emitNearbyList();
          }
        }
        final assembled = _reassembler.ingestChunk(
          sourceId: event.peripheralId,
          frame: event.bytes,
        );
        if (assembled != null) {
          _incomingPacketController.add(assembled);
        }

      case DrimBleTransferProgressEvent():
        if (!_txProgressController.isClosed) {
          _txProgressController.add(event.fraction);
        }

      case DrimBleErrorEvent():
        debugPrint('DrimLink BLE [${event.source}]: ${event.message}');

      case DrimBleWifiPeersEvent():
        _connectedWifiPeerIds = event.peerUserIds
            .map((e) => e.toLowerCase())
            .where((e) => e != _localUserId)
            .toSet();
        if (!_wifiPeersController.isClosed) {
          _wifiPeersController.add(_connectedWifiPeerIds);
        }

      case DrimBleWifiPacketEvent():
        if (!_incomingPacketController.isClosed) {
          _incomingPacketController.add(event.bytes);
        }

      case DrimVoicePlaybackEndedEvent():
        if (!_voiceEndedController.isClosed) {
          _voiceEndedController.add(event.msgId);
        }

      case DrimNotificationTappedEvent():
        if (!_notificationTapController.isClosed) {
          _notificationTapController.add(event);
        }
    }
  }

  void _pruneStalePeers() {
    final now = DateTime.now();
    final before = _nearbyByPeripheral.length;
    _nearbyByPeripheral.removeWhere(
      (_, peer) =>
          now.difference(peer.lastSeenAt) > _staleAfter,
    );
    if (_nearbyByPeripheral.length != before) {
      _emitNearbyList();
    }
  }

  List<NearbyBlePeer> _sortedActivePeers() {
    final now = DateTime.now();
    final active = _nearbyByPeripheral.values.where(
      (p) => now.difference(p.lastSeenAt) <= _staleAfter,
    );
    final byUserId = <String, NearbyBlePeer>{};
    final unidentified = <NearbyBlePeer>[];
    for (final p in active) {
      final uid = p.userId?.toLowerCase();
      if (uid == null || uid.isEmpty) {
        unidentified.add(p);
      } else {
        final existing = byUserId[uid];
        if (existing == null ||
            p.lastSeenAt.isAfter(existing.lastSeenAt) ||
            (p.lastSeenAt == existing.lastSeenAt && p.rssi > existing.rssi)) {
          byUserId[uid] = p;
        }
      }
    }
    final list = <NearbyBlePeer>[...byUserId.values, ...unidentified]
      ..sort((a, b) => b.rssi.compareTo(a.rssi));
    return list;
  }

  void _emitNearbyList() {
    _syncWifiBurst();
    if (!_nearbyController.isClosed) {
      _nearbyController.add(_sortedActivePeers());
    }
  }

  Future<void> dispose() async {
    _pruneTimer?.cancel();
    await _eventSub?.cancel();
    await stop();
    await _nearbyController.close();
    await _stateController.close();
    await _incomingPacketController.close();
    await _txProgressController.close();
    await _wifiPeersController.close();
    await _voiceEndedController.close();
    await _notificationTapController.close();
  }
}
