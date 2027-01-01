import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/drim_controller.dart';
import '../l10n/drim_l10n.dart';
import '../theme/drim_theme.dart';
import '../widgets/drim_primitives.dart';

enum _PermState { notAsked, granted, denied }

/// First-launch Permissions Setup screen shown right after creating a display name & photo.
/// Lists every native device permission DrimLink uses with an interactive Switch per row:
/// - Toggle ON -> triggers the native iOS/Android permission dialog.
/// - Granted -> Switch turns green.
/// - Denied -> Switch highlights red (tapping again opens Device Settings so the user can allow it).
/// - Once all permissions are granted, the "Continue" button activates cleanly.
class PermissionsSetupScreen extends StatefulWidget {
  final DrimController controller;

  /// Optional seeded states used only during CI iOS Simulator screenshot capture.
  final Map<String, String>? initialPreviewStates;

  const PermissionsSetupScreen({
    super.key,
    required this.controller,
    this.initialPreviewStates,
  });

  @override
  State<PermissionsSetupScreen> createState() => _PermissionsSetupScreenState();
}

class _PermissionsSetupScreenState extends State<PermissionsSetupScreen>
    with WidgetsBindingObserver {
  static const List<String> _keys = [
    'bluetooth',
    'notifications',
    'photos',
    'camera',
    'microphone',
  ];

  final Map<String, _PermState> _states = {
    for (final k in _keys) k: _PermState.notAsked,
  };
  bool _busyRequest = false;
  bool _finishing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.initialPreviewStates != null) {
      _applyRawStates(widget.initialPreviewStates!);
    } else {
      unawaited(_refreshStatuses());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        widget.initialPreviewStates == null) {
      unawaited(_refreshStatuses());
    }
  }

  void _applyRawStates(Map<String, String> raw) {
    for (final k in _keys) {
      final v = raw[k];
      if (v == 'granted') {
        _states[k] = _PermState.granted;
      } else if (v == 'denied') {
        _states[k] = _PermState.denied;
      } else {
        _states[k] = _PermState.notAsked;
      }
    }
  }

  Future<void> _refreshStatuses() async {
    final raw = await widget.controller.nativePlatform.getPermissionsStatus();
    if (!mounted) return;
    setState(() => _applyRawStates(raw));
  }

  int get _grantedCount =>
      _states.values.where((s) => s == _PermState.granted).length;

  bool get _allGranted => _grantedCount == _keys.length;

  bool get _bluetoothGranted => _states['bluetooth'] == _PermState.granted;

  Future<void> _handleToggle(String key) async {
    if (_busyRequest || widget.initialPreviewStates != null) return;
    final current = _states[key] ?? _PermState.notAsked;
    if (current == _PermState.granted) return;

    HapticFeedback.selectionClick();
    if (current == _PermState.denied) {
      await widget.controller.nativePlatform.openAppSettings();
      return;
    }

    setState(() => _busyRequest = true);
    try {
      final platform = widget.controller.nativePlatform;
      String outcome = 'notDetermined';
      switch (key) {
        case 'bluetooth':
          outcome = await platform.requestBluetoothPermission();
          break;
        case 'notifications':
          final ok = await platform.requestNotificationPermission();
          outcome = ok ? 'granted' : 'denied';
          break;
        case 'photos':
          final p = await platform.requestPhotoPermission();
          outcome =
              (p == 'authorized' || p == 'limited') ? 'granted' : 'denied';
          break;
        case 'camera':
          outcome = await platform.requestCameraPermission();
          break;
        case 'microphone':
          outcome = await platform.requestMicrophonePermission();
          break;
      }
      if (!mounted) return;
      setState(() {
        if (outcome == 'granted') {
          _states[key] = _PermState.granted;
          HapticFeedback.lightImpact();
        } else if (outcome == 'denied') {
          _states[key] = _PermState.denied;
          HapticFeedback.vibrate();
        }
      });
      await _refreshStatuses();
    } finally {
      if (mounted) setState(() => _busyRequest = false);
    }
  }

  Future<void> _continue() async {
    if (_finishing) return;
    HapticFeedback.mediumImpact();
    setState(() => _finishing = true);
    await widget.controller.completePermissionsSetup();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = DrimL10n.of(context);
    final finish = widget.controller.activeFinish;
    final gutter = DrimTokens.pageGutter(context);

    final items = <({
      String key,
      IconData icon,
      String title,
      String subtitle,
    })>[
      (
        key: 'bluetooth',
        icon: Icons.bluetooth_rounded,
        title: l10n.permBluetoothTitle,
        subtitle: l10n.permBluetoothSub,
      ),
      (
        key: 'notifications',
        icon: Icons.notifications_active_outlined,
        title: l10n.permNotifTitle,
        subtitle: l10n.permNotifSub,
      ),
      (
        key: 'photos',
        icon: Icons.photo_library_outlined,
        title: l10n.permPhotosTitle,
        subtitle: l10n.permPhotosSub,
      ),
      (
        key: 'camera',
        icon: Icons.camera_alt_outlined,
        title: l10n.permCameraTitle,
        subtitle: l10n.permCameraSub,
      ),
      (
        key: 'microphone',
        icon: Icons.mic_none_rounded,
        title: l10n.permMicTitle,
        subtitle: l10n.permMicSub,
      ),
    ];

    return Scaffold(
      backgroundColor: DrimColors.canvas,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(gutter, 28, gutter, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            DrimBrandMark(size: 40, accent: finish.accent),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: _allGranted
                                    ? DrimColors.signalLive.withAlpha(32)
                                    : DrimColors.surfaceRaised,
                                borderRadius: BorderRadius.circular(
                                  DrimTokens.radiusPill,
                                ),
                              ),
                              child: Text(
                                l10n.permProgressCount(
                                  _grantedCount,
                                  _keys.length,
                                ),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: _allGranted
                                      ? DrimColors.signalLive
                                      : DrimColors.inkSecondary,
                                  fontFeatures: DrimType.tabular,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Text(
                          l10n.permSetupTitle,
                          style: DrimType.largeTitle,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          l10n.permSetupSubtitle,
                          style: const TextStyle(
                            fontSize: 15,
                            height: 1.45,
                            color: DrimColors.inkSecondary,
                          ),
                        ),
                        const SizedBox(height: 22),
                        Container(
                          decoration: BoxDecoration(
                            color: DrimColors.surface,
                            borderRadius:
                                BorderRadius.circular(DrimTokens.radiusCard),
                            border: Border.all(
                              color: Colors.white.withAlpha(14),
                              width: 0.7,
                            ),
                          ),
                          child: Column(
                            children: [
                              for (var i = 0; i < items.length; i++) ...[
                                if (i > 0) const DrimDivider(indent: 58),
                                _PermissionSwitchRow(
                                  icon: items[i].icon,
                                  title: items[i].title,
                                  subtitle: items[i].subtitle,
                                  deniedHint: l10n.permDeniedHint,
                                  state: _states[items[i].key] ??
                                      _PermState.notAsked,
                                  onTap: () => _handleToggle(items[i].key),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!_allGranted)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(
                            l10n.permEnableAllHint,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 13,
                              color: DrimColors.inkMuted,
                            ),
                          ),
                        ),
                      DrimTouchable(
                        haptic: _bluetoothGranted,
                        onTap: _bluetoothGranted && !_finishing ? _continue : null,
                        semanticLabel: l10n.permContinueCta,
                        child: AnimatedContainer(
                          duration: DrimTokens.stateTransition,
                          curve: DrimTokens.curveOut,
                          width: double.infinity,
                          height: 52,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _bluetoothGranted
                                ? DrimColors.inkPrimary
                                : DrimColors.surfaceRaised,
                            borderRadius:
                                BorderRadius.circular(DrimTokens.radiusPill),
                          ),
                          child: _finishing
                              ? const SizedBox(
                                  width: 19,
                                  height: 19,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: DrimColors.inkOnLight,
                                  ),
                                )
                              : Text(
                                  l10n.permContinueCta,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    color: _bluetoothGranted
                                        ? DrimColors.inkOnLight
                                        : DrimColors.inkMuted,
                                  ),
                                ),
                        ),
                      ),
                      if (!_bluetoothGranted) ...[
                        const SizedBox(height: 6),
                        TextButton(
                          onPressed: _finishing ? null : _continue,
                          child: Text(
                            l10n.permSkipForNow,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: DrimColors.inkSecondary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PermissionSwitchRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String deniedHint;
  final _PermState state;
  final VoidCallback onTap;

  const _PermissionSwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.deniedHint,
    required this.state,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isGranted = state == _PermState.granted;
    final isDenied = state == _PermState.denied;

    final Color iconBg = isDenied
        ? DrimColors.danger.withAlpha(32)
        : (isGranted
            ? DrimColors.signalLive.withAlpha(28)
            : DrimColors.surfaceRaised);
    final Color iconFg = isDenied
        ? DrimColors.danger
        : (isGranted ? DrimColors.signalLive : DrimColors.inkPrimary);

    return InkWell(
      borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 18, color: iconFg),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isDenied ? deniedHint : subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: isDenied
                          ? DrimColors.danger
                          : DrimColors.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            _PermissionStateSwitch(
              state: state,
              onTap: onTap,
            ),
          ],
        ),
      ),
    );
  }
}

/// Custom matte iOS-style switch supporting 3 clear states:
/// - `notAsked`: dark neutral off
/// - `granted`: green on
/// - `denied`: red highlight (so denied permissions stand out immediately!)
class _PermissionStateSwitch extends StatelessWidget {
  final _PermState state;
  final VoidCallback onTap;

  const _PermissionStateSwitch({
    required this.state,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isGranted = state == _PermState.granted;
    final isDenied = state == _PermState.denied;

    final Color trackColor = isGranted
        ? DrimColors.signalLive
        : (isDenied ? DrimColors.danger : DrimColors.surfaceHover);

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 190),
        curve: DrimTokens.curveOut,
        width: 50,
        height: 30,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: trackColor,
          borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 190),
          curve: DrimTokens.curveSpring,
          alignment:
              isGranted ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            child: isDenied
                ? const Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: DrimColors.danger,
                  )
                : (isGranted
                    ? const Icon(
                        Icons.check_rounded,
                        size: 14,
                        color: DrimColors.signalLive,
                      )
                    : null),
          ),
        ),
      ),
    );
  }
}
