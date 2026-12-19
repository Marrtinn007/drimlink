import 'dart:async';
import 'package:flutter/services.dart';

/// Event types emitted from the native DrimLink BLE Dual-Role engine.
sealed class DrimBleEvent {
  const DrimBleEvent();
}

class DrimBleStateEvent extends DrimBleEvent {
  final String centralState;
  final String peripheralState;
  final bool isScanning;
  final bool isAdvertising;

  const DrimBleStateEvent({
    required this.centralState,
    required this.peripheralState,
    required this.isScanning,
    required this.isAdvertising,
  });

  bool get isReady =>
      centralState == 'poweredOn' && peripheralState == 'poweredOn';
}

class DrimBlePeerDiscoveredEvent extends DrimBleEvent {
  final String peripheralId;
  final String? userId;
  final String advName;
  final int rssi;

  const DrimBlePeerDiscoveredEvent({
    required this.peripheralId,
    required this.userId,
    required this.advName,
    required this.rssi,
  });
}

class DrimBleChunkReceivedEvent extends DrimBleEvent {
  final String peripheralId;
  final Uint8List bytes;

  const DrimBleChunkReceivedEvent({
    required this.peripheralId,
    required this.bytes,
  });
}

class DrimBleTransferProgressEvent extends DrimBleEvent {
  final String peripheralId;
  final int sentChunks;
  final int totalChunks;

  const DrimBleTransferProgressEvent({
    required this.peripheralId,
    required this.sentChunks,
    required this.totalChunks,
  });

  double get fraction =>
      totalChunks <= 0 ? 1.0 : (sentChunks / totalChunks).clamp(0.0, 1.0);
}

class DrimBleErrorEvent extends DrimBleEvent {
  final String source;
  final String message;

  const DrimBleErrorEvent({
    required this.source,
    required this.message,
  });
}

class DrimPreparedConnection {
  final String peripheralId;
  final String? userId;
  final int maxWriteLength;

  const DrimPreparedConnection({
    required this.peripheralId,
    required this.userId,
    required this.maxWriteLength,
  });
}

/// Dart interface to DrimLink's native CoreBluetooth Dual-Role engine.
class DrimLinkBle {
  static const MethodChannel _methods =
      MethodChannel('com.drimlink.ble/methods');
  static const EventChannel _events =
      EventChannel('com.drimlink.ble/events');

  Stream<DrimBleEvent>? _eventStream;

  Stream<DrimBleEvent> get events {
    return _eventStream ??= _events
        .receiveBroadcastStream()
        .map(_parseEvent)
        .where((e) => e != null)
        .cast<DrimBleEvent>();
  }

  DrimBleEvent? _parseEvent(dynamic raw) {
    if (raw is! Map) return null;
    final type = raw['type'] as String?;
    switch (type) {
      case 'stateChanged':
        return DrimBleStateEvent(
          centralState: (raw['centralState'] as String?) ?? 'unknown',
          peripheralState: (raw['peripheralState'] as String?) ?? 'unknown',
          isScanning: (raw['isScanning'] as bool?) ?? false,
          isAdvertising: (raw['isAdvertising'] as bool?) ?? false,
        );
      case 'peerDiscovered':
        return DrimBlePeerDiscoveredEvent(
          peripheralId: (raw['peripheralId'] as String?) ?? '',
          userId: raw['userId'] as String?,
          advName: (raw['advName'] as String?) ?? '',
          rssi: (raw['rssi'] as num?)?.toInt() ?? -90,
        );
      case 'chunkReceived':
        final bytes = raw['bytes'];
        if (bytes is! Uint8List) return null;
        return DrimBleChunkReceivedEvent(
          peripheralId: (raw['peripheralId'] as String?) ?? '',
          bytes: bytes,
        );
      case 'transferProgress':
        return DrimBleTransferProgressEvent(
          peripheralId: (raw['peripheralId'] as String?) ?? '',
          sentChunks: (raw['sentChunks'] as num?)?.toInt() ?? 0,
          totalChunks: (raw['totalChunks'] as num?)?.toInt() ?? 1,
        );
      case 'error':
        return DrimBleErrorEvent(
          source: (raw['source'] as String?) ?? 'ble',
          message: (raw['message'] as String?) ?? 'Unknown BLE error',
        );
      default:
        return null;
    }
  }

  Future<void> startDualRole({
    required String userId,
    required String serviceUuid,
    required String ingressCharUuid,
    required String identityCharUuid,
  }) async {
    await _methods.invokeMethod<bool>('startDualRole', {
      'userId': userId,
      'serviceUuid': serviceUuid,
      'ingressCharUuid': ingressCharUuid,
      'identityCharUuid': identityCharUuid,
    });
  }

  Future<void> stopDualRole() async {
    await _methods.invokeMethod<bool>('stopDualRole');
  }

  Future<void> refreshScan() async {
    await _methods.invokeMethod<bool>('refreshScan');
  }

  Future<DrimPreparedConnection> connectAndPrepare({
    required String peripheralId,
  }) async {
    final res = await _methods.invokeMapMethod<String, dynamic>(
      'connectAndPrepare',
      {'peripheralId': peripheralId},
    );
    if (res == null) {
      throw PlatformException(
        code: 'EMPTY_PREPARE',
        message: 'Native BLE prepare returned null',
      );
    }
    return DrimPreparedConnection(
      peripheralId: (res['peripheralId'] as String?) ?? peripheralId,
      userId: res['userId'] as String?,
      maxWriteLength: (res['maxWriteLength'] as num?)?.toInt() ?? 20,
    );
  }

  Future<void> writeChunk({
    required String peripheralId,
    required Uint8List bytes,
    bool withResponse = true,
  }) async {
    await _methods.invokeMethod<bool>('writeChunk', {
      'peripheralId': peripheralId,
      'bytes': bytes,
      'withResponse': withResponse,
    });
  }

  Future<void> writeChunksBatch({
    required String peripheralId,
    required List<Uint8List> chunks,
  }) async {
    await _methods.invokeMethod<bool>('writeChunksBatch', {
      'peripheralId': peripheralId,
      'chunks': chunks,
    });
  }
}
