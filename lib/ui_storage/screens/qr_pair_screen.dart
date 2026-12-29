import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path/path.dart' as p;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:sqflite/sqflite.dart';

import '../controller/drim_controller.dart';
import '../l10n/drim_l10n.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';
import '../widgets/custom_photo_picker_sheet.dart';
import '../widgets/drim_primitives.dart';

/// Minimalist QR Pass & Scanner screen (supports 1-to-1 and Group passes).
class QrPairScreen extends StatefulWidget {
  final DrimController controller;
  final int initialTab;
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
  final GlobalKey _qrCardKey = GlobalKey();
  late int _selectedTab;
  MobileScannerController? _scannerController;
  bool _processingScan = false;
  bool _copiedRecently = false;
  bool _savingQr = false;
  Timer? _copyResetTimer;
  String? _scanError;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab.clamp(0, 1);
    if (_selectedTab == 1) _ensureScanner();
  }

  void _switchTab(int index) {
    if (_selectedTab == index) return;
    HapticFeedback.selectionClick();
    if (index == 1) _ensureScanner();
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
      final outcome = await widget.controller.processScannedQr(raw);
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
    } catch (_) {
      if (mounted) {
        setState(() {
          _scanError = 'Invalid QR code';
          _processingScan = false;
        });
      }
    }
  }

  Future<Uint8List?> _captureQrCardPng() async {
    try {
      final boundary = _qrCardKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return null;
      final image = await boundary.toImage(pixelRatio: 3.0);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveQrToGallery() async {
    if (_savingQr) return;
    setState(() => _savingQr = true);
    HapticFeedback.selectionClick();
    final png = await _captureQrCardPng();
    if (png == null || !mounted) {
      if (mounted) setState(() => _savingQr = false);
      return;
    }
    final ok = await widget.controller.nativePlatform.saveImageToGallery(
      bytes: png,
    );
    if (!mounted) return;
    setState(() => _savingQr = false);
    final l10n = DrimL10n.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? l10n.qrSavedToast : l10n.qrSaveFailedToast),
      ),
    );
  }

  Future<void> _shareQrImage(String title, String uri) async {
    HapticFeedback.selectionClick();
    final png = await _captureQrCardPng();
    if (png == null) return;
    final safeName = title.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    await widget.controller.nativePlatform.shareImage(
      bytes: png,
      fileName: 'drimlink_qr_${safeName.isEmpty ? "pass" : safeName}.png',
      text: 'DrimLink: $title\n$uri',
    );
  }

  Future<void> _pickQrFromGallery(DrimFinish finish) async {
    if (_processingScan) return;
    final l10n = DrimL10n.of(context);
    final bytes = await CustomPhotoPickerSheet.pickSingle(
      context,
      platform: widget.controller.nativePlatform,
      finish: finish,
      title: l10n.pickerSingleTitle,
      maxDimension: 1400,
      quality: 95,
    );
    if (bytes == null || !mounted) return;

    setState(() {
      _processingScan = true;
      _scanError = null;
    });

    try {
      String? decoded;
      // 1. Try native CoreImage QR detector on iOS (instant, zero temp files)
      decoded = await widget.controller.nativePlatform
          .scanQrFromImageBytes(bytes: bytes);

      // 2. Try MobileScanner ML Kit / Vision analyzer on temp file (Android & iOS fallback)
      if (decoded == null || decoded.isEmpty) {
        final dir = await getDatabasesPath();
        final tmpFile = File(p.join(dir, 'drimlink_scan_tmp.jpg'));
        await tmpFile.writeAsBytes(bytes, flush: true);
        _ensureScanner();
        final capture = await _scannerController!.analyzeImage(tmpFile.path);
        if (capture != null && capture.barcodes.isNotEmpty) {
          for (final b in capture.barcodes) {
            final v = b.rawValue;
            if (v != null && v.isNotEmpty) {
              decoded = v;
              break;
            }
          }
        }
        try {
          if (await tmpFile.exists()) await tmpFile.delete();
        } catch (_) {}
      }

      if (decoded == null || decoded.isEmpty) {
        if (mounted) {
          setState(() {
            _scanError = l10n.qrNoQrInPhoto;
            _processingScan = false;
          });
        }
        return;
      }

      if (mounted) {
        setState(() => _processingScan = false);
      }
      await _handleInviteString(decoded);
    } catch (_) {
      if (mounted) {
        setState(() {
          _scanError = l10n.qrInvalidToast;
          _processingScan = false;
        });
      }
    }
  }

  Future<void> _pasteFromClipboard() async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final text = clip?.text?.trim() ?? '';
    if (text.isEmpty) return;
    await _handleInviteString(text);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final me = widget.controller.identity!;
        final grp = widget.groupPass;
        final finish = widget.controller.activeFinish;
        final l10n = DrimL10n.of(context);
        final qrUri = grp != null
            ? grp.toQrInvite().toQrInviteUri()
            : me.toQrInviteUri();
        final gutter = DrimTokens.pageGutter(context);

        return Scaffold(
          backgroundColor: DrimColors.canvas,
          appBar: AppBar(
            backgroundColor: DrimColors.canvas,
            title: Text(
              grp != null ? grp.name : l10n.qrTitleFriend,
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
                padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: DrimColors.surface,
                      borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _SegmentButton(
                            label: l10n.qrTabMyPass,
                            selected: _selectedTab == 0,
                            onTap: () => _switchTab(0),
                          ),
                        ),
                        Expanded(
                          child: _SegmentButton(
                            label: l10n.qrTabScan,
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
                    ? _buildCleanPassCard(
                        l10n: l10n,
                        title: grp != null ? grp.name : me.nickname,
                        avatarBytes: grp != null
                            ? null
                            : widget.controller.localAvatarBytes,
                        isGroup: grp != null,
                        finish: finish,
                        qrUri: qrUri,
                        gutter: gutter,
                      )
                    : _buildScannerView(l10n, finish, gutter),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCleanPassCard({
    required DrimL10n l10n,
    required String title,
    required Uint8List? avatarBytes,
    required bool isGroup,
    required DrimFinish finish,
    required String qrUri,
    required double gutter,
  }) {
    final qrStyle = widget.controller.activeQrStyle;
    final avatarFrame =
        isGroup ? DrimAvatarFrame.none : widget.controller.activeAvatarFrame;

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 312),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Apple Wallet-style Backstage Pass (matte OLED + optional Spark Shop card art)
              RepaintBoundary(
                key: _qrCardKey,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: Container(
                    decoration: BoxDecoration(
                      color: DrimColors.surface,
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                        color: qrStyle.borderColor,
                        width: qrStyle.assetPath != null ? 1.2 : 0.8,
                      ),
                    ),
                    child: Stack(
                      children: [
                        if (qrStyle.assetPath != null)
                          Positioned.fill(
                            child: Image.asset(
                              qrStyle.assetPath!,
                              fit: BoxFit.cover,
                            ),
                          ),
                        if (qrStyle.assetPath != null)
                          Positioned.fill(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.black.withAlpha(70),
                                    Colors.black.withAlpha(32),
                                    Colors.black.withAlpha(110),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                          child: Column(
                            children: [
                              // Lanyard cutout slot
                              Container(
                                width: 48,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: Colors.black,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                              SizedBox(height: 22 + avatarFrame.overflowAt(58)),
                              DrimAvatar(
                                label: title,
                                avatarBytes: avatarBytes,
                                size: 58,
                                onlineDotCutout: DrimColors.surface,
                                finish: finish,
                                frame: avatarFrame,
                                isGroup: isGroup,
                              ),
                              SizedBox(
                                height: 11 + avatarFrame.overflowAt(58) / 2,
                              ),
                              Text(
                                title,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.3,
                                  color: DrimColors.inkPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isGroup
                                    ? l10n.qrGroupLabel
                                    : l10n.qrPersonalLabel,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: DrimColors.inkSecondary,
                                ),
                              ),
                              const SizedBox(height: 20),
                              Stack(
                                alignment: Alignment.center,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: QrImageView(
                                      data: qrUri,
                                      version: QrVersions.auto,
                                      size: 206,
                                      gapless: true,
                                      errorCorrectionLevel:
                                          QrErrorCorrectLevel.H,
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                    child: DrimBrandMark(
                                      size: 32,
                                      accent: finish.accent,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 20),
                              Row(
                                children: [
                                  for (var i = 0; i < 18; i++)
                                    Expanded(
                                      child: Container(
                                        height: 1,
                                        margin: const EdgeInsets.symmetric(
                                          horizontal: 2,
                                        ),
                                        color: Colors.white.withAlpha(28),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Text(
                                qrStyle.assetPath != null
                                    ? 'DrimLink · ${qrStyle.label}'
                                    : 'DrimLink',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.4,
                                  color: qrStyle.assetPath != null
                                      ? qrStyle.badgeTint
                                      : DrimColors.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _savingQr ? null : _saveQrToGallery,
                      icon: _savingQr
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: DrimColors.inkPrimary,
                              ),
                            )
                          : const Icon(Icons.download_rounded, size: 18),
                      label: Text(
                        l10n.qrSaveGallery,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                        backgroundColor: DrimColors.surfaceRaised,
                        foregroundColor: DrimColors.inkPrimary,
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(DrimTokens.radiusPill),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _shareQrImage(title, qrUri),
                      icon: const Icon(Icons.ios_share_rounded, size: 17),
                      label: Text(
                        l10n.qrSharePass,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                        backgroundColor: DrimColors.inkPrimary,
                        foregroundColor: DrimColors.inkOnLight,
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(DrimTokens.radiusPill),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DrimTouchable(
                onTap: () => _copyInviteUri(qrUri),
                semanticLabel: l10n.qrCopyLink,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DrimIconSwap(
                        toggled: _copiedRecently,
                        primaryIcon: Icons.link_rounded,
                        toggledIcon: Icons.check_rounded,
                        toggledColor: finish.accent,
                        size: 16,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _copiedRecently ? l10n.qrCopiedToast : l10n.qrCopyLink,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: DrimColors.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildScannerView(DrimL10n l10n, DrimFinish finish, double gutter) {
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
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
                      width: 224,
                      height: 224,
                      child: CustomPaint(
                        painter: _CornerReticlePainter(color: finish.accent),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 20,
                    right: 20,
                    top: 18,
                    child: Text(
                      l10n.qrScanHint,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: DrimColors.inkPrimary,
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
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: DrimColors.surfaceRaised,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: DrimColors.danger),
                        ),
                        child: Text(
                          _scanError!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13,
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
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: () => _pickQrFromGallery(finish),
                  icon: const Icon(
                    Icons.photo_library_outlined,
                    size: 18,
                    color: DrimColors.inkPrimary,
                  ),
                  label: Text(
                    l10n.qrScanFromPhoto,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                TextButton(
                  onPressed: _pasteFromClipboard,
                  child: Text(
                    l10n.qrPasteLink,
                    style: const TextStyle(
                      fontSize: 14,
                      color: DrimColors.inkSecondary,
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
  final bool selected;
  final VoidCallback onTap;

  const _SegmentButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: reduceMotion ? Duration.zero : DrimTokens.stateTransition,
        curve: DrimTokens.curveOut,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? DrimColors.surfaceHover : Colors.transparent,
          borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? DrimColors.inkPrimary : DrimColors.inkSecondary,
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
    const len = 26.0;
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
  bool shouldRepaint(covariant _CornerReticlePainter oldDelegate) =>
      oldDelegate.color != color;
}
