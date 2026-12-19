import 'dart:async';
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

/// High-level BLE Dual-Role Transport Orchestrator (Central + Peripheral + Framing).
class BleTransportService {
  final DrimLinkBle _nativeBle;
  final ChunkReassembler _reassembler = ChunkReassembler();

  final Map<String, NearbyBlePeer> _nearbyByPeripheral = {};

  final StreamController<List<NearbyBlePeer>> _nearbyController =
      StreamController<List<NearbyBlePeer>>.broadcast();
  final StreamController<DrimBleStateEvent> _stateController =
      StreamController<DrimBleStateEvent>.broadcast();
  final StreamController<Uint8List> _incomingPacketController =
      StreamController<Uint8List>.broadcast();

  StreamSubscription<DrimBleEvent>? _eventSub;
  Timer? _pruneTimer;
  Future<void> _sendChain = Future<void>.value();
  String? _localUserId;
  bool _isRunning = false;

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
  Stream<Uint8List> get incomingPacketsStream => _incomingPacketController.stream;

  DrimBleStateEvent get currentState => _lastState;
  List<NearbyBlePeer> get currentNearbyPeers => _sortedActivePeers();

  bool isUserNearby(String userId) {
    final target = userId.toLowerCase();
    final now = DateTime.now();
    return _nearbyByPeripheral.values.any(
      (p) =>
          p.userId?.toLowerCase() == target &&
          now.difference(p.lastSeenAt) <= BleConstants.peerStaleTimeout,
    );
  }

  NearbyBlePeer? findNearbyPeer(String userId) {
    final target = userId.toLowerCase();
    final now = DateTime.now();
    NearbyBlePeer? best;
    for (final p in _nearbyByPeripheral.values) {
      if (p.userId?.toLowerCase() == target &&
          now.difference(p.lastSeenAt) <= BleConstants.peerStaleTimeout) {
        if (best == null || p.rssi > best.rssi) {
          best = p;
        }
      }
    }
    return best;
  }

  /// Starts BLE Central scanning and Peripheral GATT Server advertising simultaneously.
  Future<void> start({required String localUserId}) async {
    _localUserId = localUserId.toLowerCase();
    _eventSub ??= _nativeBle.events.listen(_handleNativeEvent);
    _pruneTimer ??= Timer.periodic(
      const Duration(seconds: 4),
      (_) => _pruneStalePeers(),
    );

    await _nativeBle.startDualRole(
      userId: _localUserId!,
      serviceUuid: BleConstants.serviceUuid,
      ingressCharUuid: BleConstants.ingressCharUuid,
      identityCharUuid: BleConstants.identityCharUuid,
    );
    _isRunning = true;
  }

  Future<void> refreshDiscovery() async {
    if (!_isRunning) return;
    await _nativeBle.refreshScan();
  }

  Future<void> stop() async {
    _isRunning = false;
    await _nativeBle.stopDualRole();
  }

  /// Sends a serialized [packetBytes] directly to [targetUserId] over BLE.
  /// Serialized via an async mutex so chunk writes never interleave.
  Future<void> sendDirectPacket({
    required String targetUserId,
    required Uint8List packetBytes,
  }) {
    final completer = Completer<void>();
    _sendChain = _sendChain.then((_) async {
      try {
        await _executeDirectSend(
          targetUserId: targetUserId.toLowerCase(),
          packetBytes: packetBytes,
        );
        completer.complete();
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// Broadcasts [packetBytes] to all nearby DrimLink peers (used by Phase 2 multi-hop relay).
  Future<int> broadcastPacket({
    required Uint8List packetBytes,
    Set<String> excludeUserIds = const {},
  }) async {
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

  Future<void> _executeDirectSend({
    required String targetUserId,
    required Uint8List packetBytes,
  }) async {
    // 1. Fast path: we already mapped targetUserId -> peripheralId from scan/identity read
    final known = findNearbyPeer(targetUserId);
    if (known != null) {
      await _writePacketToPeripheral(
        peripheralId: known.peripheralId,
        packetBytes: packetBytes,
      );
      return;
    }

    // 2. Fallback for crowded RF / backgrounded peer whose LocalName wasn't in ADV packet:
    // Probe unidentified nearby DrimLink peripherals by reading their Identity characteristic.
    final unidentified = _sortedActivePeers()
        .where((p) => p.userId == null || p.userId!.isEmpty)
        .toList();

    for (final candidate in unidentified) {
      try {
        final prepared = await _nativeBle
            .connectAndPrepare(peripheralId: candidate.peripheralId)
            .timeout(const Duration(seconds: 8));
        final resolvedId = prepared.userId?.toLowerCase();
        if (resolvedId != null && resolvedId.isNotEmpty) {
          _nearbyByPeripheral[candidate.peripheralId] = candidate.copyWith(
            userId: resolvedId,
            lastSeenAt: DateTime.now(),
          );
          _emitNearbyList();
        }
        if (resolvedId == targetUserId) {
          await _writeChunksWithPrepared(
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

    throw StateError('Friend is not within Bluetooth range right now.');
  }

  Future<void> _writePacketToPeripheral({
    required String peripheralId,
    required Uint8List packetBytes,
  }) async {
    final prepared = await _nativeBle
        .connectAndPrepare(peripheralId: peripheralId)
        .timeout(const Duration(seconds: 10));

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

    await _writeChunksWithPrepared(
      peripheralId: peripheralId,
      maxWriteLength: prepared.maxWriteLength,
      packetBytes: packetBytes,
    );
  }

  Future<void> _writeChunksWithPrepared({
    required String peripheralId,
    required int maxWriteLength,
    required Uint8List packetBytes,
  }) async {
    final chunks = PacketFramer.chunkPacket(
      packetBytes,
      maxWriteLength: maxWriteLength,
    );
    for (final chunk in chunks) {
      await _nativeBle
          .writeChunk(
            peripheralId: peripheralId,
            bytes: chunk,
            withResponse: true,
          )
          .timeout(const Duration(seconds: 6));
    }
  }

  void _handleNativeEvent(DrimBleEvent event) {
    switch (event) {
      case DrimBleStateEvent():
        _lastState = event;
        _stateController.add(event);

      case DrimBlePeerDiscoveredEvent():
        final uid = event.userId?.toLowerCase();
        // Ignore self-echo if any
        if (uid != null && uid == _localUserId) return;

        final prev = _nearbyByPeripheral[event.peripheralId];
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

      case DrimBleChunkReceivedEvent():
        final assembled = _reassembler.ingestChunk(
          sourceId: event.peripheralId,
          frame: event.bytes,
        );
        if (assembled != null) {
          _incomingPacketController.add(assembled);
        }

      case DrimBleErrorEvent():
        debugPrint('DrimLink BLE [${event.source}]: ${event.message}');
    }
  }

  void _pruneStalePeers() {
    final now = DateTime.now();
    final before = _nearbyByPeripheral.length;
    _nearbyByPeripheral.removeWhere(
      (_, peer) =>
          now.difference(peer.lastSeenAt) > BleConstants.peerStaleTimeout,
    );
    if (_nearbyByPeripheral.length != before) {
      _emitNearbyList();
    }
  }

  List<NearbyBlePeer> _sortedActivePeers() {
    final now = DateTime.now();
    final list = _nearbyByPeripheral.values
        .where((p) => now.difference(p.lastSeenAt) <= BleConstants.peerStaleTimeout)
        .toList()
      ..sort((a, b) => b.rssi.compareTo(a.rssi));
    return list;
  }

  void _emitNearbyList() {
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
  }
}
