import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:drimlink/ble_transport/ble_transport_service.dart';
import 'package:drimlink/identity_crypto/crypto_service.dart';
import 'package:drimlink/identity_crypto/identity_models.dart';
import 'package:drimlink/identity_crypto/key_storage.dart';
import 'package:drimlink/mesh_router/data_mule_service.dart';
import 'package:drimlink/mesh_router/mesh_packet.dart';
import 'package:drimlink/mesh_router/mesh_router_service.dart';
import 'package:drimlink/ui_storage/controller/notification_policy.dart';
import 'package:drimlink/ui_storage/storage/models.dart';
import 'package:drimlink/ui_storage/theme/drim_theme.dart';
import 'package:drimlink/ui_storage/widgets/drim_primitives.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

MeshPacket _makeDummyPacket({
  required int msgByte,
  int packetType = MeshPacketType.chat,
  String senderHex = '1111111111111111',
  String recipientHex = '2222222222222222',
  int ttl = 5,
  int payloadLen = 20,
}) {
  return MeshPacket(
    packetType: packetType,
    ttl: ttl,
    initialTtl: 6,
    msgIdBytes: Uint8List.fromList([msgByte, 0, 0, 0, 0, 0, 0, msgByte]),
    senderIdBytes: ByteCodec.fromHex(senderHex),
    recipientIdBytes: ByteCodec.fromHex(recipientHex),
    nonce: Uint8List(12),
    mac: Uint8List(16),
    ciphertext: Uint8List.fromList(List<int>.generate(payloadLen, (i) => i & 0xFF)),
  );
}

void main() {
  group('Phase 3.1 Data Mule Custody Buffer (Spray-and-Wait)', () {
    test('accepts opaque E2EE packet, rejects duplicates & TTL=0, respects disabled toggle', () async {
      final storage = InMemoryCustodyStorage();
      final mule = DataMuleService(storage: storage);
      final now = DateTime(2026, 12, 20, 12, 0);

      final pkt = _makeDummyPacket(msgByte: 1, ttl: 5);
      expect(await mule.acceptCustody(pkt, now: now), isTrue);
      // Duplicate rejected
      expect(await mule.acceptCustody(pkt, now: now), isFalse);
      // TTL=0 rejected
      expect(await mule.acceptCustody(_makeDummyPacket(msgByte: 2, ttl: 0), now: now), isFalse);

      // Disabled toggle rejects new packets
      mule.enabled = false;
      expect(await mule.acceptCustody(_makeDummyPacket(msgByte: 3, ttl: 5), now: now), isFalse);

      expect((await mule.getAllPackets()).length, 1);
    });

    test('prunes expired packets and enforces count & byte capacity caps', () async {
      final storage = InMemoryCustodyStorage();
      final mule = DataMuleService(
        storage: storage,
        maxPackets: 2,
        maxTotalBytes: 200,
      );
      final t0 = DateTime(2026, 12, 20, 12, 0);

      final p1 = _makeDummyPacket(msgByte: 1, payloadLen: 20); // total 75 bytes
      final p2 = _makeDummyPacket(msgByte: 2, payloadLen: 20); // total 75 bytes
      final p3 = _makeDummyPacket(msgByte: 3, payloadLen: 20); // evicts p1

      expect(await mule.acceptCustody(p1, now: t0, customTtl: const Duration(minutes: 10)), isTrue);
      expect(await mule.acceptCustody(p2, now: t0.add(const Duration(seconds: 1)), customTtl: const Duration(hours: 2)), isTrue);
      expect(await mule.acceptCustody(p3, now: t0.add(const Duration(seconds: 2)), customTtl: const Duration(hours: 2)), isTrue);

      final afterEvict = await mule.getAllPackets();
      expect(afterEvict.length, 2);
      expect(afterEvict.map((e) => e.msgId), orderedEquals([p2.msgIdHex, p3.msgIdHex]));

      // After 3 hours, all remaining packets expire and get pruned
      final earned = await mule.flushForNearbyPeers(
        nearbyUserIds: ['2222222222222222'],
        myUserId: 'aaaaaaaaaaaaaaaa',
        sendDirect: (_, __) async {},
        now: t0.add(const Duration(hours: 3)),
      );
      expect(earned, 0);
      expect(await mule.getAllPackets(), isEmpty);
    });

    test('direct encounter delivers immediately, deletes from custody, and awards +1 Spark', () async {
      final storage = InMemoryCustodyStorage();
      final mule = DataMuleService(storage: storage);
      final t0 = DateTime(2026, 12, 20, 12, 0);

      final pkt = _makeDummyPacket(
        msgByte: 7,
        senderHex: '1111111111111111',
        recipientHex: '2222222222222222',
      );
      await mule.acceptCustody(pkt, now: t0);

      final sentTargets = <String>[];
      final sentBytes = <Uint8List>[];
      final spark = await mule.flushForNearbyPeers(
        nearbyUserIds: ['3333333333333333', '2222222222222222'],
        myUserId: 'aaaaaaaaaaaaaaaa',
        sendDirect: (target, bytes) async {
          sentTargets.add(target);
          sentBytes.add(bytes);
        },
        now: t0.add(const Duration(minutes: 5)),
      );

      expect(spark, 1);
      expect(sentTargets, ['2222222222222222']);
      // Exact zero-knowledge wire bytes preserved
      expect(sentBytes.single, orderedEquals(pkt.encode()));
      // Deleted from custody once final recipient received it
      expect(await mule.getAllPackets(), isEmpty);
    });

    test('Spray-and-Wait avoids spamming the same bridge peer and waits with last copy', () async {
      final storage = InMemoryCustodyStorage();
      final mule = DataMuleService(storage: storage, defaultSprayCopies: 2);
      final t0 = DateTime(2026, 12, 20, 12, 0);

      final pkt = _makeDummyPacket(
        msgByte: 9,
        senderHex: '1111111111111111',
        recipientHex: '2222222222222222',
      );
      await mule.acceptCustody(pkt, now: t0);

      final sent = <String>[];
      // First encounter with stranger A -> spray 1 copy (remainingCopies drops 2 -> 1)
      final s1 = await mule.flushForNearbyPeers(
        nearbyUserIds: ['aaaaaaaaaaaaaaaa'],
        myUserId: '9999999999999999',
        sendDirect: (t, _) async => sent.add(t),
        now: t0.add(const Duration(minutes: 1)),
      );
      expect(s1, 1);
      expect(sent, ['aaaaaaaaaaaaaaaa']);

      // Meeting stranger A again -> no duplicate spam
      final s2 = await mule.flushForNearbyPeers(
        nearbyUserIds: ['aaaaaaaaaaaaaaaa'],
        myUserId: '9999999999999999',
        sendDirect: (t, _) async => sent.add(t),
        now: t0.add(const Duration(minutes: 2)),
      );
      expect(s2, 0);

      // Meeting stranger B while at remainingCopies == 1 -> WAIT for final recipient
      final s3 = await mule.flushForNearbyPeers(
        nearbyUserIds: ['bbbbbbbbbbbbbbbb'],
        myUserId: '9999999999999999',
        sendDirect: (t, _) async => sent.add(t),
        now: t0.add(const Duration(minutes: 3)),
      );
      expect(s3, 0);
      expect((await mule.getAllPackets()).single.remainingCopies, 1);

      // Finally meeting real recipient -> delivers and clears buffer!
      final s4 = await mule.flushForNearbyPeers(
        nearbyUserIds: ['2222222222222222'],
        myUserId: '9999999999999999',
        sendDirect: (t, _) async => sent.add(t),
        now: t0.add(const Duration(minutes: 4)),
      );
      expect(s4, 1);
      expect(await mule.getAllPackets(), isEmpty);
    });
  });

  group('Phase 3.2 Notification Decision Engine', () {
    IncomingDecryptedMessage msg({
      required RichMessageKind kind,
      String text = '',
      String? spotLabel,
      String? groupId,
    }) {
      return IncomingDecryptedMessage(
        msgId: 'aa11bb22cc33dd44',
        senderUserId: '8f2c1a9044b1e7c2',
        groupId: groupId,
        envelope: RichPayloadEnvelope(
          kind: kind,
          text: text,
          spotLabel: spotLabel,
          senderName: 'Mint',
        ),
        hopCount: 2,
        receivedAt: DateTime(2026, 12, 20, 21, 0),
      );
    }

    test('suppresses notifications when foreground, BLE disabled, relaying for stranger, or silent control packets', () {
      final textMsg = msg(kind: RichMessageKind.text, text: 'hello');
      expect(
        NotificationDecisionEngine.evaluate(
          bleReceiveEnabled: true,
          isAppInForeground: true,
          activeConversationKey: null,
          incoming: textMsg,
          resolvedSenderName: 'Mint',
        ),
        isNull,
      );
      expect(
        NotificationDecisionEngine.evaluate(
          bleReceiveEnabled: false,
          isAppInForeground: false,
          activeConversationKey: null,
          incoming: textMsg,
          resolvedSenderName: 'Mint',
        ),
        isNull,
      );
      expect(
        NotificationDecisionEngine.evaluate(
          bleReceiveEnabled: true,
          isAppInForeground: false,
          activeConversationKey: null,
          incoming: textMsg,
          resolvedSenderName: 'Mint',
          isRelayedForStranger: true,
        ),
        isNull,
      );
      for (final silent in [
        RichMessageKind.profile,
        RichMessageKind.groupHello,
        RichMessageKind.unsend,
        RichMessageKind.system,
        RichMessageKind.readReceipt,
      ]) {
        expect(
          NotificationDecisionEngine.evaluate(
            bleReceiveEnabled: true,
            isAppInForeground: false,
            activeConversationKey: null,
            incoming: msg(kind: silent, text: 'x'),
            resolvedSenderName: 'Mint',
          ),
          isNull,
        );
      }
    });

    test('formats background notifications for 1-to-1, photo, SOS, and group join', () {
      final dm = NotificationDecisionEngine.evaluate(
        bleReceiveEnabled: true,
        isAppInForeground: false,
        activeConversationKey: null,
        incoming: msg(kind: RichMessageKind.text, text: 'ถึงหน้าเวทีแล้ว'),
        resolvedSenderName: 'Mint',
      );
      expect(dm, isNotNull);
      expect(dm!.title, 'Mint');
      expect(dm.body, 'ถึงหน้าเวทีแล้ว');
      expect(dm.isSos, isFalse);

      final sos = NotificationDecisionEngine.evaluate(
        bleReceiveEnabled: true,
        isAppInForeground: false,
        activeConversationKey: null,
        incoming: msg(
          kind: RichMessageKind.sos,
          spotLabel: 'Medical Tent',
          text: 'ต้องการน้ำด่วน',
        ),
        resolvedSenderName: 'Mint',
      );
      expect(sos, isNotNull);
      expect(sos!.isSos, isTrue);
      expect(sos.title, contains('SOS'));

      final grpJoin = NotificationDecisionEngine.evaluate(
        bleReceiveEnabled: true,
        isAppInForeground: false,
        activeConversationKey: null,
        incoming: msg(
          kind: RichMessageKind.groupJoin,
          groupId: '1234567890abcdef',
        ),
        resolvedSenderName: 'Ken',
        groupName: 'Main Stage Squad',
      );
      expect(grpJoin, isNotNull);
      expect(grpJoin!.isGroup, isTrue);
      expect(grpJoin.title, 'Main Stage Squad');
      expect(grpJoin.body, contains('Ken'));
    });

    test('nudge is never an SOS and hides the sender when hidePreviews is true', () {
      LocalNotificationPayload notify(
        RichMessageKind kind, {
        required bool isThai,
        bool hidePreviews = false,
        String? groupId,
      }) =>
          NotificationDecisionEngine.evaluate(
            bleReceiveEnabled: true,
            isAppInForeground: false,
            activeConversationKey: null,
            incoming: msg(kind: kind, groupId: groupId),
            resolvedSenderName: 'Mint',
            groupName: groupId == null ? null : 'Main Stage Squad',
            isThai: isThai,
            hidePreviews: hidePreviews,
          )!;

      for (final isThai in [true, false]) {
        for (final groupId in [null, '1234567890abcdef']) {
          final nudge = notify(RichMessageKind.nudge, isThai: isThai, groupId: groupId);
          expect(nudge.isSos, isFalse);
          expect(nudge.title, groupId == null ? 'Mint' : 'Main Stage Squad');
          expect(nudge.body, isThai ? '⚡ Mint สะกิดเรียกคุณ!' : '⚡ Mint nudged you!');

          final hidden = notify(
            RichMessageKind.nudge,
            isThai: isThai,
            groupId: groupId,
            hidePreviews: true,
          );
          expect(hidden.isSos, isFalse);
          expect(hidden.title, 'DrimLink');
          expect(hidden.body, isThai ? 'มีเพื่อนสะกิดเรียกคุณ' : 'A friend nudged you');

          final sos = notify(RichMessageKind.sos, isThai: isThai, groupId: groupId);
          expect(sos.isSos, isTrue);
          expect(sos.title, groupId == null ? 'SOS · Mint' : 'SOS · Main Stage Squad');

          final hiddenSos = notify(
            RichMessageKind.sos,
            isThai: isThai,
            groupId: groupId,
            hidePreviews: true,
          );
          expect(hiddenSos.isSos, isTrue);
          expect(hiddenSos.body, isThai ? 'แจ้งเตือนฉุกเฉิน SOS' : 'Emergency SOS alert');
        }
      }
    });
  });

  group('Group QR creatorId & RichPayloadEnvelope v3 kinds', () {
    test('GroupQrInvite supports optional cid and remains backwards-compatible with v1 QR', () {
      final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 5));
      final withCreator = GroupQrInvite(
        groupId: '0102030405060708',
        groupName: 'Stage Crew',
        secretKeyBytes: key,
        creatorId: 'aabbccddeeff0011',
      );
      final parsed = GroupQrInvite.tryParse(withCreator.toQrInviteUri());
      expect(parsed, isNotNull);
      expect(parsed!.creatorId, 'aabbccddeeff0011');
      expect(parsed.groupName, 'Stage Crew');

      // Legacy v1 QR without cid still parses cleanly
      final legacy = GroupQrInvite(
        groupId: '0102030405060708',
        groupName: 'Old Squad',
        secretKeyBytes: key,
      );
      final parsedLegacy = GroupQrInvite.tryParse(legacy.toQrInviteUri());
      expect(parsedLegacy, isNotNull);
      expect(parsedLegacy!.creatorId, isNull);
    });

    test('RichPayloadEnvelope round-trips unsend, groupJoin, groupHello, groupDisband, and readReceipt', () {
      for (final kind in [
        RichMessageKind.unsend,
        RichMessageKind.groupJoin,
        RichMessageKind.groupHello,
        RichMessageKind.groupDisband,
        RichMessageKind.readReceipt,
      ]) {
        final env = RichPayloadEnvelope(
          kind: kind,
          text: 'payload-123',
          senderName: 'Martin',
        );
        final decoded =
            RichPayloadEnvelope.decodeFromPlaintext(env.encodeToPlaintext());
        expect(decoded.kind, kind);
        expect(decoded.text, 'payload-123');
        expect(decoded.senderName, 'Martin');
      }
    });

    test('ephemeral readReceipt MeshPacket preserves initialTtl == 2 after decrement', () {
      final ephemeral = _makeDummyPacket(msgByte: 42, ttl: 2);
      final encoded = MeshPacket(
        packetType: MeshPacketType.chat,
        ttl: 2,
        initialTtl: 2,
        msgIdBytes: ephemeral.msgIdBytes,
        senderIdBytes: ephemeral.senderIdBytes,
        recipientIdBytes: ephemeral.recipientIdBytes,
        nonce: ephemeral.nonce,
        mac: ephemeral.mac,
        ciphertext: ephemeral.ciphertext,
      ).decrementTtl();
      final decoded = MeshPacket.tryDecode(encoded.encode());
      expect(decoded, isNotNull);
      expect(decoded!.initialTtl, 2);
      expect(decoded.ttl, 1);
    });

    test('RichPayloadEnvelope round-trips reply metadata while keeping plain text compact', () {
      const plain = RichPayloadEnvelope(
        kind: RichMessageKind.text,
        text: 'hello plain',
      );
      expect(plain.encodeToPlaintext(), 'hello plain');
      final decodedPlain =
          RichPayloadEnvelope.decodeFromPlaintext(plain.encodeToPlaintext());
      expect(decodedPlain.replyToMsgId, isNull);
      expect(decodedPlain.replyToPreview, isNull);
      expect(decodedPlain.replyToSenderName, isNull);

      const reply = RichPayloadEnvelope(
        kind: RichMessageKind.text,
        text: 'On my way!',
        senderName: 'Martin',
        replyToMsgId: '0123456789abcdef',
        replyToPreview: 'Meet at Sound Booth',
        replyToSenderName: 'Mint',
      );
      final wire = reply.encodeToPlaintext();
      final decodedReply = RichPayloadEnvelope.decodeFromPlaintext(wire);
      expect(decodedReply.kind, RichMessageKind.text);
      expect(decodedReply.text, 'On my way!');
      expect(decodedReply.senderName, 'Martin');
      expect(decodedReply.replyToMsgId, '0123456789abcdef');
      expect(decodedReply.replyToPreview, 'Meet at Sound Booth');
      expect(decodedReply.replyToSenderName, 'Mint');
    });

    test('RichPayloadEnvelope round-trips voice note bytes and duration', () {
      final sampleAudio = Uint8List.fromList([0, 1, 2, 3, 4, 5, 6, 7]);
      final env = RichPayloadEnvelope(
        kind: RichMessageKind.voice,
        senderName: 'Mint',
        audioBytes: sampleAudio,
        audioDurationMs: 4200,
      );
      final decoded =
          RichPayloadEnvelope.decodeFromPlaintext(env.encodeToPlaintext());
      expect(decoded.kind, RichMessageKind.voice);
      expect(decoded.senderName, 'Mint');
      expect(decoded.audioDurationMs, 4200);
      expect(decoded.audioBytes, orderedEquals(sampleAudio));
    });

    test('NotificationDecisionEngine formats voice notes and redacts when hidePreviews is true', () {
      final voiceMsg = IncomingDecryptedMessage(
        msgId: 'ff11ee22dd33cc44',
        senderUserId: '8f2c1a9044b1e7c2',
        envelope: RichPayloadEnvelope(
          kind: RichMessageKind.voice,
          senderName: 'Mint',
          audioBytes: Uint8List.fromList([1, 2, 3]),
          audioDurationMs: 7000,
        ),
        hopCount: 1,
        receivedAt: DateTime(2026, 12, 20, 21, 0),
      );
      final voiceTh = NotificationDecisionEngine.evaluate(
        bleReceiveEnabled: true,
        isAppInForeground: false,
        activeConversationKey: null,
        incoming: voiceMsg,
        resolvedSenderName: 'Mint',
        isThai: true,
      );
      expect(voiceTh, isNotNull);
      expect(voiceTh!.body, contains('ส่งข้อความเสียง'));
      expect(voiceTh.body, contains('0:07'));

      final voiceEn = NotificationDecisionEngine.evaluate(
        bleReceiveEnabled: true,
        isAppInForeground: false,
        activeConversationKey: null,
        incoming: voiceMsg,
        resolvedSenderName: 'Mint',
        isThai: false,
      );
      expect(voiceEn, isNotNull);
      expect(voiceEn!.body, contains('Sent a voice message'));
      expect(voiceEn.body, contains('0:07'));

      final hidden = NotificationDecisionEngine.evaluate(
        bleReceiveEnabled: true,
        isAppInForeground: false,
        activeConversationKey: null,
        incoming: IncomingDecryptedMessage(
          msgId: '1122334455667788',
          senderUserId: '8f2c1a9044b1e7c2',
          envelope: const RichPayloadEnvelope(
            kind: RichMessageKind.text,
            text: 'Top secret message',
            senderName: 'Mint',
          ),
          hopCount: 1,
          receivedAt: DateTime(2026, 12, 20, 21, 0),
        ),
        resolvedSenderName: 'Mint',
        isThai: false,
        hidePreviews: true,
      );
      expect(hidden, isNotNull);
      expect(hidden!.title, 'DrimLink');
      expect(hidden.body, 'New encrypted message');

      final hiddenSos = NotificationDecisionEngine.evaluate(
        bleReceiveEnabled: true,
        isAppInForeground: false,
        activeConversationKey: null,
        incoming: IncomingDecryptedMessage(
          msgId: '9988776655443322',
          senderUserId: '8f2c1a9044b1e7c2',
          envelope: const RichPayloadEnvelope(
            kind: RichMessageKind.sos,
            spotLabel: 'Gate B',
            senderName: 'Mint',
          ),
          hopCount: 1,
          receivedAt: DateTime(2026, 12, 20, 21, 0),
        ),
        resolvedSenderName: 'Mint',
        isThai: true,
        hidePreviews: true,
      );
      expect(hiddenSos, isNotNull);
      expect(hiddenSos!.title, 'DrimLink');
      expect(hiddenSos.body, 'แจ้งเตือนฉุกเฉิน SOS');
      expect(hiddenSos.isSos, isTrue);
    });

    test('DrimStorageStats formats byte sizes and clamps otherBytes safely', () {
      expect(DrimStorageStats.formatBytes(0), '0 KB');
      expect(DrimStorageStats.formatBytes(2048), '2 KB');
      expect(DrimStorageStats.formatBytes(1572864), '1.5 MB');
      expect(DrimStorageStats.formatBytes(12 * 1024 * 1024), '12 MB');

      const stats = DrimStorageStats(
        dbFileBytes: 1000,
        photoBytes: 600,
        voiceBytes: 500,
        custodyBytes: 200,
      );
      expect(stats.mediaBytes, 1100);
      expect(stats.otherBytes, 0);
    });
  });

  group('Phase 3 End-to-End Offline Pocket-Carry Data Mule', () {
    test('End-to-end pocket-carry Data Mule: stranger carries E2EE photo blindly, earns +1 Spark, self-spray earns 0 Spark', () async {
      final aliceCrypto = CryptoService(keyStorage: InMemoryKeyStorage());
      final charlieCrypto = CryptoService(keyStorage: InMemoryKeyStorage());
      final bobCrypto = CryptoService(keyStorage: InMemoryKeyStorage());

      final alice = await aliceCrypto.createIdentity(nickname: 'Alice');
      final charlie = await charlieCrypto.createIdentity(nickname: 'CharlieMule');
      final bob = await bobCrypto.createIdentity(nickname: 'Bob');

      final fakePhoto = Uint8List.fromList(List<int>.generate(4096, (i) => (i * 7 + 3) & 0xFF));
      final env = RichPayloadEnvelope(
        kind: RichMessageKind.image,
        text: 'ฝากคนเดินสวนกันเอาไปส่งนะ',
        senderName: alice.nickname,
        imageBytes: fakePhoto,
      );

      final aliceRouter = MeshRouterService(
        crypto: aliceCrypto,
        transport: BleTransportService(),
        peerKeyLookup: (_) async => null,
        enableCollisionJitter: false,
      );
      final packet = await aliceRouter.buildDirectMeshPacket(
        recipientUserId: bob.userId,
        recipientPublicKeyBytes: bob.publicKeyBytes,
        envelope: env,
      );

      // 1. Source Spray-and-Wait: Alice sprays to a 2nd carrier without earning self-farmed Spark
      final aliceMule = DataMuleService(storage: InMemoryCustodyStorage());
      final t0 = DateTime(2026, 12, 28, 10, 0);
      await aliceMule.acceptCustody(
        packet,
        now: t0,
        alreadySprayedPeers: {charlie.userId},
        initialCopies: 2,
      );
      final selfSpark = await aliceMule.flushForNearbyPeers(
        nearbyUserIds: ['dddddddddddddddd'],
        myUserId: alice.userId,
        sendDirect: (_, __) async {},
        now: t0.add(const Duration(minutes: 1)),
      );
      expect(selfSpark, 0);

      // 2. Stranger Charlie accepts custody of decremented packet, CANNOT decrypt a single byte!
      final charlieMule = DataMuleService(storage: InMemoryCustodyStorage());
      final carriedPacket = packet.decrementTtl();
      expect(await charlieMule.acceptCustody(carriedPacket, now: t0), isTrue);

      expect(
        () => charlieCrypto.decryptFromPeer(
          payload: EncryptedPayload(
            nonce: carriedPacket.nonce,
            mac: carriedPacket.mac,
            ciphertext: carriedPacket.ciphertext,
          ),
          senderUserId: alice.userId,
          senderPublicKeyBytes: alice.publicKeyBytes,
          aad: carriedPacket.aadBytes,
        ),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );

      // 3. 25 minutes later Charlie walks past Bob -> delivers bytes, deletes custody, earns +1 Drim Spark!
      Uint8List? deliveredWire;
      final charlieSpark = await charlieMule.flushForNearbyPeers(
        nearbyUserIds: [bob.userId],
        myUserId: charlie.userId,
        sendDirect: (target, bytes) async {
          expect(target, bob.userId);
          deliveredWire = bytes;
        },
        now: t0.add(const Duration(minutes: 25)),
      );
      expect(charlieSpark, 1);
      expect(deliveredWire, isNotNull);
      expect(await charlieMule.getAllPackets(), isEmpty);

      // 4. Bob ingests and decrypts the exact photo & Thai caption!
      final bobRouter = MeshRouterService(
        crypto: bobCrypto,
        transport: BleTransportService(),
        peerKeyLookup: (uid) async =>
            uid == alice.userId ? alice.publicKeyBytes : null,
        enableCollisionJitter: false,
      );
      IncomingDecryptedMessage? received;
      final sub = bobRouter.incomingMessages.listen((m) => received = m);
      expect(await bobRouter.ingestExternalPacket(deliveredWire!), isTrue);
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(received, isNotNull);
      expect(received!.senderUserId, alice.userId);
      expect(received!.hopCount, 2);
      expect(received!.envelope.kind, RichMessageKind.image);
      expect(received!.envelope.text, 'ฝากคนเดินสวนกันเอาไปส่งนะ');
      expect(received!.envelope.imageBytes, orderedEquals(fakePhoto));

      await aliceRouter.dispose();
      await bobRouter.dispose();
    });
  });

  group('Composer Send Button Alignment & Send/Receive Bubble Animations', () {
    testWidgets('DrimComposerActionBtn sits concentrically at exact 44px vertical center alongside + button and pill', (tester) async {
      var canSend = false;
      var sentCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return Center(
                  child: SizedBox(
                    width: 360,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        DrimTouchable(
                          onTap: () {},
                          child: Container(
                            key: const ValueKey('plus_btn'),
                            width: 44,
                            height: 44,
                            decoration: const BoxDecoration(
                              color: Color(0xFF1A1A20),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.add_rounded, size: 22),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Container(
                            key: const ValueKey('composer_pill'),
                            constraints: const BoxConstraints(minHeight: 44),
                            decoration: BoxDecoration(
                              color: const Color(0xFF16161B),
                              borderRadius: BorderRadius.circular(22),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(
                                  child: TextField(
                                    onChanged: (v) => setState(
                                      () => canSend = v.trim().isNotEmpty,
                                    ),
                                    style: const TextStyle(
                                      fontSize: 15,
                                      height: 1.333,
                                    ),
                                    strutStyle: const StrutStyle(
                                      fontSize: 15,
                                      height: 1.333,
                                      forceStrutHeight: true,
                                    ),
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      contentPadding: EdgeInsets.fromLTRB(
                                        16,
                                        12,
                                        4,
                                        12,
                                      ),
                                      border: InputBorder.none,
                                    ),
                                  ),
                                ),
                                DrimComposerActionBtn(
                                  canSend: canSend,
                                  accent: DrimFinish.voltField.accent,
                                  accentInk: DrimFinish.voltField.accentInk,
                                  onSend: () => sentCount++,
                                  onMic: () {},
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );

      final plusRect = tester.getRect(find.byKey(const ValueKey('plus_btn')));
      final pillRect =
          tester.getRect(find.byKey(const ValueKey('composer_pill')));
      final micRect =
          tester.getRect(find.byKey(const ValueKey('composer_mic')));

      // Exact concentric vertical alignment (< 0.5px tolerance) + 5px right inset
      expect(plusRect.height, closeTo(44.0, 0.5));
      expect(pillRect.height, closeTo(44.0, 1.0));
      expect(micRect.center.dy, closeTo(pillRect.center.dy, 0.5));
      expect(plusRect.center.dy, closeTo(pillRect.center.dy, 0.5));
      expect(pillRect.right - micRect.right, closeTo(5.0, 0.5));

      // Typing morphs Mic -> Send button smoothly while keeping exact center alignment
      await tester.enterText(find.byType(TextField), 'สวัสดีครับ');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));

      final sendRect =
          tester.getRect(find.byKey(const ValueKey('composer_send')));
      expect(sendRect.center.dy, closeTo(pillRect.center.dy, 0.5));
      expect(pillRect.right - sendRect.right, closeTo(5.0, 0.5));

      // Tapping Send fires callback and runs launch pulse cleanly
      await tester.tap(find.byKey(const ValueKey('composer_send')));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pumpAndSettle();
      expect(sentCount, 1);
    });

    testWidgets('DrimMessageEntrance animates newly sent and received bubbles and settles cleanly', (tester) async {
      var outDone = false;
      var inDone = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                DrimMessageEntrance(
                  key: const ValueKey('out_msg'),
                  animate: true,
                  isOutgoing: true,
                  onCompleted: () => outDone = true,
                  child: const SizedBox(width: 140, height: 40),
                ),
                DrimMessageEntrance(
                  key: const ValueKey('in_msg'),
                  animate: true,
                  isOutgoing: false,
                  onCompleted: () => inDone = true,
                  child: const SizedBox(width: 140, height: 40),
                ),
              ],
            ),
          ),
        ),
      );

      // Mid-animation: neither has completed yet
      await tester.pump(const Duration(milliseconds: 80));
      expect(outDone, isFalse);
      expect(inDone, isFalse);

      // Settled: both outgoing & incoming entrance callbacks fire and unwrap cleanly
      await tester.pumpAndSettle();
      expect(outDone, isTrue);
      expect(inDone, isTrue);
    });

    testWidgets('incoming avatar drops into place once, without being clipped', (tester) async {
      const avatar = ValueKey('avatar');
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: DrimMessageEntrance(
                animate: true,
                isOutgoing: false,
                child: DrimAvatarDrop(
                  animate: true,
                  child: SizedBox(key: avatar, width: 28, height: 28),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 60));
      final clip = tester.widget<ClipRect>(
        find.ancestor(of: find.byKey(avatar), matching: find.byType(ClipRect)).first,
      );
      expect(clip.clipBehavior, Clip.none);
      final early = tester.getCenter(find.byKey(avatar)).dy;

      // The entrance wrapper is gone by now; the drop must finish instead of restarting.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      final settled = tester.getCenter(find.byKey(avatar)).dy;
      expect(settled, greaterThan(early));
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.byKey(avatar)).dy, closeTo(settled, 0.5));
    });
  });
}
