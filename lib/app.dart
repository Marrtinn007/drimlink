import 'dart:async';
import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'ui_storage/controller/drim_controller.dart';
import 'ui_storage/l10n/drim_l10n.dart';
import 'ui_storage/screens/chat_screen.dart';
import 'ui_storage/screens/home_screen.dart';
import 'ui_storage/screens/onboarding_screen.dart';
import 'ui_storage/screens/permissions_setup_screen.dart';
import 'ui_storage/screens/qr_pair_screen.dart';
import 'ui_storage/screens/spark_shop_screen.dart';
import 'ui_storage/storage/models.dart';
import 'ui_storage/theme/drim_theme.dart';
import 'ui_storage/widgets/drim_launch_intro.dart';
import 'ui_storage/widgets/idle_motion.dart';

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
  bool _biometricLocked = false;
  bool _biometricPromptActive = false;
  DateTime? _backgroundedAt;
  bool _showLaunchIntro = !_kScreenshotTourMode;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = DrimController();
    IdleMotion.touched();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    _initApp();
  }

  void _onPointer(PointerEvent _) => IdleMotion.touched();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final obscured = state != AppLifecycleState.resumed;
    if (obscured != _appObscured && mounted) {
      setState(() => _appObscured = obscured);
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      IdleMotion.stop();
      if (!_kScreenshotTourMode) unawaited(_controller.onAppHidden());
      // Record the moment the app actually moved into the background so brief
      // app switches, Control Center, or system sheets do not re-prompt Face ID.
      if (state == AppLifecycleState.paused &&
          _controller.biometricLockEnabled &&
          _controller.isOnboarded &&
          !_kScreenshotTourMode) {
        _backgroundedAt ??= DateTime.now();
      }
    }
    if (state == AppLifecycleState.resumed) {
      IdleMotion.touched();
      unawaited(_controller.onAppResumed());
      final bgAt = _backgroundedAt;
      _backgroundedAt = null;
      if (!_kScreenshotTourMode &&
          !_biometricLocked &&
          DrimController.shouldRelockBiometricsOnResume(
            enabled: _controller.biometricLockEnabled,
            isOnboarded: _controller.isOnboarded,
            backgroundedAt: bgAt,
            timeoutSeconds: _controller.biometricTimeoutSeconds,
            now: DateTime.now(),
          )) {
        if (mounted) {
          setState(() => _biometricLocked = true);
        } else {
          _biometricLocked = true;
        }
        unawaited(_triggerBiometricUnlock());
      } else if (_biometricLocked && !_biometricPromptActive) {
        unawaited(_triggerBiometricUnlock());
      }
    }
  }

  Future<void> _initApp() async {
    await _controller.bootstrap();
    if (!_kScreenshotTourMode &&
        _controller.isOnboarded &&
        _controller.biometricLockEnabled) {
      if (mounted) {
        setState(() => _biometricLocked = true);
      }
      unawaited(_triggerBiometricUnlock());
    }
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

  Future<void> _triggerBiometricUnlock() async {
    if (_biometricPromptActive || !_biometricLocked) return;
    _biometricPromptActive = true;
    try {
      final ok = await _controller.nativePlatform.authenticateBiometrics(
        reason: 'Unlock DrimLink encrypted chats',
      );
      if (ok && mounted) {
        setState(() => _biometricLocked = false);
      }
    } finally {
      _biometricPromptActive = false;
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
        // Build machines are slow: leave time for the chat to load and draw.
        await Future<void>.delayed(const Duration(milliseconds: 3000));
        await ackFile.writeAsString('ready:$cmd', flush: true);
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    IdleMotion.stop();
    _tourTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        // App shell stays pure classic Matte OLED; themes live per-chat inside ChatScreen!
        const finish = DrimFinish.voltField;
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
            final showBiometricGate = _biometricLocked &&
                _controller.biometricLockEnabled &&
                _controller.isOnboarded &&
                !_kScreenshotTourMode;
            final showShield = _controller.hideScreenInAppSwitcher &&
                _appObscured &&
                !_kScreenshotTourMode;
            final showIntro = _showLaunchIntro && !_kScreenshotTourMode;
            if (!showShield && !showBiometricGate && !showIntro) {
              return child ?? const SizedBox.shrink();
            }
            final l10n = DrimL10n.of(context);
            return Stack(
              children: [
                child ?? const SizedBox.shrink(),
                if (showShield || showBiometricGate)
                  Positioned.fill(
                    child: ColoredBox(
                      color: DrimColors.canvas,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              showBiometricGate
                                  ? Icons.fingerprint_rounded
                                  : Icons.lock_outline_rounded,
                              size: 44,
                              color: showBiometricGate
                                  ? finish.accent
                                  : DrimColors.inkSecondary,
                            ),
                            const SizedBox(height: 14),
                            Text(
                              showBiometricGate
                                  ? l10n.biometricLockedTitle
                                  : 'DrimLink',
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                                color: DrimColors.inkPrimary,
                                decoration: TextDecoration.none,
                                letterSpacing: -0.3,
                              ),
                            ),
                            if (showBiometricGate) ...[
                              const SizedBox(height: 22),
                              GestureDetector(
                                onTap: _triggerBiometricUnlock,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 22,
                                    vertical: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: DrimColors.inkPrimary,
                                    borderRadius: BorderRadius.circular(
                                      DrimTokens.radiusPill,
                                    ),
                                  ),
                                  child: Text(
                                    l10n.biometricUnlockButton,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: DrimColors.inkOnLight,
                                      decoration: TextDecoration.none,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                if (showIntro)
                  Positioned.fill(
                    child: DrimLaunchIntroOverlay(
                      accent: finish.accent,
                      reduceMotion: _controller.reduceMotion,
                      onFinished: () {
                        if (mounted) {
                          setState(() => _showLaunchIntro = false);
                        }
                      },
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
      case 'real_ios_9_spark_shop':
        return SparkShopScreen(
          key: const ValueKey('tour_spark_shop'),
          controller: _controller,
          initialCategory: 0,
        );
      case 'real_ios_10_permissions':
        return PermissionsSetupScreen(
          key: const ValueKey('tour_permissions'),
          controller: _controller,
          initialPreviewStates: const {
            'bluetooth': 'granted',
            'notifications': 'granted',
            'photos': 'denied',
            'camera': 'notDetermined',
            'microphone': 'notDetermined',
          },
        );
      case 'real_ios_11_shop_bubbles':
        return SparkShopScreen(
          key: const ValueKey('tour_shop_bubbles'),
          controller: _controller,
          initialCategory: 1,
        );
      case 'real_ios_12_shop_walls':
        return SparkShopScreen(
          key: const ValueKey('tour_shop_walls'),
          controller: _controller,
          initialCategory: 2,
        );
      case 'real_ios_13_shop_themes':
        return ChatScreen(
          key: const ValueKey('tour_chat_theme_sheet'),
          controller: _controller,
          peer: _tourPeer,
          initialOpenThemeSheet: true,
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
    if (_controller.needsPermissionsSetup) {
      return PermissionsSetupScreen(controller: _controller);
    }
    return HomeScreen(controller: _controller);
  }
}
