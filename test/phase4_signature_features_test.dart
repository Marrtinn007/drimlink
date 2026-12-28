import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:drimlink/identity_crypto/backup_service.dart';
import 'package:drimlink/identity_crypto/crypto_service.dart';
import 'package:drimlink/identity_crypto/identity_models.dart';
import 'package:drimlink/identity_crypto/key_storage.dart';
import 'package:drimlink/mesh_router/mesh_router_service.dart';
import 'package:drimlink/ui_storage/controller/notification_policy.dart';
import 'package:drimlink/ui_storage/theme/drim_theme.dart';
import 'package:drimlink/ui_storage/widgets/drim_primitives.dart';

void main() {
  group('Phase 4 Offline Encrypted Backup & Identity Restore', () {
    test('encryptBackup / decryptBackup round-trips keys, peers, groups & Spark', () async {
      final cryptoA = CryptoService(keyStorage: InMemoryKeyStorage());
      final me = await cryptoA.createIdentity(nickname: 'Martin');

      final peerCrypto = CryptoService(keyStorage: InMemoryKeyStorage());
      final mint = await peerCrypto.createIdentity(nickname: 'Mint');
      final grp = cryptoA.generateGroupCredentials(
        groupName: 'Main Stage Squad',
        creatorId: me.userId,
      );

      final payload = DrimBackupPayload(
        identity: me,
        localAvatarBytes: Uint8List.fromList([1, 2, 3, 4, 5]),
        sparkBalance: 42,
        relayedCount: 19,
        finishId: DrimFinish.cyberViolet.id,
        qrStyleId: DrimQrStyle.auroraPrism.id,
        avatarFrameId: DrimAvatarFrame.voltHalo.id,
        unlockedItemIds: [
          DrimFinish.cyberViolet.shopKey,
          DrimQrStyle.auroraPrism.shopKey,
          DrimAvatarFrame.voltHalo.shopKey,
        ],
        peers: [
          DrimBackupPeer(
            userId: mint.userId,
            nickname: mint.nickname,
            publicKeyBytes: mint.publicKeyBytes,
            isMutual: true,
            isPinned: true,
            avatarFrameId: DrimAvatarFrame.cobaltPulse.id,
          ),
        ],
        groups: [
          DrimBackupGroup(
            groupId: grp.groupId,
            name: grp.groupName,
            secretKeyBytes: grp.secretKeyBytes,
            creatorId: grp.creatorId,
            isPinned: true,
          ),
        ],
      );

      final encoded = await DrimBackupService.encryptBackup(
        payload: payload,
        passphrase: 'festival-2026!',
      );
      expect(encoded.startsWith(DrimBackupService.prefix), isTrue);

      final decoded = await DrimBackupService.decryptBackup(
        encoded: encoded,
        passphrase: 'festival-2026!',
      );
      expect(decoded.identity.userId, me.userId);
      expect(decoded.identity.nickname, 'Martin');
      expect(decoded.sparkBalance, 42);
      expect(decoded.relayedCount, 19);
      expect(decoded.finishId, DrimFinish.cyberViolet.id);
      expect(decoded.qrStyleId, DrimQrStyle.auroraPrism.id);
      expect(decoded.avatarFrameId, DrimAvatarFrame.voltHalo.id);
      expect(decoded.peers.length, 1);
      expect(decoded.peers.first.isPinned, isTrue);
      expect(decoded.peers.first.avatarFrameId, DrimAvatarFrame.cobaltPulse.id);
      expect(decoded.groups.length, 1);
      expect(decoded.groups.first.name, 'Main Stage Squad');

      // Restoring into a fresh CryptoService verifies self-certifying userId & keys
      final cryptoB = CryptoService(keyStorage: InMemoryKeyStorage());
      await cryptoB.restoreIdentity(decoded.identity);
      expect(cryptoB.currentIdentity?.userId, me.userId);
      expect(cryptoB.currentIdentity?.publicKeyBytes, me.publicKeyBytes);

      // Wrong passphrase must fail AEAD authentication cleanly
      await expectLater(
        () => DrimBackupService.decryptBackup(
          encoded: encoded,
          passphrase: 'wrong-password',
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('Phase 4 Envelopes & Silent Notifications', () {
    test('RichPayloadEnvelope encodes/decodes reaction, groupRename, and avatarFrameId', () {
      const reactEnv = RichPayloadEnvelope(
        kind: RichMessageKind.reaction,
        text: '❤️',
        replyToMsgId: 'aa00112233445566',
        senderName: 'Martin',
      );
      final decodedReact =
          RichPayloadEnvelope.decodeFromPlaintext(reactEnv.encodeToPlaintext());
      expect(decodedReact.kind, RichMessageKind.reaction);
      expect(decodedReact.text, '❤️');
      expect(decodedReact.replyToMsgId, 'aa00112233445566');

      const profileEnv = RichPayloadEnvelope(
        kind: RichMessageKind.profile,
        senderName: 'Mint',
        avatarFrameId: 'volt_halo',
      );
      final decodedProf = RichPayloadEnvelope.decodeFromPlaintext(
        profileEnv.encodeToPlaintext(),
      );
      expect(decodedProf.kind, RichMessageKind.profile);
      expect(decodedProf.avatarFrameId, 'volt_halo');
    });

    test('NotificationDecisionEngine suppresses silent reaction and groupRename packets', () {
      for (final kind in const [
        RichMessageKind.reaction,
        RichMessageKind.groupRename,
      ]) {
        final res = NotificationDecisionEngine.evaluate(
          bleReceiveEnabled: true,
          isAppInForeground: false,
          activeConversationKey: null,
          incoming: IncomingDecryptedMessage(
            msgId: '1122334455667788',
            senderUserId: '8f2c1a9044b1e7c2',
            envelope: RichPayloadEnvelope(kind: kind, text: '❤️'),
            hopCount: 1,
            receivedAt: DateTime.now(),
          ),
          resolvedSenderName: 'Mint',
          isRelayedForStranger: false,
          isThai: true,
        );
        expect(res, isNull);
      }
    });
  });

  group('Phase 4 UI Primitives', () {
    testWidgets('DrimAvatar with Spark frame & DrimRadarBreathingRipple render cleanly', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: DrimTheme.build(DrimFinish.cyberViolet),
          home: Scaffold(
            body: Center(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  DrimRadarBreathingRipple(
                    size: 200,
                    accent: DrimFinish.cyberViolet.accent,
                    active: true,
                    reduceMotion: false,
                  ),
                  const DrimAvatar(
                    label: 'Martin',
                    size: 64,
                    showOnlineDot: true,
                    finish: DrimFinish.cyberViolet,
                    frame: DrimAvatarFrame.prismEdge,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byType(DrimAvatar), findsOneWidget);
      expect(find.byType(DrimRadarBreathingRipple), findsOneWidget);
    });
  });
}
