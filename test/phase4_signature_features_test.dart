import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:drimlink/identity_crypto/backup_service.dart';
import 'package:drimlink/identity_crypto/crypto_service.dart';
import 'package:drimlink/identity_crypto/identity_models.dart';
import 'package:drimlink/identity_crypto/key_storage.dart';
import 'package:drimlink/mesh_router/dedup_cache.dart';
import 'package:drimlink/mesh_router/mesh_router_service.dart';
import 'package:drimlink/ui_storage/controller/drim_controller.dart';
import 'package:drimlink/ui_storage/controller/notification_policy.dart';
import 'package:drimlink/ui_storage/screens/onboarding_screen.dart';
import 'package:drimlink/ui_storage/screens/permissions_setup_screen.dart';
import 'package:drimlink/ui_storage/theme/drim_theme.dart';
import 'package:drimlink/ui_storage/widgets/drim_chat_cosmetics.dart';
import 'package:drimlink/ui_storage/widgets/drim_launch_intro.dart';
import 'package:drimlink/ui_storage/widgets/drim_primitives.dart';
import 'package:drimlink/ui_storage/widgets/drim_theme_atmosphere.dart';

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

    testWidgets(
      'All 10 Living Themes, 12 Avatar Frames, 9 One-Piece Bubbles & 8 Wallpapers render with zero errors',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: DrimTheme.build(DrimFinish.winterSnow),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    // All 10 Living App Themes (incl. Winter Snow & New Year Eve)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final theme in DrimFinish.values)
                          SizedBox(
                            width: 90,
                            height: 60,
                            child: DrimThemeAtmosphere(
                              finish: theme,
                              compact: true,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // All 12 3D & Halo Avatar Frames
                    Wrap(
                      spacing: 16,
                      runSpacing: 16,
                      children: [
                        for (final frame in DrimAvatarFrame.values)
                          DrimAvatar(
                            label: 'M',
                            size: 54,
                            showOnlineDot: true,
                            finish: DrimFinish.winterSnow,
                            frame: frame,
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // All 9 One-Piece 9-Slice Bubbles (both tiny 1-word & long text!)
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final bubble in DrimBubbleStyle.values) ...[
                          DrimBubbleDecorator(
                            style: bubble,
                            finish: DrimFinish.winterSnow,
                            borderRadius: BorderRadius.circular(20),
                            maxWidth: 180,
                            builder: (c) => Text(
                              'Hi',
                              style: TextStyle(color: c),
                            ),
                          ),
                          DrimBubbleDecorator(
                            style: bubble,
                            finish: DrimFinish.newYearEve,
                            borderRadius: BorderRadius.circular(20),
                            maxWidth: 220,
                            builder: (c) => Text(
                              '${bubble.label} offline Bluetooth mesh message!',
                              style: TextStyle(color: c),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 16),
                    // All 8 Illustrated Wallpapers + Blur + Dim
                    for (final wall in DrimChatWallpaper.values)
                      SizedBox(
                        width: 140,
                        height: 80,
                        child: DrimChatWallpaperBackdrop(
                          wallpaper: wall,
                          accent: DrimFinish.winterSnow.accent,
                          blurEnabled: wall == DrimChatWallpaper.winterSnow,
                          dimLevel: wall == DrimChatWallpaper.newYearEve ? 0.25 : 0.0,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 180));
        expect(
          find.byType(DrimThemeAtmosphere),
          findsNWidgets(DrimFinish.values.length),
        );
        expect(find.byType(DrimAvatar), findsNWidgets(DrimAvatarFrame.values.length));
        expect(
          find.byType(DrimBubbleDecorator),
          findsNWidgets(DrimBubbleStyle.values.length * 2),
        );
        expect(
          find.byType(DrimChatWallpaperBackdrop),
          findsNWidgets(DrimChatWallpaper.values.length),
        );
      },
    );
  });

  group('v0.6.1 Lightweight BLE Bubble Sync & Per-Chat Appearance', () {
    test('RichPayloadEnvelope omits bubbleStyleId for classic (0 extra bytes) and encodes tiny ID only (< 25B)', () {
      const plainEnv = RichPayloadEnvelope(
        kind: RichMessageKind.text,
        text: 'Hello mesh',
        senderName: 'Martin',
        bubbleStyleId: 'classic',
      );
      final styledEnv = RichPayloadEnvelope(
        kind: RichMessageKind.text,
        text: 'Hello mesh',
        senderName: 'Martin',
        bubbleStyleId: DrimBubbleStyle.frostGlacier.id,
      );

      final classicWire = plainEnv.encodeToPlaintext();
      final styledWire = styledEnv.encodeToPlaintext();

      final decodedClassic = RichPayloadEnvelope.decodeFromPlaintext(classicWire);
      final decodedStyled = RichPayloadEnvelope.decodeFromPlaintext(styledWire);

      expect(decodedClassic.bubbleStyleId, isNull);
      expect(decodedStyled.bubbleStyleId, equals(DrimBubbleStyle.frostGlacier.id));
      expect(decodedStyled.text, equals('Hello mesh'));

      // Proof: zero image pixels sent over BLE — overhead is just ,"bs":"winter_frost" (~20 bytes).
      final overheadBytes = styledWire.length - classicWire.length;
      expect(overheadBytes, greaterThan(0));
      expect(overheadBytes, lessThanOrEqualTo(24));
    });

    test('ChatAppearance JSON round-trip preserves independent per-chat theme, wallpaper & bubble', () {
      const appearance = ChatAppearance(
        finish: DrimFinish.newYearEve,
        wallpaper: DrimChatWallpaper.newYearEve,
        bubbleStyle: DrimBubbleStyle.sakuraSilk,
        wallpaperBlur: true,
        wallpaperDim: 0.25,
      );
      final restored = ChatAppearance.fromJson(appearance.toJson());
      expect(restored.finish, equals(DrimFinish.newYearEve));
      expect(restored.wallpaper, equals(DrimChatWallpaper.newYearEve));
      expect(restored.bubbleStyle, equals(DrimBubbleStyle.sakuraSilk));
      expect(restored.wallpaperBlur, isTrue);
      expect(restored.wallpaperDim, closeTo(0.25, 0.001));
    });

    test('Shared chat theme converges for everyone while bubbles stay personal', () {
      Map<String, dynamic> overWire(ChatAppearance a) =>
          RichPayloadEnvelope.decodeFromPlaintext(
            RichPayloadEnvelope(
              kind: RichMessageKind.profile,
              chatTheme: a.toShared(),
            ).encodeToPlaintext(),
          ).chatTheme!;

      const mint = ChatAppearance(
        finish: DrimFinish.newYearEve,
        wallpaper: DrimChatWallpaper.newYearEve,
        bubbleStyle: DrimBubbleStyle.sakuraSilk,
        wallpaperBlur: true,
        wallpaperDim: 0.25,
        rev: 3,
      );
      const ken = ChatAppearance(bubbleStyle: DrimBubbleStyle.cyberVisor, rev: 2);

      expect(ChatAppearance.compareShared(overWire(mint), ken.toShared()), 1);
      expect(ChatAppearance.compareShared(overWire(ken), mint.toShared()), -1);

      final kenAfter = ken.adoptShared(overWire(mint));
      expect(kenAfter.finish, DrimFinish.newYearEve);
      expect(kenAfter.wallpaper, DrimChatWallpaper.newYearEve);
      expect(kenAfter.wallpaperBlur, isTrue);
      expect(kenAfter.wallpaperDim, closeTo(0.25, 0.001));
      expect(kenAfter.bubbleStyle, DrimBubbleStyle.cyberVisor);
      expect(ChatAppearance.compareShared(overWire(mint), kenAfter.toShared()), 0);

      // Both changed it while out of range: each side picks the same winner.
      final tie = ken.copyWith(rev: 3);
      final a = ChatAppearance.compareShared(overWire(mint), tie.toShared());
      final b = ChatAppearance.compareShared(overWire(tie), mint.toShared());
      expect(a, isNot(0));
      expect(a.sign, -b.sign);

      // Malformed input never wins or throws.
      expect(
        ChatAppearance.compareShared({'r': 'x', 'f': 7}, mint.toShared()),
        -1,
      );
      expect(mint.adoptShared({'r': -1, 'f': 7, 'dm': 'x'}).wallpaperDim, 0.0);
    });

    test('Per-message bubbleStyleId stays immutable when sender switches to a new bubble style later', () {
      // Simulate a friend sending 3 messages while changing bubble styles over time:
      // #1 Default -> #2 Cyber Visor -> #3 Sakura Silk
      final wire1 = const RichPayloadEnvelope(
        kind: RichMessageKind.text,
        text: 'msg 1',
        bubbleStyleId: 'classic',
      ).encodeToPlaintext();
      final wire2 = RichPayloadEnvelope(
        kind: RichMessageKind.text,
        text: 'msg 2',
        bubbleStyleId: DrimBubbleStyle.cyberVisor.id,
      ).encodeToPlaintext();
      final wire3 = RichPayloadEnvelope(
        kind: RichMessageKind.text,
        text: 'msg 3',
        bubbleStyleId: DrimBubbleStyle.sakuraSilk.id,
      ).encodeToPlaintext();

      final env1 = RichPayloadEnvelope.decodeFromPlaintext(wire1);
      final env2 = RichPayloadEnvelope.decodeFromPlaintext(wire2);
      final env3 = RichPayloadEnvelope.decodeFromPlaintext(wire3);

      // Each message resolves strictly from its own stamped ID — never overwritten by newer styles!
      expect(DrimBubbleStyle.fromId(env1.bubbleStyleId), equals(DrimBubbleStyle.matteClassic));
      expect(DrimBubbleStyle.fromId(env2.bubbleStyleId), equals(DrimBubbleStyle.cyberVisor));
      expect(DrimBubbleStyle.fromId(env3.bubbleStyleId), equals(DrimBubbleStyle.sakuraSilk));
    });

    test('Personal Spark Shop wallpaper (rev 0) never overwrites a friend shared room theme', () {
      const personalDefault = ChatAppearance(
        wallpaper: DrimChatWallpaper.winterSnow,
        bubbleStyle: DrimBubbleStyle.frostGlacier,
        wallpaperBlur: true,
        wallpaperDim: 0.25,
        rev: 0,
      );
      const friendShared = ChatAppearance(
        finish: DrimFinish.newYearEve,
        wallpaper: DrimChatWallpaper.newYearEve,
        rev: 1,
      );
      expect(personalDefault.toShared()['r'], 0);
      expect(personalDefault.toShared()['w'], 'oled_void');
      expect(
        ChatAppearance.compareShared(
          friendShared.toShared(),
          personalDefault.toShared(),
        ),
        1,
      );
    });

    test('Backup round-trips group keyEpoch, creatorSignKey, wallpaper, bubble & chatStyles', () async {
      final crypto = CryptoService(keyStorage: InMemoryKeyStorage());
      final me = await crypto.createIdentity(nickname: 'Martin');
      final signPub = await crypto.signingPublicKey();
      final grp = crypto.generateGroupCredentials(
        groupName: 'VIP Stage',
        creatorId: me.userId,
      );

      final payload = DrimBackupPayload(
        identity: me,
        sparkBalance: 88,
        relayedCount: 12,
        finishId: DrimFinish.voltField.id,
        qrStyleId: DrimQrStyle.newYearQr.id,
        avatarFrameId: DrimAvatarFrame.goldCrown.id,
        bubbleStyleId: DrimBubbleStyle.frostGlacier.id,
        wallpaperId: DrimChatWallpaper.winterSnow.id,
        wallpaperBlur: true,
        wallpaperDim: 0.35,
        statusText: 'Front row',
        chatStyles: {
          'g:${grp.groupId}': {
            'f': DrimFinish.newYearEve.id,
            'w': DrimChatWallpaper.newYearEve.id,
            'b': DrimBubbleStyle.midnightSpark.id,
            'r': 2,
            'me': true,
            'cw': '/local/device/only.jpg',
          },
        },
        unlockedItemIds: [DrimChatWallpaper.winterSnow.shopKey],
        peers: const [],
        groups: [
          DrimBackupGroup(
            groupId: grp.groupId,
            name: grp.groupName,
            secretKeyBytes: grp.secretKeyBytes,
            creatorId: me.userId,
            creatorSignKey: signPub,
            keyEpoch: 1700000005,
            isPinned: true,
          ),
        ],
      );

      final encrypted = await DrimBackupService.encryptBackup(
        payload: payload,
        passphrase: 'stage-passphrase',
      );
      final restored = await DrimBackupService.decryptBackup(
        encoded: encrypted,
        passphrase: 'stage-passphrase',
      );

      expect(restored.bubbleStyleId, DrimBubbleStyle.frostGlacier.id);
      expect(restored.wallpaperId, DrimChatWallpaper.winterSnow.id);
      expect(restored.wallpaperBlur, isTrue);
      expect(restored.wallpaperDim, closeTo(0.35, 0.001));
      expect(restored.statusText, 'Front row');
      expect(restored.groups.single.keyEpoch, 1700000005);
      expect(restored.groups.single.creatorSignKey, signPub);
      // Device-local file paths ('cw') are stripped safely on restore
      expect(restored.chatStyles['g:${grp.groupId}']?.containsKey('cw'), isFalse);
    });

    test('SeenMessageCache.clear resets deduplication state cleanly', () {
      final cache = SeenMessageCache();
      expect(cache.markIfNew('aabbccddeeff0011'), isTrue);
      expect(cache.contains('aabbccddeeff0011'), isTrue);
      cache.clear();
      expect(cache.contains('aabbccddeeff0011'), isFalse);
      expect(cache.markIfNew('aabbccddeeff0011'), isTrue);
    });

    testWidgets('Onboarding offers Restore from backup and Permissions never traps user', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final ctrl = DrimController(
        cryptoService: CryptoService(keyStorage: InMemoryKeyStorage()),
      );
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        MaterialApp(home: OnboardingScreen(controller: ctrl)),
      );
      expect(find.text('Restore from backup'), findsOneWidget);
      await tester.ensureVisible(find.text('Restore from backup'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore from backup'));
      await tester.pumpAndSettle();
      expect(find.text('Restore backup'), findsOneWidget);
      Navigator.of(tester.element(find.text('Restore backup'))).pop();
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        MaterialApp(
          home: PermissionsSetupScreen(
            controller: ctrl,
            initialPreviewStates: const {
              'bluetooth': 'notDetermined',
              'notifications': 'notDetermined',
              'photos': 'denied',
              'camera': 'notDetermined',
              'microphone': 'notDetermined',
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Skip for now'), findsOneWidget);
    });
  });
}
