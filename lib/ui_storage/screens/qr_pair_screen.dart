import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../controller/drim_controller.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';
import '../widgets/drim_primitives.dart';

/// Displays either the user's Personal Pass or a Group Room Pass, and scans both!
class QrPairScreen extends StatefulWidget {
  final DrimController controller;
  final int initialTab;

  /// When provided, Tab 0 shows this Group Room's 256-bit E2EE invite pass.
  final GroupRoom? groupPass;

  const QrPairScreen({
    super.key,
    required this.controller,
    this.initialTab = 0,
    this.groupPass,
  });

  @override
  State<QrPairScreen> createState() => _QrPairScreenState();
}

class _QrPairScreenState extends State<QrPairScreen> {
  late int _selectedTab;
  MobileScannerController? _scannerController;
  bool _processingScan = false;
  bool _copiedRecently = false;
  Timer? _copyResetTimer;
  String? _scanError;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab.clamp(0, 1);
    if (_selectedTab == 1) {
      _ensureScanner();
    }
  }

  void _switchTab(int index) {
    if (_selectedTab == index) return;
    HapticFeedback.selectionClick();
    if (index == 1) {
      _ensureScanner();
    }
    setState(() {
      _selectedTab = index;
      _scanError = null;
    });
  }

  void _ensureScanner() {
    _scannerController ??= MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
      facing: CameraFacing.back,
    );
  }

  @override
  void dispose() {
    _copyResetTimer?.cancel();
    _scannerController?.dispose();
    super.dispose();
  }

  Future<void> _copyInviteUri(String uri) async {
    await Clipboard.setData(ClipboardData(text: uri));
    HapticFeedback.lightImpact();
    _copyResetTimer?.cancel();
    setState(() => _copiedRecently = true);
    _copyResetTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiedRecently = false);
    });
  }

  Future<void> _handleInviteString(String raw) async {
    if (_processingScan) return;
    setState(() {
      _processingScan = true;
      _scanError = null;
    });

    try {
      final QrScanOutcome outcome =
          await widget.controller.processScannedQr(raw);
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      Navigator.of(context).pop(outcome);
    } on FormatException catch (e) {
      HapticFeedback.vibrate();
      if (mounted) {
        setState(() {
          _scanError = e.message;
          _processingScan = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _scanError = 'Could not verify pass: $e';
          _processingScan = false;
        });
      }
    }
  }

  Future<void> _pasteFromClipboard() async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final text = clip?.text?.trim() ?? '';
    if (text.isEmpty) {
      setState(() => _scanError = 'Clipboard has no invite link');
      return;
    }
    await _handleInviteString(text);
  }

  void _cycleFinish() {
    final all = DrimFinish.values;
    final next =
        all[(all.indexOf(widget.controller.activeFinish) + 1) % all.length];
    widget.controller.selectFinish(next);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final me = widget.controller.identity!;
        final grp = widget.groupPass;
        final finish = widget.controller.activeFinish;
        final qrUri = grp != null
            ? grp.toQrInvite().toQrInviteUri()
            : me.toQrInviteUri();
        final gutter = DrimTokens.pageGutter(context);

        return Scaffold(
          appBar: AppBar(
            title: Text(
              grp != null ? 'Group invite pass' : 'Offline pass',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.3,
              ),
            ),
          ),
          body: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: DrimColors.surface,
                      borderRadius:
                          BorderRadius.circular(DrimTokens.radiusControl + 2),
                      border: Border.all(color: DrimColors.hairline),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _SegmentButton(
                            label: grp != null ? 'Group pass' : 'My pass',
                            icon: Icons.qr_code_2_rounded,
                            selected: _selectedTab == 0,
                            onTap: () => _switchTab(0),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: _SegmentButton(
                            label: 'Scan QR',
                            icon: Icons.center_focus_weak_rounded,
                            selected: _selectedTab == 1,
                            onTap: () => _switchTab(1),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: _selectedTab == 0
                    ? _buildBackstagePassView(
                        title: grp != null ? grp.name : me.nickname,
                        subtitle: grp != null
                            ? 'Group room · ${grp.shortTag}'
                            : 'DrimLink ${me.shortTag}',
                        keyLabel:
                            grp != null ? '256-bit group ID' : 'X25519 key ID',
                        keyId: grp != null ? grp.groupId : me.userId,
                        avatarBytes:
                            grp != null ? null : widget.controller.localAvatarBytes,
                        isGroup: grp != null,
                        finish: finish,
                        qrUri: qrUri,
                        gutter: gutter,
                      )
                    : _buildScannerView(finish, gutter),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBackstagePassView({
    required String title,
    required String subtitle,
    required String keyLabel,
    required String keyId,
    required Uint8List? avatarBytes,
    required bool isGroup,
    required DrimFinish finish,
    required String qrUri,
    required double gutter,
  }) {
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 348),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CustomPaint(
                painter: BackstagePassPainter(
                  surfaceColor: DrimColors.surface,
                  borderColor: DrimColors.hairline,
                  accentColor: finish.accent,
                  dividerY: 374,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 44, 22, 20),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          DrimAvatar(
                            label: title,
                            avatarBytes: avatarBytes,
                            size: 40,
                            highlighted: true,
                            finish: finish,
                            isGroup: isGroup,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: -0.3,
                                    color: DrimColors.inkPrimary,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(subtitle, style: DrimType.meta),
                              ],
                            ),
                          ),
                          DrimTouchable(
                            haptic: true,
                            semanticLabel: 'Cycle pass finish style',
                            onTap: _cycleFinish,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: finish.accentMuted,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: finish.bubbleBorder),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: finish.accent,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    finish.label,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                      color: finish.accent,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius:
                              BorderRadius.circular(DrimTokens.radiusCard),
                        ),
                        child: QrImageView(
                          data: qrUri,
                          version: QrVersions.auto,
                          size: 206,
                          gapless: true,
                          errorCorrectionLevel: QrErrorCorrectLevel.M,
                        ),
                      ),
                      const SizedBox(height: 36),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(keyLabel, style: DrimType.meta),
                                const SizedBox(height: 2),
                                Text(keyId, style: DrimType.monoFigure),
                              ],
                            ),
                          ),
                          DrimTouchable(
                            onTap: () => _copyInviteUri(qrUri),
                            semanticLabel: 'Copy offline pass URI',
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: DrimColors.surfaceRaised,
                                borderRadius: BorderRadius.circular(
                                  DrimTokens.radiusControl,
                                ),
                                border: Border.all(color: DrimColors.hairline),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  DrimIconSwap(
                                    toggled: _copiedRecently,
                                    primaryIcon: Icons.copy_rounded,
                                    toggledIcon: Icons.check_rounded,
                                    toggledColor: finish.accent,
                                    size: 16,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _copiedRecently ? 'Copied' : 'Copy',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: DrimColors.inkPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: DrimTokens.s16),
              Text(
                isGroup
                    ? 'Friends who scan this group pass receive the 256-bit group key and can chat over multi-hop mesh immediately'
                    : 'Scan each other’s pass on both devices to pair 1-to-1, or scan any friend’s group pass to join their squad',
                textAlign: TextAlign.center,
                style: DrimType.meta,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildScannerView(DrimFinish finish, double gutter) {
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(DrimTokens.radiusPanel),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_scannerController != null)
                    MobileScanner(
                      controller: _scannerController!,
                      onDetect: (BarcodeCapture capture) {
                        for (final b in capture.barcodes) {
                          final raw = b.rawValue;
                          if (raw != null && raw.startsWith('drimlink://')) {
                            _handleInviteString(raw);
                            break;
                          }
                        }
                      },
                    )
                  else
                    const ColoredBox(color: DrimColors.surface),
                  Center(
                    child: SizedBox(
                      width: 232,
                      height: 232,
                      child: CustomPaint(
                        painter: _CornerReticlePainter(color: finish.accent),
                      ),
                    ),
                  ),
                  if (_scanError != null)
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 16,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: DrimColors.surface,
                          borderRadius:
                              BorderRadius.circular(DrimTokens.radiusControl),
                          border: Border.all(color: DrimColors.danger),
                        ),
                        child: Text(
                          _scanError!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: DrimColors.inkPrimary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(gutter, 14, gutter, 16),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Scans both 1-to-1 friend passes and E2EE group passes',
                    style: DrimType.meta,
                  ),
                ),
                const SizedBox(width: 12),
                DrimTouchable(
                  haptic: true,
                  semanticLabel: 'Paste invite URI from clipboard',
                  onTap: _pasteFromClipboard,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: DrimColors.surface,
                      borderRadius:
                          BorderRadius.circular(DrimTokens.radiusControl),
                      border: Border.all(color: DrimColors.hairline),
                    ),
                    child: const Text(
                      'Paste URI',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: DrimColors.inkPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SegmentButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _SegmentButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: reduceMotion ? Duration.zero : DrimTokens.stateTransition,
          curve: DrimTokens.curveOut,
          height: 40,
          decoration: BoxDecoration(
            color: selected ? DrimColors.surfaceRaised : Colors.transparent,
            borderRadius: BorderRadius.circular(DrimTokens.radiusControl - 2),
            border: selected
                ? Border.all(color: DrimColors.hairline)
                : Border.all(color: Colors.transparent),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 17,
                color:
                    selected ? DrimColors.inkPrimary : DrimColors.inkSecondary,
              ),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected
                      ? DrimColors.inkPrimary
                      : DrimColors.inkSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CornerReticlePainter extends CustomPainter {
  final Color color;

  const _CornerReticlePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    const len = 28.0;
    const r = 14.0;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;

    final w = size.width;
    final h = size.height;

    canvas.drawPath(
      Path()
        ..moveTo(0, len)
        ..lineTo(0, r)
        ..arcToPoint(const Offset(r, 0), radius: const Radius.circular(r))
        ..lineTo(len, 0),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w - len, 0)
        ..lineTo(w - r, 0)
        ..arcToPoint(Offset(w, r), radius: const Radius.circular(r))
        ..lineTo(w, len),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w, h - len)
        ..lineTo(w, h - r)
        ..arcToPoint(Offset(w - r, h), radius: const Radius.circular(r))
        ..lineTo(w - len, h),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(len, h)
        ..lineTo(r, h)
        ..arcToPoint(Offset(0, h - r), radius: const Radius.circular(r))
        ..lineTo(0, h - len),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _CornerReticlePainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
