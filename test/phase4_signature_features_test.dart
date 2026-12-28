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
import 'package:drimlink/ui_storage/widgets/drim_chat_cosmetics.dart';
import 'package:drimlink/ui_storage/widgets/drim_launch_intro.dart';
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

    testWidgets('DrimLaunchIntroOverlay plays Netflix-style intro and invokes onFinished', (
      tester,
    ) async {
      var finished = false;
      await tester.pumpWidget(
        MaterialApp(
          home: DrimLaunchIntroOverlay(
            accent: DrimFinish.voltField.accent,
            reduceMotion: false,
            onFinished: () => finished = true,
          ),
        ),
      );
      expect(find.text('DRIMLINK'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 800));
      expect(finished, isFalse);
      await tester.pumpAndSettle();
      expect(finished, isTrue);
    });

    testWidgets('All 12 Avatar Frames, 8 Bubble Styles, and 8 Wallpapers render with zero errors', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: DrimTheme.build(DrimFinish.voltField),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  Wrap(
                    spacing: 16,
                    runSpacing: 16,
                    children: [
                      for (final frame in DrimAvatarFrame.values)
                        DrimAvatar(
                          label: 'M',
                          size: 54,
                          showOnlineDot: true,
                          finish: DrimFinish.voltField,
                          frame: frame,
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final bubble in DrimBubbleStyle.values)
                        DrimBubbleDecorator(
                          style: bubble,
                          finish: DrimFinish.voltField,
                          borderRadius: BorderRadius.circular(20),
                          maxWidth: 180,
                          builder: (c) => Text(
                            bubble.label,
                            style: TextStyle(color: c),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  for (final wall in DrimChatWallpaper.values)
                    SizedBox(
                      width: 140,
                      height: 80,
                      child: DrimChatWallpaperBackdrop(
                        wallpaper: wall,
                        accent: DrimFinish.voltField.accent,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 180));
      expect(find.byType(DrimAvatar), findsNWidgets(DrimAvatarFrame.values.length));
      expect(
        find.byType(DrimBubbleDecorator),
        findsNWidgets(DrimBubbleStyle.values.length),
      );
      expect(
        find.byType(DrimChatWallpaperBackdrop),
        findsNWidgets(DrimChatWallpaper.values.length),
      );
    });
  });
}
