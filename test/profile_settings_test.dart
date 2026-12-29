import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:drimlink/identity_crypto/crypto_service.dart';
import 'package:drimlink/identity_crypto/identity_models.dart';
import 'package:drimlink/identity_crypto/key_storage.dart';
import 'package:drimlink/ui_storage/controller/drim_controller.dart';
import 'package:drimlink/ui_storage/screens/home_screen.dart';

class _SignedInController extends DrimController {
  final LocalIdentity me;
  bool wiped = false;

  _SignedInController(this.me)
      : super(cryptoService: CryptoService(keyStorage: InMemoryKeyStorage()));

  @override
  LocalIdentity? get identity => me;

  @override
  bool get reduceMotion => true;

  @override
  Future<void> panicWipe() async => wiped = true;
}

void main() {
  late LocalIdentity me;

  setUpAll(() async {
    me = await CryptoService(keyStorage: InMemoryKeyStorage())
        .createIdentity(nickname: 'Martin');
  });

  Future<_SignedInController> pumpProfile(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = _SignedInController(me);
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(controller: controller, initialTab: 2)),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('every setting is reachable from the Profile categories',
      (tester) async {
    await pumpProfile(tester);
    expect(find.text('Friends'), findsWidgets);
    expect(find.byType(Switch), findsNothing);

    const pages = {
      'Connection': ['Offline receive', 'Relay & custody', 'P2P Wi-Fi Burst'],
      'Privacy & security': [
        'Send read receipts',
        'Hide message previews',
        'Hide screen in app switcher',
        'Blocked users',
        'Panic wipe',
      ],
      'General': ['App language', 'Storage & auto-delete', 'Guide'],
    };
    for (final page in pages.entries) {
      await tester.tap(find.text(page.key));
      await tester.pumpAndSettle();
      for (final setting in page.value) {
        expect(find.text(setting), findsOneWidget, reason: setting);
      }
      if (page.key != 'General') {
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
    }

    await tester.tap(find.text('Guide'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Crowd mesh simulator'),
      400,
      scrollable: find.byType(Scrollable).last,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('panic wipe closes the settings page above Home', (tester) async {
    final controller = await pumpProfile(tester);
    await tester.tap(find.text('Privacy & security'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Panic wipe'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Panic wipe'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wipe everything'));
    await tester.pumpAndSettle();
    expect(controller.wiped, isTrue);
    expect(find.text('Panic wipe'), findsNothing);
    expect(find.text('Connection'), findsOneWidget);
  });
}
