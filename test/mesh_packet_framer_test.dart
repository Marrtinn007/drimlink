import 'dart:typed_data';
import 'package:drimlink/ble_transport/packet_framer.dart';
import 'package:drimlink/mesh_router/dedup_cache.dart';
import 'package:drimlink/mesh_router/mesh_packet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DrimLink Binary MeshPacket & BLE MTU Framing', () {
    test('encodes and decodes 55-byte MeshPacket header accurately', () {
      final packet = MeshPacket(
        packetType: MeshPacketType.chat,
        ttl: 1,
        msgIdBytes: Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]),
        senderIdBytes: Uint8List.fromList([10, 11, 12, 13, 14, 15, 16, 17]),
        recipientIdBytes: Uint8List.fromList([20, 21, 22, 23, 24, 25, 26, 27]),
        nonce: Uint8List.fromList(List<int>.generate(12, (i) => i + 1)),
        mac: Uint8List.fromList(List<int>.generate(16, (i) => i + 100)),
        ciphertext: Uint8List.fromList([99, 98, 97, 96]),
      );

      final raw = packet.encode();
      expect(raw.length, MeshPacket.headerSize + 4);

      final decoded = MeshPacket.tryDecode(raw);
      expect(decoded, isNotNull);
      expect(decoded!.packetType, MeshPacketType.chat);
      expect(decoded.ttl, 1);
      expect(decoded.msgIdHex, packet.msgIdHex);
      expect(decoded.senderIdHex, packet.senderIdHex);
      expect(decoded.recipientIdHex, packet.recipientIdHex);
      expect(decoded.ciphertext, orderedEquals([99, 98, 97, 96]));
    });

    test('chunks and reassembles across worst-case 20-byte BLE MTU out of order', () {
      final payload = Uint8List.fromList(
        List<int>.generate(135, (i) => (i * 7) & 0xFF),
      );

      // Worst-case 20-byte BLE ATT write -> 12 bytes payload per 8-byte v2 header frame = 12 chunks
      final chunks = PacketFramer.chunkPacket(
        payload,
        maxWriteLength: 20,
        streamIdOverride: 0xBEEF,
      );
      expect(chunks.length, 12);
      for (final c in chunks) {
        expect(c.length <= 20, isTrue);
      }

      // Feed chunks out-of-order (reversed) into ChunkReassembler
      final reassembler = ChunkReassembler();
      Uint8List? assembled;
      for (final c in chunks.reversed) {
        final res = reassembler.ingestChunk(
          sourceId: 'peer-ipad-uuid',
          frame: c,
        );
        if (res != null) assembled = res;
      }

      expect(assembled, isNotNull);
      expect(assembled!, orderedEquals(payload));
    });

    test('fast-paths single chunk on typical iOS MTU 185', () {
      final payload = Uint8List.fromList(List<int>.generate(120, (i) => i));
      final chunks = PacketFramer.chunkPacket(payload, maxWriteLength: 185);
      expect(chunks.length, 1);

      final reassembler = ChunkReassembler();
      final result = reassembler.ingestChunk(
        sourceId: 'peer-iphone-uuid',
        frame: chunks.single,
      );
      expect(result, isNotNull);
      expect(result!, orderedEquals(payload));
    });

    test('SeenMessageCache suppresses duplicates and evicts oldest LRU entry', () {
      final cache = SeenMessageCache(maxEntries: 3);
      expect(cache.markIfNew('aaaa000000000001'), isTrue);
      expect(cache.markIfNew('aaaa000000000001'), isFalse); // duplicate
      expect(cache.markIfNew('aaaa000000000002'), isTrue);
      expect(cache.markIfNew('aaaa000000000003'), isTrue);

      // Refresh entry 1 so entry 2 becomes least-recently-used
      expect(cache.markIfNew('aaaa000000000001'), isFalse);

      // Adding entry 4 evicts entry 2
      expect(cache.markIfNew('aaaa000000000004'), isTrue);
      expect(cache.contains('aaaa000000000001'), isTrue);
      expect(cache.contains('aaaa000000000002'), isFalse);
      expect(cache.contains('aaaa000000000004'), isTrue);
    });
  });
}
