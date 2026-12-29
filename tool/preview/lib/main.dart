import 'dart:convert';
import 'dart:math' as math;

import 'package:drimlink/identity_crypto/crypto_service.dart';
import 'package:drimlink/identity_crypto/key_storage.dart';
import 'package:drimlink/ui_storage/controller/drim_controller.dart';
import 'package:drimlink/ui_storage/l10n/drim_l10n.dart';
import 'package:drimlink/ui_storage/screens/home_screen.dart';
import 'package:drimlink/ui_storage/screens/onboarding_screen.dart';
import 'package:drimlink/ui_storage/theme/drim_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

/// The real DrimLink screens with sample chats, for looking at the UI while editing.
/// Bluetooth, camera, photos and Face ID do not exist here.
Future<void> main() async {
  _PreviewBinding();
  databaseFactory = databaseFactoryFfiWebNoWebWorker;
  // Start from the same sample data on every load.
  await deleteDatabase('${await getDatabasesPath()}/drimlink_offline_v1.db');

  final controller = DrimController(
    cryptoService: CryptoService(keyStorage: InMemoryKeyStorage()),
  );
  await controller.bootstrap();
  await controller.seedScreenshotTourData();
  runApp(_PhoneFrame(child: _PreviewApp(controller: controller)));
}

class _PreviewBinding extends WidgetsFlutterBinding {
  @override
  BinaryMessenger createBinaryMessenger() =>
      _PreviewMessenger(super.createBinaryMessenger());
}

/// Stands in for the phone: finds DrimLink's assets under `packages/drimlink/`
/// and answers every native Bluetooth/camera call with "done, nothing to report".
class _PreviewMessenger implements BinaryMessenger {
  final BinaryMessenger _inner;

  _PreviewMessenger(this._inner);

  @override
  Future<ByteData?>? send(String channel, ByteData? message) {
    if (channel == 'com.drimlink.ble/methods') {
      return Future.value(
        const StandardMethodCodec().encodeSuccessEnvelope(null),
      );
    }
    if (channel == 'flutter/assets' && message != null) {
      final key = utf8.decode(Uint8List.sublistView(message));
      if (key.startsWith('assets/')) {
        final path = utf8.encode('packages/drimlink/$key');
        return _inner.send(channel, ByteData.sublistView(path));
      }
    }
    return _inner.send(channel, message);
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) =>
      _inner.setMessageHandler(channel, handler);

  @override
  // ignore: deprecated_member_use
  Future<void> handlePlatformMessage(String channel, ByteData? data,
          PlatformMessageResponseCallback? callback) =>
      // ignore: deprecated_member_use
      _inner.handlePlatformMessage(channel, data, callback);
}

class _PreviewApp extends StatelessWidget {
  final DrimController controller;

  const _PreviewApp({required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => MaterialApp(
        title: 'DrimLink preview',
        debugShowCheckedModeBanner: false,
        theme: DrimTheme.build(DrimFinish.voltField)
            .copyWith(platform: TargetPlatform.iOS),
        locale: controller.localeOverride,
        supportedLocales: const [Locale('en'), Locale('th')],
        localizationsDelegates: const [
          DrimL10n.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: controller.isOnboarded
            ? HomeScreen(controller: controller)
            : OnboardingScreen(controller: controller),
      ),
    );
  }
}

/// iPhone 15/16 sized screen (393x852) with its status bar and home indicator insets.
class _PhoneFrame extends StatelessWidget {
  static const _screen = Size(393, 852);
  static const _insets = EdgeInsets.only(top: 59, bottom: 34);

  final Widget child;

  const _PhoneFrame({required this.child});

  @override
  Widget build(BuildContext context) {
    final view = MediaQueryData.fromView(View.of(context));
    final scale = math.min(
      1.0,
      math.min(
        view.size.width / (_screen.width + 24),
        view.size.height / (_screen.height + 24),
      ),
    );
    return ColoredBox(
      color: const Color(0xFF1C1C1E),
      child: Center(
        child: SizedBox(
          width: (_screen.width + 24) * scale,
          height: (_screen.height + 24) * scale,
          child: FittedBox(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF000000),
                borderRadius: BorderRadius.circular(64),
                border: Border.all(color: const Color(0xFF48484A), width: 2),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(52),
                child: SizedBox.fromSize(
                  size: _screen,
                  child: Stack(
                    textDirection: TextDirection.ltr,
                    children: [
                      MediaQuery(
                        data: view.copyWith(
                          size: _screen,
                          padding: _insets,
                          viewPadding: _insets,
                        ),
                        child: child,
                      ),
                      const Positioned(
                        top: 11,
                        left: 134,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: ShapeDecoration(
                              color: Color(0xFF000000),
                              shape: StadiumBorder(),
                            ),
                            child: SizedBox(width: 125, height: 37),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
