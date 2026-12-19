/// Core BLE UUIDs and tuning parameters for DrimLink.
class BleConstants {
  /// Custom 128-bit GATT Service UUID advertised by all DrimLink nodes.
  static const String serviceUuid = 'D71A0001-4D52-494D-8000-00805F9B34FB';

  /// Writable GATT Characteristic where chunked encrypted MeshPackets arrive.
  static const String ingressCharUuid = 'D71A0002-4D52-494D-8000-00805F9B34FB';

  /// Readable GATT Characteristic returning `"DL:<16-hex-userId>"` as fallback
  /// when crowded 2.4 GHz venues or iOS omit scan-response local names.
  static const String identityCharUuid = 'D71A0003-4D52-494D-8000-00805F9B34FB';

  /// Frame magic byte (`0xD7`) prefixing every DrimLink BLE chunk.
  static const int chunkMagic = 0xD7;

  /// Fixed 6-byte chunk header:
  /// `[magic(1), streamIdHi(1), streamIdLo(1), chunkIdx(1), totalChunks(1), len(1)]`
  static const int chunkHeaderSize = 6;

  /// Minimum BLE ATT write payload (MTU 23 - 3 = 20 bytes).
  static const int minWriteLength = 20;

  /// Maximum single-chunk payload capped at 240 bytes so length fits in uint8
  /// and stays within optimal CoreBluetooth ATT throughput limits.
  static const int maxSingleChunkPayload = 240;

  /// How long a discovered BLE peer remains marked "Nearby" without new advertisements.
  static const Duration peerStaleTimeout = Duration(seconds: 18);

  /// Incomplete chunk reassembly buffer expiration.
  static const Duration reassemblyTimeout = Duration(seconds: 15);
}
