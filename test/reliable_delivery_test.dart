import 'dart:typed_data';

import 'package:drimlink/ble_transport/ble_transport_service.dart';
import 'package:drimlink/identity_crypto/crypto_service.dart';
import 'package:drimlink/identity_crypto/identity_models.dart';
import 'package:drimlink/identity_crypto/key_storage.dart';
import 'package:drimlink/mesh_router/data_mule_service.dart';
import 'package:drimlink/mesh_router/mesh_packet.dart';
import 'package:drimlink/mesh_router/mesh_router_service.dart';
import 'package:drimlink/ui_storage/storage/field_cipher.dart';
import 'package:flutter_test/flutter_test.dart';

Future<CryptoService> _person(String name) async {
  final crypto = CryptoService(keyStorage: InMemoryKeyStorage());
  await crypto.createIdentity(nickname: name);
  return crypto;
}

/// Records what would go over the radio. [failing] stands for a dropped connection.
class _FakeRadio extends BleTransportService {
  final List<Uint8List> sent = [];
  Set<String> near = {};
  bool failing = false;

  @override
  bool isUserNearby(String userId) => near.contains(userId.toLowerCase());

  @override
  bool get hasAnyNearbyPeers => near.isNotEmpty;

  @override
  Future<void> sendDirectPacket({
    required String targetUserId,
    required Uint8List packetBytes,
    bool urgent = false,
  }) async {
    if (failing) throw StateError('out of range');
    sent.add(packetBytes);
  }

  @override
  Future<int> broadcastPacket({
    required Uint8List packetBytes,
    Set<String> excludeUserIds = const {},
    bool urgent = false,
  }) async {
    if (failing || near.isEmpty) return 0;
    sent.add(packetBytes);
    return near.length;
  }
}

void main() {
  const groupId = '0102030405060708';
  final groupKey = Uint8List.fromList(List.filled(32, 7));
  const hello = RichPayloadEnvelope(
    kind: RichMessageKind.text,
    text: 'เจอกันหน้าเวที',
    senderName: 'Alice',
  );

  group('Rotating 1-to-1 keys', () {
    late CryptoService alice, bob;
    final aad = Uint8List(26);

    setUp(() async {
      alice = await _person('Alice');
      bob = await _person('Bob');
    });

    Future<String> openAtBob(EncryptedPayload sealed) => bob.decryptFromPeer(
          payload: sealed,
          senderUserId: alice.currentIdentity!.userId,
          senderPublicKeyBytes: alice.currentIdentity!.publicKeyBytes,
          aad: aad,
        );

    Future<EncryptedPayload> sealForBob(PeerPrekey? prekey) =>
        alice.encryptForPeer(
          plaintext: 'ลับ',
          recipientUserId: bob.currentIdentity!.userId,
          recipientPublicKeyBytes: bob.currentIdentity!.publicKeyBytes,
          aad: aad,
          prekey: prekey,
        );

    test('opens with the rotating key, and old versions without one still work',
        () async {
      expect(await openAtBob(await sealForBob(await bob.currentPrekey())), 'ลับ');
      expect(await openAtBob(await sealForBob(null)), 'ลับ');
    });

    test('cannot be opened once the key has expired and been erased', () async {
      final start = DateTime(2026, 12, 29);
      final first = await bob.currentPrekey(now: start);
      final sealed = await sealForBob(first);

      final next =
          await bob.currentPrekey(now: start.add(const Duration(days: 1)));
      expect(next.id, isNot(first.id));
      expect(await openAtBob(sealed), 'ลับ');

      await bob.currentPrekey(now: start.add(const Duration(days: 6)));
      expect(openAtBob(sealed), throwsA(isA<PrekeyMissingException>()));
    });
  });

  test('stored values open only with the right key and in the right place',
      () async {
    final cipher = FieldCipher(List.filled(32, 1));
    final text = await cipher.sealText('ลับ', 'm1.body');
    final photo = Uint8List.fromList(List.generate(900, (i) => i % 256));
    final sealedPhoto = await cipher.sealBlob(photo, 'm1.image_bytes');

    expect(text, isNot(contains('ลับ')));
    expect(await cipher.openText(text, 'm1.body'), 'ลับ');
    expect(await cipher.openBlob(sealedPhoto, 'm1.image_bytes'), photo);
    expect(await cipher.openText(text, 'm2.body'), '');
    final stranger = FieldCipher(List.filled(32, 2));
    expect(await stranger.openText(text, 'm1.body'), '');
    expect(await stranger.openBlob(sealedPhoto, 'm1.image_bytes'), isNull);
    // Stored by a version without encryption.
    expect(await cipher.openText('เก่า', 'm1.body'), 'เก่า');
    expect(await cipher.openBlob(photo, 'm1.image_bytes'), photo);
  });

  group('Group sender signatures', () {
    test('accepts the real sender and rejects changes and other senders',
        () async {
      final alice = await _person('Alice');
      final aliceId = alice.currentIdentity!.userId;
      const msgId = 'aabbccddeeff0011';
      final body = hello.encodeToPlaintext(forceJson: true);
      final signed = await alice.signGroupPayload(
        jsonBody: body,
        groupId: groupId,
        msgIdHex: msgId,
      );

      Future<Uint8List?> check(String payload, String sender) =>
          alice.verifyGroupPayload(
            payload: payload,
            groupId: groupId,
            msgIdHex: msgId,
            senderUserId: sender,
          );

      expect(await check(signed, aliceId), await alice.signingPublicKey());
      expect(await check(body, aliceId), isNull);
      expect(RichPayloadEnvelope.decodeFromPlaintext(signed).text, hello.text);
      expect(
        check(signed.replaceFirst('หน้าเวที', 'หลังเวที'), aliceId),
        throwsFormatException,
      );
      expect(check(signed, 'ffffffffffffffff'), throwsFormatException);
    });
  });

  group('Router', () {
    late CryptoService alice, bob;
    late _FakeRadio bobRadio;
    late DataMuleService bobMule;

    MeshRouterService routerFor(
      CryptoService crypto,
      _FakeRadio radio, {
      DataMuleService? mule,
      CryptoService? friend,
      CryptoService? member,
      GroupSignerCheck? signerCheck,
    }) {
      Uint8List? keyOf(CryptoService? c, String uid) =>
          c?.currentIdentity!.userId == uid
              ? c!.currentIdentity!.publicKeyBytes
              : null;
      return MeshRouterService(
        crypto: crypto,
        transport: radio,
        peerKeyLookup: (uid) async => keyOf(friend, uid),
        memberKeyLookup: (uid) async => keyOf(member, uid),
        groupKeyLookup: (_) async => groupKey,
        groupSignerCheck: signerCheck,
        dataMule: mule,
        enableCollisionJitter: false,
      );
    }

    setUp(() async {
      alice = await _person('Alice');
      bob = await _person('Bob');
      bobRadio = _FakeRadio();
      bobMule = DataMuleService(storage: InMemoryCustodyStorage());
    });

    Future<MeshPacket> aliceToBob(RichPayloadEnvelope env) =>
        routerFor(alice, _FakeRadio()).buildDirectMeshPacket(
          recipientUserId: bob.currentIdentity!.userId,
          recipientPublicKeyBytes: bob.currentIdentity!.publicKeyBytes,
          envelope: env,
        );

    test('a receipt for someone out of range is kept to be carried back',
        () async {
      final router = routerFor(bob, bobRadio, mule: bobMule, friend: alice);
      await router.ingestExternalPacket((await aliceToBob(hello)).encode());

      final carried = await bobMule.getAllPackets();
      expect(carried.single.packetType, MeshPacketType.deliveryAck);
      expect(carried.single.recipientId, alice.currentIdentity!.userId);
    });

    test('junk under a real message id does not hide the real message',
        () async {
      final router = routerFor(bob, bobRadio, friend: alice);
      final received = <IncomingDecryptedMessage>[];
      router.incomingMessages.listen(received.add);

      final real = await aliceToBob(hello);
      final junk = real.encode();
      junk[junk.length - 1] ^= 0xFF;
      await router.ingestExternalPacket(junk);
      await router.ingestExternalPacket(real.encode());
      await Future<void>.delayed(Duration.zero);

      expect(received.single.envelope.text, hello.text);
    });

    test('a group member who is not a friend can only hand over a group key',
        () async {
      final router = routerFor(bob, bobRadio, member: alice);
      final received = <IncomingDecryptedMessage>[];
      router.incomingMessages.listen(received.add);

      await router.ingestExternalPacket((await aliceToBob(hello)).encode());
      await router.ingestExternalPacket(
        (await aliceToBob(const RichPayloadEnvelope(
          kind: RichMessageKind.profile,
          control: {'rk': <String, dynamic>{}},
        )))
            .encode(),
      );
      await Future<void>.delayed(Duration.zero);

      expect(received.single.envelope.control, contains('rk'));
    });

    test('drops a group message the signer check refuses', () async {
      Uint8List? seenSigner;
      final router = routerFor(
        bob,
        bobRadio,
        signerCheck: (_, __, signer) async {
          seenSigner = signer;
          return false;
        },
      );
      var received = 0;
      router.incomingMessages.listen((_) => received++);
      final packet =
          await routerFor(alice, _FakeRadio()).buildGroupMeshPacket(
        groupId: groupId,
        groupSecretKeyBytes: groupKey,
        envelope: hello,
      );
      await router.ingestExternalPacket(packet.encode());
      await Future<void>.delayed(Duration.zero);

      expect(seenSigner, await alice.signingPublicKey());
      expect(received, 0);
    });
  });
}
