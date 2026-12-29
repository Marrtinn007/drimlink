/// Core BLE UUIDs and tuning parameters for DrimLink v2 High-Throughput Mesh.
class BleConstants {
  /// Custom 128-bit GATT Service UUID advertised by all DrimLink nodes.
  static const String serviceUuid = 'D71A0001-4D52-494D-8000-00805F9B34FB';

  /// Writable GATT Characteristic where chunked encrypted MeshPackets arrive.
  static const String ingressCharUuid = 'D71A0002-4D52-494D-8000-00805F9B34FB';

  /// Readable GATT Characteristic returning `"DL:<16-hex-userId>"`.
  static const String identityCharUuid = 'D71A0003-4D52-494D-8000-00805F9B34FB';

  /// Legacy v1 6-byte frame magic (`0xD7`, uint8 chunk count).
  static const int chunkMagicV1 = 0xD7;
  static const int chunkHeaderSizeV1 = 6;

  /// v2 8-byte frame magic (`0xD8`, uint16 chunk index & count up to 65,535 chunks for images).
  /// Layout: `[magic(1), streamHi(1), streamLo(1), idxHi(1), idxLo(1), totalHi(1), totalLo(1), len(1)]`
  static const int chunkMagicV2 = 0xD8;
  static const int chunkHeaderSize = 8;

  /// Minimum BLE ATT write payload (MTU 23 - 3 = 20 bytes).
  static const int minWriteLength = 20;

  /// Maximum single-chunk payload capped at 236 bytes so `8 + 236 = 244 <= 248` ATT limit.
  static const int maxSingleChunkPayload = 236;

  /// How long a discovered BLE peer remains marked "Nearby" without new advertisements or liveness pings.
  /// Longer than two rounds of Android's balanced scan, which listens 1 second in every 4.
  static const Duration peerStaleTimeout = Duration(seconds: 10);
  static const Duration peerStaleTimeoutOffScreen = Duration(seconds: 30);

  /// Activity-refreshed reassembly window (supports fast compact photo & voice transfers over BLE).
  static const Duration reassemblyTimeout = Duration(seconds: 90);
}
