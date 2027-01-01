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

class DrimBlePeerLostEvent extends DrimBleEvent {
  final String peripheralId;
  final String? userId;

  const DrimBlePeerLostEvent({
    required this.peripheralId,
    this.userId,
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

class DrimBleWifiPeersEvent extends DrimBleEvent {
  final List<String> peerUserIds;

  const DrimBleWifiPeersEvent({required this.peerUserIds});
}

class DrimBleWifiPacketEvent extends DrimBleEvent {
  final String userId;
  final Uint8List bytes;

  const DrimBleWifiPacketEvent({
    required this.userId,
    required this.bytes,
  });
}

class DrimVoicePlaybackEndedEvent extends DrimBleEvent {
  final String msgId;

  const DrimVoicePlaybackEndedEvent({required this.msgId});
}

class DrimNotificationTappedEvent extends DrimBleEvent {
  final String conversationId;
  final bool isGroup;

  const DrimNotificationTappedEvent({
    required this.conversationId,
    required this.isGroup,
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

/// Metadata for a photo asset returned by the native gallery bridge (`PHPhotoLibrary` / `MediaStore`).
class DrimPhotoAsset {
  final String id;
  final int width;
  final int height;
  final int createdAtMs;

  const DrimPhotoAsset({
    required this.id,
    required this.width,
    required this.height,
    required this.createdAtMs,
  });
}

/// Dart interface to DrimLink's native Dual-Role BLE engine (iOS CoreBluetooth + Android BLE),
/// Local Notifications (`UNUserNotificationCenter` / `NotificationCompat`),
/// and custom Photo Library / Share / QR Image bridge.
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
      case 'peerLost':
        return DrimBlePeerLostEvent(
          peripheralId: (raw['peripheralId'] as String?) ?? '',
          userId: raw['userId'] as String?,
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
      case 'wifiPeersChanged':
        final list = raw['peerUserIds'];
        final peers = list is List
            ? list.map((e) => e.toString().toLowerCase()).where((e) => e.isNotEmpty).toList()
            : const <String>[];
        return DrimBleWifiPeersEvent(peerUserIds: peers);
      case 'wifiPacketReceived':
        final bytes = raw['bytes'];
        if (bytes is! Uint8List) return null;
        return DrimBleWifiPacketEvent(
          userId: ((raw['userId'] as String?) ?? '').toLowerCase(),
          bytes: bytes,
        );
      case 'voicePlaybackEnded':
        return DrimVoicePlaybackEndedEvent(
          msgId: ((raw['msgId'] as String?) ?? '').toLowerCase(),
        );
      case 'notificationTapped':
        final convId = ((raw['conversationId'] as String?) ?? '').toLowerCase();
        if (convId.isEmpty) return null;
        return DrimNotificationTappedEvent(
          conversationId: convId,
          isGroup: (raw['isGroup'] as bool?) ?? false,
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
    bool inBackground = false,
  }) async {
    await _methods.invokeMethod<bool>('startDualRole', {
      'inBackground': inBackground,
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

  Future<void> syncConnectedPeers() async {
    try {
      await _methods.invokeMethod<bool>('syncConnectedPeers');
    } catch (_) {}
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

  // MARK: - Local Notifications & Lifecycle

  Future<bool> requestNotificationPermission() async {
    try {
      return (await _methods.invokeMethod<bool>('requestNotificationPermission')) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> showLocalNotification({
    required String id,
    required String title,
    required String body,
    String? conversationId,
    bool isGroup = false,
    bool isSos = false,
    Uint8List? avatarPng,
    String? senderName,
    String? senderId,
    String? soundName,
  }) async {
    try {
      await _methods.invokeMethod<bool>('showLocalNotification', {
        'id': id,
        'title': title,
        'body': body,
        'conversationId': conversationId,
        'isGroup': isGroup,
        'isSos': isSos,
        if (avatarPng != null && avatarPng.isNotEmpty) 'avatarPng': avatarPng,
        if (senderName != null && senderName.isNotEmpty)
          'senderName': senderName,
        if (senderId != null && senderId.isNotEmpty) 'senderId': senderId,
        if (soundName != null && soundName.isNotEmpty) 'soundName': soundName,
      });
    } catch (_) {}
  }

  /// Plays a short native preview of a notification sound (`default`, `silent`, `drim_chime`, ...).
  Future<void> previewNotificationSound(String soundName) async {
    try {
      await _methods.invokeMethod<bool>('previewNotificationSound', {
        'soundName': soundName,
      });
    } catch (_) {}
  }

  /// Battery charge in percent, or null when the device cannot tell.
  Future<int?> getBatteryLevel() async {
    try {
      return await _methods.invokeMethod<int>('getBatteryLevel');
    } catch (_) {
      return null;
    }
  }

  Future<bool> isAppInForeground() async {
    try {
      return (await _methods.invokeMethod<bool>('isAppInForeground')) ?? true;
    } catch (_) {
      return true;
    }
  }

  // MARK: - Custom Photo Library, Compression, Save/Share & QR Decode

  Future<String> requestPhotoPermission() async {
    try {
      return (await _methods.invokeMethod<String>('requestPhotoPermission')) ?? 'denied';
    } catch (_) {
      return 'denied';
    }
  }

  Future<List<DrimPhotoAsset>> listPhotos({
    int offset = 0,
    int limit = 60,
  }) async {
    final raw = await _methods.invokeListMethod<dynamic>('listPhotos', {
      'offset': offset,
      'limit': limit,
    });
    if (raw == null) return const [];
    final out = <DrimPhotoAsset>[];
    for (final item in raw) {
      if (item is Map) {
        final id = item['id'] as String?;
        if (id == null || id.isEmpty) continue;
        out.add(
          DrimPhotoAsset(
            id: id,
            width: (item['width'] as num?)?.toInt() ?? 0,
            height: (item['height'] as num?)?.toInt() ?? 0,
            createdAtMs: (item['createdAtMs'] as num?)?.toInt() ?? 0,
          ),
        );
      }
    }
    return out;
  }

  Future<Uint8List?> getPhotoThumbnail({
    required String id,
    int width = 220,
    int height = 220,
  }) async {
    try {
      return await _methods.invokeMethod<Uint8List>('getPhotoThumbnail', {
        'id': id,
        'width': width,
        'height': height,
      });
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> getPhotoCompressed({
    required String id,
    int maxDimension = 420,
    int quality = 48,
  }) async {
    try {
      return await _methods.invokeMethod<Uint8List>('getPhotoCompressed', {
        'id': id,
        'maxDimension': maxDimension,
        'quality': quality,
      });
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> compressImageBytes({
    required Uint8List bytes,
    int maxDimension = 180,
    int quality = 68,
  }) async {
    try {
      return await _methods.invokeMethod<Uint8List>('compressImageBytes', {
        'bytes': bytes,
        'maxDimension': maxDimension,
        'quality': quality,
      });
    } catch (_) {
      return null;
    }
  }

  Future<bool> saveImageToGallery({required Uint8List bytes}) async {
    try {
      return (await _methods.invokeMethod<bool>('saveImageToGallery', {
            'bytes': bytes,
          })) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> shareImage({
    required Uint8List bytes,
    required String fileName,
    String? text,
  }) async {
    try {
      return (await _methods.invokeMethod<bool>('shareImage', {
            'bytes': bytes,
            'fileName': fileName,
            if (text != null) 'text': text,
          })) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<String?> scanQrFromImageBytes({required Uint8List bytes}) async {
    try {
      return await _methods.invokeMethod<String>('scanQrFromImageBytes', {
        'bytes': bytes,
      });
    } catch (_) {
      return null;
    }
  }

  /// Reads iOS Reduce Transparency / Reduce Motion accessibility preferences.
  Future<({bool reduceTransparency, bool reduceMotion})>
      getUiPreferences() async {
    try {
      final raw = await _methods
          .invokeMethod<Map<Object?, Object?>>('getUiPreferences');
      return (
        reduceTransparency: raw?['reduceTransparency'] == true,
        reduceMotion: raw?['reduceMotion'] == true,
      );
    } catch (_) {
      return (reduceTransparency: false, reduceMotion: false);
    }
  }

  // MARK: - P2P Wi-Fi Burst (iOS MultipeerConnectivity AWDL)

  Future<bool> startWifiBurst({required String userId}) async {
    try {
      return (await _methods.invokeMethod<bool>('startWifiBurst', {
            'userId': userId.toLowerCase(),
          })) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopWifiBurst() async {
    try {
      await _methods.invokeMethod<bool>('stopWifiBurst');
    } catch (_) {}
  }

  Future<bool> sendWifiBurst({
    required String targetUserId,
    required Uint8List bytes,
  }) async {
    try {
      return (await _methods.invokeMethod<bool>('sendWifiBurst', {
            'targetUserId': targetUserId.toLowerCase(),
            'bytes': bytes,
          })) ??
          false;
    } catch (_) {
      return false;
    }
  }

  // MARK: - Offline Voice Messages (AVFoundation / MediaRecorder)

  Future<bool> startVoiceRecord() async {
    try {
      return (await _methods.invokeMethod<bool>('startVoiceRecord')) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<({Uint8List bytes, int durationMs})?> stopVoiceRecord() async {
    try {
      final raw = await _methods
          .invokeMethod<Map<Object?, Object?>>('stopVoiceRecord');
      if (raw == null) return null;
      final bytes = raw['bytes'];
      final durationMs = (raw['durationMs'] as num?)?.toInt() ?? 0;
      if (bytes is! Uint8List || bytes.isEmpty) return null;
      return (bytes: bytes, durationMs: durationMs);
    } catch (_) {
      return null;
    }
  }

  Future<void> cancelVoiceRecord() async {
    try {
      await _methods.invokeMethod<bool>('cancelVoiceRecord');
    } catch (_) {}
  }

  Future<bool> playVoiceBytes({
    required Uint8List bytes,
    String? msgId,
  }) async {
    try {
      return (await _methods.invokeMethod<bool>('playVoiceBytes', {
            'bytes': bytes,
            if (msgId != null) 'msgId': msgId.toLowerCase(),
          })) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopVoicePlayback() async {
    try {
      await _methods.invokeMethod<bool>('stopVoicePlayback');
    } catch (_) {}
  }

  // MARK: - Native Biometric App Lock (Face ID / Touch ID) & Offline Backup Share

  Future<bool> canAuthenticateBiometrics() async {
    try {
      return (await _methods.invokeMethod<bool>('canAuthenticateBiometrics')) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticateBiometrics({required String reason}) async {
    try {
      return (await _methods.invokeMethod<bool>('authenticateBiometrics', {
            'reason': reason,
          })) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> shareTextFile({
    required String content,
    required String fileName,
  }) async {
    try {
      return (await _methods.invokeMethod<bool>('shareTextFile', {
            'content': content,
            'fileName': fileName,
          })) ??
          false;
    } catch (_) {
      return false;
    }
  }

  // MARK: - First-Launch Permission Setup Bridge

  /// Returns current native permission states: `'granted' | 'denied' | 'notDetermined'`
  /// for keys: `'bluetooth'`, `'notifications'`, `'photos'`, `'camera'`, `'microphone'`.
  Future<Map<String, String>> getPermissionsStatus() async {
    try {
      final raw = await _methods
          .invokeMapMethod<String, dynamic>('getPermissionsStatus');
      if (raw == null) return const {};
      return raw.map((k, v) => MapEntry(k, v?.toString() ?? 'notDetermined'));
    } catch (_) {
      return const {};
    }
  }

  Future<String> requestBluetoothPermission() async {
    try {
      return (await _methods.invokeMethod<String>(
            'requestBluetoothPermission',
          )) ??
          'notDetermined';
    } catch (_) {
      return 'denied';
    }
  }

  Future<String> requestCameraPermission() async {
    try {
      return (await _methods.invokeMethod<String>(
            'requestCameraPermission',
          )) ??
          'denied';
    } catch (_) {
      return 'denied';
    }
  }

  Future<String> requestMicrophonePermission() async {
    try {
      return (await _methods.invokeMethod<String>(
            'requestMicrophonePermission',
          )) ??
          'denied';
    } catch (_) {
      return 'denied';
    }
  }

  Future<bool> openAppSettings() async {
    try {
      return (await _methods.invokeMethod<bool>('openAppSettings')) ?? false;
    } catch (_) {
      return false;
    }
  }
}
