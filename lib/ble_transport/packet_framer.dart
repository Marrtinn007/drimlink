import 'dart:math';
import 'dart:typed_data';

import 'ble_constants.dart';

/// Splits serialized wire packets into MTU-safe BLE chunks (20–512 bytes)
/// and reassembles incoming chunks per peripheral + stream ID.
class PacketFramer {
  static final Random _rng = Random.secure();

  /// Splits [packetBytes] into chunks that each fit within [maxWriteLength] bytes
  /// (clamped safely to `[20, 246]` bytes total per GATT write).
  static List<Uint8List> chunkPacket(
    Uint8List packetBytes, {
    required int maxWriteLength,
    int? streamIdOverride,
  }) {
    if (packetBytes.isEmpty) {
      throw ArgumentError('Cannot chunk empty packet');
    }

    final safeWriteMax = maxWriteLength < BleConstants.minWriteLength
        ? BleConstants.minWriteLength
        : maxWriteLength;

    final maxPayloadPerChunk = min(
      safeWriteMax - BleConstants.chunkHeaderSize,
      BleConstants.maxSingleChunkPayload,
    );

    if (maxPayloadPerChunk < 1) {
      throw ArgumentError('maxWriteLength too small: $maxWriteLength');
    }

    final totalChunks =
        (packetBytes.length + maxPayloadPerChunk - 1) ~/ maxPayloadPerChunk;
    if (totalChunks > 255) {
      throw ArgumentError(
        'Packet too large ($totalChunks chunks > 255 max) for BLE MTU $maxWriteLength',
      );
    }

    final streamId = (streamIdOverride ?? _rng.nextInt(0x10000)) & 0xFFFF;
    final streamHi = (streamId >> 8) & 0xFF;
    final streamLo = streamId & 0xFF;

    final chunks = <Uint8List>[];
    for (var i = 0; i < totalChunks; i++) {
      final start = i * maxPayloadPerChunk;
      final end = min(start + maxPayloadPerChunk, packetBytes.length);
      final sliceLen = end - start;

      final frame = Uint8List(BleConstants.chunkHeaderSize + sliceLen);
      frame[0] = BleConstants.chunkMagic;
      frame[1] = streamHi;
      frame[2] = streamLo;
      frame[3] = i;
      frame[4] = totalChunks;
      frame[5] = sliceLen;
      frame.setRange(BleConstants.chunkHeaderSize, frame.length, packetBytes, start);
      chunks.add(frame);
    }
    return chunks;
  }
}

class _InFlightStream {
  final int totalChunks;
  final DateTime createdAt;
  final Map<int, Uint8List> parts = {};

  _InFlightStream({
    required this.totalChunks,
    required this.createdAt,
  });
}

/// Stateful reassembler collecting chunks from concurrent BLE centrals.
class ChunkReassembler {
  final Map<String, _InFlightStream> _buffers = {};

  /// Processes a raw BLE write frame from [sourceId].
  /// Returns the complete reassembled packet bytes once all chunks arrive, or `null` while waiting.
  Uint8List? ingestChunk({
    required String sourceId,
    required Uint8List frame,
    DateTime? nowOverride,
  }) {
    final now = nowOverride ?? DateTime.now();
    _pruneExpired(now);

    if (frame.length <= BleConstants.chunkHeaderSize) return null;
    if (frame[0] != BleConstants.chunkMagic) return null;

    final streamId = (frame[1] << 8) | frame[2];
    final chunkIndex = frame[3];
    final totalChunks = frame[4];
    final payloadLen = frame[5];

    if (totalChunks == 0 || chunkIndex >= totalChunks) return null;
    if (frame.length < BleConstants.chunkHeaderSize + payloadLen) return null;

    final slice = Uint8List.fromList(
      frame.sublist(
        BleConstants.chunkHeaderSize,
        BleConstants.chunkHeaderSize + payloadLen,
      ),
    );

    // Fast path: single-chunk packet (most short messages on iOS MTU >= 185!)
    if (totalChunks == 1 && chunkIndex == 0) {
      return slice;
    }

    final key = '$sourceId:$streamId';
    final existing = _buffers[key];
    if (existing != null && existing.totalChunks != totalChunks) {
      _buffers.remove(key);
    }

    final stream = _buffers.putIfAbsent(
      key,
      () => _InFlightStream(totalChunks: totalChunks, createdAt: now),
    );
    stream.parts[chunkIndex] = slice;

    if (stream.parts.length == totalChunks) {
      _buffers.remove(key);
      var totalLen = 0;
      for (var i = 0; i < totalChunks; i++) {
        final part = stream.parts[i];
        if (part == null) return null;
        totalLen += part.length;
      }
      final full = Uint8List(totalLen);
      var offset = 0;
      for (var i = 0; i < totalChunks; i++) {
        final part = stream.parts[i]!;
        full.setRange(offset, offset + part.length, part);
        offset += part.length;
      }
      return full;
    }

    return null;
  }

  void _pruneExpired(DateTime now) {
    if (_buffers.isEmpty) return;
    _buffers.removeWhere(
      (_, v) => now.difference(v.createdAt) > BleConstants.reassemblyTimeout,
    );
  }
}
