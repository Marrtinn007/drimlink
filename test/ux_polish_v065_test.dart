import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:drimlink/ui_storage/controller/drim_controller.dart';
import 'package:drimlink/ui_storage/l10n/drim_l10n.dart';
import 'package:drimlink/ui_storage/screens/chat_screen.dart';
import 'package:drimlink/ui_storage/screens/spark_shop_screen.dart';
import 'package:drimlink/ui_storage/storage/models.dart';
import 'package:drimlink/ui_storage/theme/drim_theme.dart';
import 'package:drimlink/ui_storage/widgets/chat_theme_sheet.dart';
import 'package:drimlink/ui_storage/widgets/drim_chat_cosmetics.dart';
import 'package:drimlink/ui_storage/widgets/drim_chat_route.dart';
import 'package:drimlink/ui_storage/widgets/drim_primitives.dart';
import 'package:drimlink/ui_storage/widgets/notification_avatar_renderer.dart';
import 'package:drimlink/ui_storage/widgets/spark_confirm_dialog.dart';

ChatMessage _msg({
  required String id,
  required bool isOutgoing,
  required ChatMessageStatus status,
  required DateTime createdAt,
  bool isGroup = false,
}) {
  return ChatMessage(
    msgId: id,
    conversationId: 'peer_1',
    isGroup: isGroup,
    isOutgoing: isOutgoing,
    body: id,
    createdAt: createdAt,
    status: status,
  );
}

void main() {
  group('DrimChatPageRoute live swipe-back', () {
    testWidgets(
      'keeps previous route rendered underneath during drag and pops/cancels cleanly',
      (tester) async {
        DrimChatPageRoute<void>? pushedRoute;
        final navKey = GlobalKey<NavigatorState>();

        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: navKey,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('HOME_UNDERNEATH'),
                      TextButton(
                        onPressed: () {
                          pushedRoute = DrimChatPageRoute<void>(
                            builder: (_) => const Scaffold(
                              body: Center(child: Text('CHAT_TOP')),
                            ),
                          );
                          Navigator.of(ctx).push(pushedRoute!);
                        },
                        child: const Text('OPEN_CHAT'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OPEN_CHAT'));
        await tester.pumpAndSettle();
        expect(find.text('CHAT_TOP'), findsOneWidget);
        expect(pushedRoute, isNotNull);

        // Start interactive pop and drag 120px of a 400px viewport.
        expect(pushedRoute!.startInteractivePop(), isTrue);
        pushedRoute!.updateInteractivePopOffset(120, 400);
        await tester.pump();

        // Both Home underneath and Chat on top are live in the tree during drag.
        expect(find.text('HOME_UNDERNEATH'), findsOneWidget);
        expect(find.text('CHAT_TOP'), findsOneWidget);
        expect(navKey.currentState!.userGestureInProgress, isTrue);

        // Cancel drag -> snaps back cleanly without popping.
        pushedRoute!.cancelInteractivePop();
        await tester.pumpAndSettle();
        expect(find.text('CHAT_TOP'), findsOneWidget);
        expect(navKey.currentState!.userGestureInProgress, isFalse);

        // Drag past threshold -> pops cleanly to Home underneath.
        expect(pushedRoute!.startInteractivePop(), isTrue);
        pushedRoute!.updateInteractivePopOffset(180, 400);
        await tester.pump();
        expect(
          pushedRoute!.endInteractivePop(
            velocityPxPerSec: 400,
            viewportWidth: 400,
          ),
          isTrue,
        );
        await tester.pumpAndSettle();
        expect(find.text('HOME_UNDERNEATH'), findsOneWidget);
        expect(find.text('CHAT_TOP'), findsNothing);
        expect(navKey.currentState!.userGestureInProgress, isFalse);
      },
    );
  });

  group('DrimMessageOrdering queue sorting', () {
    final t0 = DateTime(2027, 1, 1, 12, 0, 0);

    test('places queued/sending/failed outgoing messages after newer incoming replies', () {
      final sorted = DrimMessageOrdering.sortConversationMessages([
        _msg(
          id: 'out_queued',
          isOutgoing: true,
          status: ChatMessageStatus.queued,
          createdAt: t0,
        ),
        _msg(
          id: 'in_delivered',
          isOutgoing: false,
          status: ChatMessageStatus.delivered,
          createdAt: t0.add(const Duration(seconds: 30)),
        ),
        _msg(
          id: 'out_sending',
          isOutgoing: true,
          status: ChatMessageStatus.sending,
          createdAt: t0.add(const Duration(seconds: 5)),
        ),
      ]);

      expect(
        sorted.map((m) => m.msgId).toList(),
        ['in_delivered', 'out_queued', 'out_sending'],
      );
    });

    test('keeps recent unacked 1-to-1 sent message queued at bottom, but not stale ones', () {
      final sorted = DrimMessageOrdering.sortConversationMessages([
        _msg(
          id: 'stale_sent',
          isOutgoing: true,
          status: ChatMessageStatus.sent,
          createdAt: t0.subtract(const Duration(hours: 2)),
        ),
        _msg(
          id: 'recent_sent',
          isOutgoing: true,
          status: ChatMessageStatus.sent,
          createdAt: t0,
        ),
        _msg(
          id: 'friend_reply',
          isOutgoing: false,
          status: ChatMessageStatus.delivered,
          createdAt: t0.add(const Duration(minutes: 1)),
        ),
      ]);

      expect(
        sorted.map((m) => m.msgId).toList(),
        ['stale_sent', 'friend_reply', 'recent_sent'],
      );
    });
  });

  group('DrimAvatarDrop smooth glide', () {
    testWidgets('continues smoothly even if parent flips animate=false mid-flight', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: DrimAvatarDrop(
              animate: true,
              child: SizedBox(key: Key('avatar'), width: 28, height: 28),
            ),
          ),
        ),
      );

      // Advance halfway (~140ms of 280ms).
      await tester.pump(const Duration(milliseconds: 140));
      final midOffset = tester.getTopLeft(find.byKey(const Key('avatar'))).dy;
      expect(midOffset, lessThan(0.0));

      // Parent flips animate=false (like DrimMessageEntrance finishing).
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: DrimAvatarDrop(
              animate: false,
              child: SizedBox(key: Key('avatar'), width: 28, height: 28),
            ),
          ),
        ),
      );

      // Must NOT snap abruptly to 0 on that exact frame!
      final afterFlip = tester.getTopLeft(find.byKey(const Key('avatar'))).dy;
      expect(afterFlip, lessThan(0.0));

      // Finishes cleanly at 0.0.
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byKey(const Key('avatar'))).dy, 0.0);
    });
  });

  group('Face ID grace period policy', () {
    final now = DateTime(2027, 1, 1, 12, 10, 0);

    test('skips re-lock during brief background switch and locks after grace period', () {
      expect(
        DrimController.shouldRelockBiometricsOnResume(
          enabled: true,
          isOnboarded: true,
          backgroundedAt: now.subtract(const Duration(seconds: 25)),
          timeoutSeconds: 300,
          now: now,
        ),
        isFalse,
      );

      expect(
        DrimController.shouldRelockBiometricsOnResume(
          enabled: true,
          isOnboarded: true,
          backgroundedAt: now.subtract(const Duration(seconds: 305)),
          timeoutSeconds: 300,
          now: now,
        ),
        isTrue,
      );

      // 0 = app launch only (never re-lock on resume)
      expect(
        DrimController.shouldRelockBiometricsOnResume(
          enabled: true,
          isOnboarded: true,
          backgroundedAt: now.subtract(const Duration(hours: 3)),
          timeoutSeconds: 0,
          now: now,
        ),
        isFalse,
      );
    });
  });

  group('Spark unlock confirmation dialog', () {
    testWidgets('asks for confirmation and respects cancel vs confirm', (tester) async {
      bool? lastResult;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('th'),
          supportedLocales: const [Locale('en'), Locale('th')],
          localizationsDelegates: const [
            DrimL10n.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () async {
                  lastResult = await showSparkUnlockConfirmDialog(
                    ctx,
                    itemLabel: 'Volt Ring',
                    cost: 20,
                    currentBalance: 50,
                    finish: DrimFinish.voltField,
                    l10n: DrimL10n.of(ctx),
                  );
                },
                child: const Text('TRIGGER'),
              ),
            ),
          ),
        ),
      );

      // Tap trigger -> dialog appears -> Cancel returns false.
      await tester.tap(find.text('TRIGGER'));
      await tester.pumpAndSettle();
      expect(find.text('ยืนยันการแลก Spark'), findsOneWidget);
      expect(find.textContaining('30 Spark'), findsOneWidget);
      await tester.tap(find.text('ยกเลิก'));
      await tester.pumpAndSettle();
      expect(lastResult, isFalse);

      // Tap trigger -> Confirm returns true.
      await tester.tap(find.text('TRIGGER'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ยืนยันแลก (20 ⚡)'));
      await tester.pumpAndSettle();
      expect(lastResult, isTrue);
    });
  });

  group('2-Zone Cosmetics architecture (Me vs This Chat)', () {
    testWidgets('SparkShopScreen shows all 5 categories with clear Me vs Chat room zone hints', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final ctrl = DrimController();
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('th'),
          supportedLocales: const [Locale('en'), Locale('th')],
          localizationsDelegates: const [
            DrimL10n.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: SparkShopScreen(controller: ctrl, initialCategory: 0),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      // Personal zone (Frames)
      expect(find.text('ตัวคุณ'), findsOneWidget);
      expect(find.text('กรอบโปรไฟล์'), findsOneWidget);
      expect(find.text('กรอบข้อความ'), findsOneWidget);
      expect(find.text('การ์ด QR'), findsOneWidget);

      // Switch to Themes tab -> Room zone badge + Use in chat chip
      await tester.drag(find.byType(ListView).first, const Offset(-200, 0));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('ธีมแชท'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('ห้องแชท'), findsOneWidget);
      expect(find.text('ใช้ในแชท'), findsWidgets);
    });

    testWidgets('ChatThemeSheet shows only 2 room tabs (Theme & Wallpaper, no duplicate Bubble tab)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final ctrl = DrimController();
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('th'),
          supportedLocales: const [Locale('en'), Locale('th')],
          localizationsDelegates: const [
            DrimL10n.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => showChatThemeSheet(
                  ctx,
                  controller: ctrl,
                  conversationId: 'peer_1',
                  isGroup: false,
                  chatTitle: 'Mint',
                ),
                child: const Text('OPEN_SHEET'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OPEN_SHEET'));
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('ธีมแชท'), findsOneWidget);
      expect(find.text('พื้นหลัง'), findsOneWidget);
      expect(find.text('กรอบข้อความ'), findsNothing);
    });
  });

  group('v0.7.0 Studio Art Pack & Rich Notification Avatar', () {
    testWidgets('Multi-piece animated frames and stretchy 9-slice mascot bubbles render cleanly', (
      tester,
    ) async {
      final multiPieceFrames =
          DrimAvatarFrame.values.where((f) => f.pieces.isNotEmpty).toList();
      expect(multiPieceFrames.length, greaterThanOrEqualTo(17));

      final illustratedWallpapers =
          DrimChatWallpaper.values.where((w) => w.assetPath != null).toList();
      expect(illustratedWallpapers.length, greaterThanOrEqualTo(24));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  Wrap(
                    spacing: 24,
                    runSpacing: 24,
                    children: [
                      for (final frame in multiPieceFrames)
                        DrimAvatar(
                          label: 'Daly',
                          size: 56,
                          finish: DrimFinish.bioluminescentTide,
                          frame: frame,
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // Test both tiny 1-word AND tall multi-line stretch on all 19 studio 9-slice bubbles
                  for (final style in [
                    DrimBubbleStyle.shibaToast,
                    DrimBubbleStyle.axolotlBlush,
                    DrimBubbleStyle.redPandaNap,
                    DrimBubbleStyle.bobaGhost,
                    DrimBubbleStyle.spaceWhale,
                    DrimBubbleStyle.matchaBear,
                    DrimBubbleStyle.retroCassette,
                    DrimBubbleStyle.origamiCrane,
                    DrimBubbleStyle.crystalPrism,
                    DrimBubbleStyle.capybaraOnsen,
                    DrimBubbleStyle.gameboyPocket,
                    DrimBubbleStyle.nekoRamen,
                    DrimBubbleStyle.vinylRecord,
                    DrimBubbleStyle.stainedGlass,
                    DrimBubbleStyle.sakuraBento,
                    DrimBubbleStyle.cyberTicket,
                    DrimBubbleStyle.polaroidFilm,
                    DrimBubbleStyle.koiPond,
                    DrimBubbleStyle.croissantCafe,
                  ]) ...[
                    DrimBubbleDecorator(
                      style: style,
                      finish: DrimFinish.voltField,
                      borderRadius: BorderRadius.circular(18),
                      maxWidth: 260,
                      reduceMotion: false,
                      builder: (c) => Text('555', style: TextStyle(color: c)),
                    ),
                    DrimBubbleDecorator(
                      style: style,
                      finish: DrimFinish.voltField,
                      borderRadius: BorderRadius.circular(18),
                      maxWidth: 260,
                      reduceMotion: false,
                      builder: (c) => Text(
                        'ข้อความยาวหลายบรรทัดเพื่อทดสอบการยืดทั้งแนวนอนและแนวตั้งแบบไม่แตกและไม่เบี้ยวเลยครับ',
                        style: TextStyle(color: c),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 240));
      expect(find.byType(DrimAvatar), findsNWidgets(multiPieceFrames.length));
    });

    test('Notification avatar renderer returns null when sender has no photo', () async {
      final resNull = await DrimNotificationAvatarRenderer.renderFramedAvatarPng(
        avatarBytes: null,
        frame: DrimAvatarFrame.jellyHalo,
      );
      expect(resNull, isNull);
    });

    test('Chat time separator formats today, same-week weekday, same-year date, and other-year date', () {
      const th = DrimL10n(Locale('th'));
      final now = DateTime(2027, 2, 20, 14, 0); // Saturday 20 Feb 2027

      // Today: new day shows วันนี้ HH:mm, same-day 15m gap shows HH:mm
      expect(
        ChatScreen.formatTimeSeparatorLabel(
          DateTime(2027, 2, 20, 10, 5),
          now: now,
          isNewDay: true,
          l10n: th,
        ),
        'วันนี้ 10:05',
      );
      expect(
        ChatScreen.formatTimeSeparatorLabel(
          DateTime(2027, 2, 20, 10, 30),
          now: now,
          isNewDay: false,
          l10n: th,
        ),
        '10:30',
      );

      // Within the same week (3 days ago = Wed 17 Feb 2027): ALWAYS shows weekday + time (even on 15m gap!)
      expect(
        ChatScreen.formatTimeSeparatorLabel(
          DateTime(2027, 2, 17, 16, 23),
          now: now,
          isNewDay: false,
          l10n: th,
        ),
        'วันพุธ 16:23',
      );

      // Older than 6 days, SAME year (10 Feb 2027): abbreviated month, NO year
      expect(
        ChatScreen.formatTimeSeparatorLabel(
          DateTime(2027, 2, 10, 12, 21),
          now: now,
          isNewDay: false,
          l10n: th,
        ),
        '10 ก.พ. 12:21',
      );

      // Different year (24 Dec 2026): abbreviated month + year + time
      expect(
        ChatScreen.formatTimeSeparatorLabel(
          DateTime(2026, 12, 24, 12, 21),
          now: now,
          isNewDay: false,
          l10n: th,
        ),
        '24 ธ.ค. 2026 12:21',
      );
    });

    test('DrimNotificationSound round-trips IDs and defaults cleanly', () {
      expect(DrimNotificationSound.fromId('drim_chime'), DrimNotificationSound.chime);
      expect(DrimNotificationSound.fromId('silent'), DrimNotificationSound.silent);
      expect(DrimNotificationSound.fromId('unknown'), DrimNotificationSound.defaultTone);
    });
  });
}
