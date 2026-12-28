import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'ui_storage/controller/drim_controller.dart';
import 'ui_storage/l10n/drim_l10n.dart';
import 'ui_storage/screens/chat_screen.dart';
import 'ui_storage/screens/home_screen.dart';
import 'ui_storage/screens/onboarding_screen.dart';
import 'ui_storage/screens/qr_pair_screen.dart';
import 'ui_storage/storage/models.dart';
import 'ui_storage/theme/drim_theme.dart';

/// Compile-time flag (false in all production .ipa builds; true only in CI iOS Simulator screenshot step).
const bool _kScreenshotTourMode =
    bool.fromEnvironment('DRIM_SCREENSHOT_TOUR', defaultValue: false);

class DrimLinkApp extends StatefulWidget {
  const DrimLinkApp({super.key});

  @override
  State<DrimLinkApp> createState() => _DrimLinkAppState();
}

class _DrimLinkAppState extends State<DrimLinkApp> with WidgetsBindingObserver {
  late final DrimController _controller;
  Timer? _tourTimer;
  String _tourStep = 'real_ios_1_onboarding';
  String _lastAckedStep = '';
  PeerContact? _tourPeer;
  GroupRoom? _tourGroup;
  bool _tourReady = false;
  bool _appObscured = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = DrimController();
    _initApp();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final obscured = state != AppLifecycleState.resumed;
    if (obscured != _appObscured && mounted) {
      setState(() => _appObscured = obscured);
    }
    if (state == AppLifecycleState.resumed) {
      unawaited(_controller.refreshUiPreferences());
    }
  }

  Future<void> _initApp() async {
    await _controller.bootstrap();
    if (_kScreenshotTourMode) {
      final seeded = await _controller.seedScreenshotTourData();
      _tourPeer = seeded.peer;
      _tourGroup = seeded.group;
      if (mounted) {
        setState(() => _tourReady = true);
      }
      _startTourCommandWatcher();
    }
  }

  Future<void> _startTourCommandWatcher() async {
    final docsDir = await getDatabasesPath();
    final cmdFile = File(p.join(docsDir, 'drim_tour_cmd.txt'));
    final ackFile = File(p.join(docsDir, 'drim_tour_ack.txt'));

    _tourTimer = Timer.periodic(const Duration(milliseconds: 200), (_) async {
      if (!await cmdFile.exists()) return;
      final cmd = (await cmdFile.readAsString()).trim();
      if (cmd.isEmpty || cmd == _lastAckedStep) return;

      _lastAckedStep = cmd;
      if (mounted) {
        setState(() => _tourStep = cmd);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 450));
        await ackFile.writeAsString('ready:$cmd', flush: true);
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tourTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final finish = _controller.activeFinish;
        return MaterialApp(
          title: 'DrimLink',
          debugShowCheckedModeBanner: false,
          theme: DrimTheme.build(finish),
          locale: _controller.localeOverride,
          supportedLocales: const [Locale('en'), Locale('th')],
          localizationsDelegates: const [
            DrimL10n.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          localeResolutionCallback: (deviceLocale, supportedLocales) {
            if (_controller.localeOverride != null) {
              return _controller.localeOverride;
            }
            if (deviceLocale != null &&
                deviceLocale.languageCode.toLowerCase() == 'th') {
              return const Locale('th');
            }
            return const Locale('en');
          },
          builder: (context, child) {
            final showShield = _controller.hideScreenInAppSwitcher &&
                _appObscured &&
                !_kScreenshotTourMode;
            if (!showShield) return child ?? const SizedBox.shrink();
            return Stack(
              children: [
                child ?? const SizedBox.shrink(),
                const Positioned.fill(
                  child: ColoredBox(
                    color: DrimColors.canvas,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 38,
                            color: DrimColors.inkSecondary,
                          ),
                          SizedBox(height: 12),
                          Text(
                            'DrimLink',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: DrimColors.inkPrimary,
                              decoration: TextDecoration.none,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
          home: _kScreenshotTourMode ? _buildTourRoot(finish) : _buildRoot(finish),
        );
      },
    );
  }

  Widget _buildTourRoot(DrimFinish finish) {
    if (!_tourReady || _tourPeer == null) {
      return const Scaffold(body: SizedBox.expand());
    }
    switch (_tourStep) {
      case 'real_ios_1_onboarding':
        return OnboardingScreen(controller: _controller);
      case 'real_ios_2_home':
        return HomeScreen(
          key: const ValueKey('tour_home'),
          controller: _controller,
        );
      case 'real_ios_3_chat_clean':
        return ChatScreen(
          key: const ValueKey('tour_chat_clean'),
          controller: _controller,
          peer: _tourPeer,
          initialRevealOffset: 0.0,
        );
      case 'real_ios_4_chat_swipe_time':
        return ChatScreen(
          key: const ValueKey('tour_chat_swipe'),
          controller: _controller,
          peer: _tourPeer,
          initialRevealOffset: 56.0,
        );
      case 'real_ios_5_qr_pass':
        return QrPairScreen(controller: _controller, initialTab: 0);
      case 'real_ios_6_group_chat':
        return ChatScreen(
          key: const ValueKey('tour_group_chat'),
          controller: _controller,
          group: _tourGroup,
        );
      case 'real_ios_7_profile':
        return HomeScreen(
          key: const ValueKey('tour_profile'),
          controller: _controller,
          initialTab: 2,
        );
      case 'real_ios_8_chat_send_btn':
        return ChatScreen(
          key: const ValueKey('tour_chat_send_btn'),
          controller: _controller,
          peer: _tourPeer,
          initialDraftText: 'เจอกันตรงบูธซาวด์เลย!',
        );
      default:
        return HomeScreen(controller: _controller);
    }
  }

  Widget _buildRoot(DrimFinish finish) {
    if (_controller.isBootstrapping) {
      return Scaffold(
        body: Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: finish.accent,
            ),
          ),
        ),
      );
    }
    if (!_controller.isOnboarded) {
      return OnboardingScreen(controller: _controller);
    }
    return HomeScreen(controller: _controller);
  }
}
