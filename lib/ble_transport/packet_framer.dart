import 'dart:math';
import 'dart:typed_data';

import 'ble_constants.dart';

/// Splits serialized wire packets (including compressed JPEG images) into MTU-safe
/// BLE chunks (20–512 bytes) and reassembles incoming chunks across concurrent peers.
class PacketFramer {
  static final Random _rng = Random.secure();

  /// Splits [packetBytes] into v2 8-byte-header chunks supporting up to 65,535 chunks.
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
    if (totalChunks > 65535) {
      throw ArgumentError('Packet exceeds 65535 BLE chunks ($totalChunks)');
    }

    final streamId = (streamIdOverride ?? _rng.nextInt(0x10000)) & 0xFFFF;
    final streamHi = (streamId >> 8) & 0xFF;
    final streamLo = streamId & 0xFF;
    final totalHi = (totalChunks >> 8) & 0xFF;
    final totalLo = totalChunks & 0xFF;

    final chunks = <Uint8List>[];
    for (var i = 0; i < totalChunks; i++) {
      final start = i * maxPayloadPerChunk;
      final end = min(start + maxPayloadPerChunk, packetBytes.length);
      final sliceLen = end - start;

      final frame = Uint8List(BleConstants.chunkHeaderSize + sliceLen);
      frame[0] = BleConstants.chunkMagicV2;
      frame[1] = streamHi;
      frame[2] = streamLo;
      frame[3] = (i >> 8) & 0xFF;
      frame[4] = i & 0xFF;
      frame[5] = totalHi;
      frame[6] = totalLo;
      frame[7] = sliceLen;
      frame.setRange(
        BleConstants.chunkHeaderSize,
        frame.length,
        packetBytes,
        start,
      );
      chunks.add(frame);
    }
    return chunks;
  }
}

class _InFlightStream {
  final int totalChunks;
  DateTime lastActivityAt;
  final Map<int, Uint8List> parts = {};

  _InFlightStream({
    required this.totalChunks,
    required this.lastActivityAt,
  });
}

/// Stateful reassembler collecting v2 (and legacy v1) chunks from concurrent BLE peers.
class ChunkReassembler {
  final Map<String, _InFlightStream> _buffers = {};

  Uint8List? ingestChunk({
    required String sourceId,
    required Uint8List frame,
    DateTime? nowOverride,
  }) {
    final now = nowOverride ?? DateTime.now();
    _pruneExpired(now);

    if (frame.isEmpty) return null;
    final magic = frame[0];

    late final int streamId;
    late final int chunkIndex;
    late final int totalChunks;
    late final int payloadLen;
    late final int headerLen;

    if (magic == BleConstants.chunkMagicV2) {
      headerLen = BleConstants.chunkHeaderSize;
      if (frame.length <= headerLen) return null;
      streamId = (frame[1] << 8) | frame[2];
      chunkIndex = (frame[3] << 8) | frame[4];
      totalChunks = (frame[5] << 8) | frame[6];
      payloadLen = frame[7];
    } else if (magic == BleConstants.chunkMagicV1) {
      headerLen = BleConstants.chunkHeaderSizeV1;
      if (frame.length <= headerLen) return null;
      streamId = (frame[1] << 8) | frame[2];
      chunkIndex = frame[3];
      totalChunks = frame[4];
      payloadLen = frame[5];
    } else {
      return null;
    }

    if (totalChunks == 0 || chunkIndex >= totalChunks) return null;
    if (frame.length < headerLen + payloadLen) return null;

    final slice = Uint8List.fromList(
      frame.sublist(headerLen, headerLen + payloadLen),
    );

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
      () => _InFlightStream(totalChunks: totalChunks, lastActivityAt: now),
    );
    stream.lastActivityAt = now;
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
      (_, v) =>
          now.difference(v.lastActivityAt) > BleConstants.reassemblyTimeout,
    );
  }
}
