import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:drimlink/ble_transport/packet_framer.dart';
import 'package:drimlink/identity_crypto/crypto_service.dart';
import 'package:drimlink/identity_crypto/identity_models.dart';
import 'package:drimlink/identity_crypto/key_storage.dart';
import 'package:drimlink/mesh_router/crowd_simulator.dart';
import 'package:drimlink/mesh_router/mesh_packet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DrimLink v2 Group E2EE, Photo Framing & 120-Node Crowd Mesh Sim', () {
    test('encrypts Group Room photos & stage pins for members, blocks bystanders', () async {
      final creatorCrypto = CryptoService(keyStorage: InMemoryKeyStorage());
      final memberCrypto = CryptoService(keyStorage: InMemoryKeyStorage());
      final bystanderCrypto = CryptoService(keyStorage: InMemoryKeyStorage());

      final creator = await creatorCrypto.createIdentity(nickname: 'Martin');
      await memberCrypto.createIdentity(nickname: 'Mint');
      await bystanderCrypto.createIdentity(nickname: 'StrangerRelay');

      // Creator generates 256-bit Group QR Pass and shares offline
      final groupInvite =
          creatorCrypto.generateGroupCredentials(groupName: 'Main Stage Squad');
      final parsedGroup = GroupQrInvite.tryParse(groupInvite.toQrInviteUri());
      expect(parsedGroup, isNotNull);
      expect(parsedGroup!.groupName, 'Main Stage Squad');

      // Simulate a compressed 22 KB JPEG photo + caption inside RichPayloadEnvelope
      final fakeJpeg =
          Uint8List.fromList(List<int>.generate(22000, (i) => (i * 13) & 0xFF));
      final env = RichPayloadEnvelope(
        kind: RichMessageKind.image,
        text: 'ดูไฟหน้าเวทีตอนนี้สวยมาก',
        senderName: creator.nickname,
        imageBytes: fakeJpeg,
      );

      final msgId = MeshPacket.generateRandomMsgId();
      final aad = CryptoService.buildPacketAad(
        protocolVersion: MeshPacket.currentVersion,
        packetType: MeshPacketType.groupChat,
        msgIdBytes: msgId,
        senderIdBytes: creator.userIdBytes,
        recipientIdBytes: parsedGroup.groupIdBytes,
      );

      final encrypted = await creatorCrypto.encryptForGroup(
        plaintext: env.encodeToPlaintext(),
        groupId: parsedGroup.groupId,
        groupSecretKeyBytes: parsedGroup.secretKeyBytes,
        msgIdBytes: msgId,
        aad: aad,
      );

      // Packet traverses 3 hops in the crowd (TTL 6 -> 5 -> 4)
      final packetHop1 = MeshPacket(
        packetType: MeshPacketType.groupChat,
        ttl: 6,
        initialTtl: 6,
        msgIdBytes: msgId,
        senderIdBytes: creator.userIdBytes,
        recipientIdBytes: parsedGroup.groupIdBytes,
        nonce: encrypted.nonce,
        mac: encrypted.mac,
        ciphertext: encrypted.ciphertext,
      );
      final packetHop3 = packetHop1.decrementTtl().decrementTtl();
      expect(packetHop3.ttl, 4);
      expect(packetHop3.hopCount, 3);

      // Chunk & reassemble the ~30 KB encrypted photo packet across BLE burst MTU 244
      final chunks = PacketFramer.chunkPacket(
        packetHop3.encode(),
        maxWriteLength: 244,
      );
      expect(chunks.length, greaterThan(100));

      final reassembler = ChunkReassembler();
      Uint8List? reassembledRaw;
      for (final c in chunks) {
        final out = reassembler.ingestChunk(sourceId: 'relay-node-2', frame: c);
        if (out != null) reassembledRaw = out;
      }
      expect(reassembledRaw, isNotNull);

      final receivedPacket = MeshPacket.tryDecode(reassembledRaw!)!;
      expect(receivedPacket.hopCount, 3);

      // Group member decrypts photo + Thai caption intact
      final clear = await memberCrypto.decryptFromGroup(
        payload: EncryptedPayload(
          nonce: receivedPacket.nonce,
          mac: receivedPacket.mac,
          ciphertext: receivedPacket.ciphertext,
        ),
        groupId: parsedGroup.groupId,
        senderUserId: receivedPacket.senderIdHex,
        groupSecretKeyBytes: parsedGroup.secretKeyBytes,
        msgIdBytes: receivedPacket.msgIdBytes,
        aad: receivedPacket.aadBytes,
      );
      final decodedEnv = RichPayloadEnvelope.decodeFromPlaintext(clear);
      expect(decodedEnv.kind, RichMessageKind.image);
      expect(decodedEnv.text, 'ดูไฟหน้าเวทีตอนนี้สวยมาก');
      expect(decodedEnv.senderName, 'Martin');
      expect(decodedEnv.imageBytes, orderedEquals(fakeJpeg));

      // Bystander relay with wrong/random 32-byte key CANNOT decrypt
      final wrongKey = Uint8List.fromList(List<int>.filled(32, 0x42));
      expect(
        () => bystanderCrypto.decryptFromGroup(
          payload: EncryptedPayload(
            nonce: receivedPacket.nonce,
            mac: receivedPacket.mac,
            ciphertext: receivedPacket.ciphertext,
          ),
          groupId: parsedGroup.groupId,
          senderUserId: receivedPacket.senderIdHex,
          groupSecretKeyBytes: wrongKey,
          msgIdBytes: receivedPacket.msgIdBytes,
          aad: receivedPacket.aadBytes,
        ),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    });

    test('v2 16-bit chunk framer handles >300 chunks even at worst-case 20-byte MTU', () {
      // 4,500 bytes at 20-byte ATT write (12 bytes payload/chunk) = 375 chunks (>255 uint8 limit!)
      final largePayload =
          Uint8List.fromList(List<int>.generate(4500, (i) => i & 0xFF));
      final chunks =
          PacketFramer.chunkPacket(largePayload, maxWriteLength: 20);
      expect(chunks.length, 375);

      final reassembler = ChunkReassembler();
      Uint8List? assembled;
      for (final c in chunks) {
        final r = reassembler.ingestChunk(sourceId: 'ble-peer', frame: c);
        if (r != null) assembled = r;
      }
      expect(assembled, isNotNull);
      expect(assembled!, orderedEquals(largePayload));
    });

    test('120-person festival arena crowd mesh simulation proves multi-hop bridging & dedup', () {
      final sim = CrowdMeshSimulator(seed: 2026);

      // Scenario A: Nobody else in the 120m arena has DrimLink -> 110m gap cannot bridge
      final isolatedCrowd = sim.generateFestivalCrowd(
        totalPeople: 120,
        drimAdoptionFraction: 0.0, // force 0 bystanders with app (clamped to 5% -> test explicit 0)
      );
      final zeroBridgeNodes = [
        isolatedCrowd[0],
        isolatedCrowd[1],
        ...isolatedCrowd.skip(2).map(
              (n) => SimConcertNode(
                id: n.id,
                xMeters: n.xMeters,
                yMeters: n.yMeters,
                hasDrimLink: false,
              ),
            ),
      ];
      final failRes = sim.simulatePacketWave(
        nodes: zeroBridgeNodes,
        bleRangeMeters: 25.0,
        maxTtl: 6,
      );
      expect(failRes.delivered, isFalse);

      // Scenario B: 50% of 130 festivalgoers have DrimLink active, with 10% 2.4GHz RF loss
      final connectedCrowd = sim.generateFestivalCrowd(
        totalPeople: 130,
        drimAdoptionFraction: 0.50,
      );
      final okRes = sim.simulatePacketWave(
        nodes: connectedCrowd,
        bleRangeMeters: 26.0,
        maxTtl: 6,
        rfPacketLossRate: 0.10,
      );
      expect(okRes.delivered, isTrue);
      expect(okRes.hopCount, greaterThanOrEqualTo(4));
      // SeenMessageCache suppresses redundant re-broadcast storms
      expect(okRes.duplicatesSuppressed, greaterThan(10));
    });
  });
}
