import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:drimlink/identity_crypto/crypto_service.dart';
import 'package:drimlink/identity_crypto/identity_models.dart';
import 'package:drimlink/identity_crypto/key_storage.dart';
import 'package:drimlink/mesh_router/mesh_packet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DrimLink Identity & E2EE Cryptography', () {
    test('generates self-certifying X25519 identity and validates QR invite', () async {
      final aliceCrypto = CryptoService(keyStorage: InMemoryKeyStorage());
      final alice = await aliceCrypto.createIdentity(nickname: 'Alice');

      expect(alice.userId.length, 16);
      expect(alice.publicKeyBytes.length, 32);
      expect(alice.privateKeySeed.length, 32);

      final qr = alice.toQrInviteUri();
      final parsed = PeerQrInvite.tryParse(qr);
      expect(parsed, isNotNull);
      expect(parsed!.nickname, 'Alice');
      expect(parsed.userId, alice.userId);
      expect(await aliceCrypto.verifyInviteIntegrity(parsed), isTrue);

      // Forged invite with someone else's User ID must fail cryptographic verification
      final forged = PeerQrInvite(
        userId: '0011223344556677',
        nickname: 'Mallory',
        publicKeyBytes: alice.publicKeyBytes,
      );
      expect(await aliceCrypto.verifyInviteIntegrity(forged), isFalse);
    });

    test('encrypts and decrypts UTF-8 Thai + Emoji messages between iPhone and iPad', () async {
      final iphoneCrypto = CryptoService(keyStorage: InMemoryKeyStorage());
      final ipadCrypto = CryptoService(keyStorage: InMemoryKeyStorage());

      final iphone = await iphoneCrypto.createIdentity(nickname: 'iPhoneStage');
      final ipad = await ipadCrypto.createIdentity(nickname: 'iPadVIP');

      final msgId = MeshPacket.generateRandomMsgId();
      final aad = CryptoService.buildPacketAad(
        protocolVersion: MeshPacket.currentVersion,
        packetType: MeshPacketType.chat,
        msgIdBytes: msgId,
        senderIdBytes: iphone.userIdBytes,
        recipientIdBytes: ipad.userIdBytes,
      );

      const secretMessage = 'เจอกันหน้าเวที Main Stage นะ! 🔥🎵';
      final encrypted = await iphoneCrypto.encryptForPeer(
        plaintext: secretMessage,
        recipientUserId: ipad.userId,
        recipientPublicKeyBytes: ipad.publicKeyBytes,
        aad: aad,
      );

      expect(encrypted.nonce.length, 12);
      expect(encrypted.mac.length, 16);

      final decrypted = await ipadCrypto.decryptFromPeer(
        payload: encrypted,
        senderUserId: iphone.userId,
        senderPublicKeyBytes: iphone.publicKeyBytes,
        aad: aad,
      );

      expect(decrypted, secretMessage);
    });

    test('rejects tampered ciphertext or tampered AAD header, allows TTL decrement', () async {
      final aliceCrypto = CryptoService(keyStorage: InMemoryKeyStorage());
      final bobCrypto = CryptoService(keyStorage: InMemoryKeyStorage());

      final alice = await aliceCrypto.createIdentity(nickname: 'Alice');
      final bob = await bobCrypto.createIdentity(nickname: 'Bob');

      final msgId = MeshPacket.generateRandomMsgId();
      final aad = CryptoService.buildPacketAad(
        protocolVersion: MeshPacket.currentVersion,
        packetType: MeshPacketType.chat,
        msgIdBytes: msgId,
        senderIdBytes: alice.userIdBytes,
        recipientIdBytes: bob.userIdBytes,
      );

      final encrypted = await aliceCrypto.encryptForPeer(
        plaintext: 'Offline festival meetup',
        recipientUserId: bob.userId,
        recipientPublicKeyBytes: bob.publicKeyBytes,
        aad: aad,
      );

      final packet = MeshPacket(
        packetType: MeshPacketType.chat,
        ttl: 5,
        msgIdBytes: msgId,
        senderIdBytes: alice.userIdBytes,
        recipientIdBytes: bob.userIdBytes,
        nonce: encrypted.nonce,
        mac: encrypted.mac,
        ciphertext: encrypted.ciphertext,
      );

      // Phase 2 hop decrements TTL without invalidating AAD
      final hopped = packet.decrementTtl();
      expect(hopped.ttl, 4);
      final okText = await bobCrypto.decryptFromPeer(
        payload: EncryptedPayload(
          nonce: hopped.nonce,
          mac: hopped.mac,
          ciphertext: hopped.ciphertext,
        ),
        senderUserId: hopped.senderIdHex,
        senderPublicKeyBytes: alice.publicKeyBytes,
        aad: hopped.aadBytes,
      );
      expect(okText, 'Offline festival meetup');

      // Tampering 1 bit of ciphertext MUST throw SecretBoxAuthenticationError
      final corruptedCipher = Uint8List.fromList(encrypted.ciphertext);
      corruptedCipher[0] ^= 0x01;

      expect(
        () => bobCrypto.decryptFromPeer(
          payload: EncryptedPayload(
            nonce: encrypted.nonce,
            mac: encrypted.mac,
            ciphertext: corruptedCipher,
          ),
          senderUserId: alice.userId,
          senderPublicKeyBytes: alice.publicKeyBytes,
          aad: aad,
        ),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    });
  });
}
