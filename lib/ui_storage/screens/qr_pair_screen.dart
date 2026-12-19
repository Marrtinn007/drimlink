import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../controller/drim_controller.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';

class QrPairScreen extends StatefulWidget {
  final DrimController controller;
  final int initialTab;

  const QrPairScreen({
    super.key,
    required this.controller,
    this.initialTab = 0,
  });

  @override
  State<QrPairScreen> createState() => _QrPairScreenState();
}

class _QrPairScreenState extends State<QrPairScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  MobileScannerController? _scannerController;
  bool _processingScan = false;
  String? _scanError;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab,
    );
    _tabController.addListener(_onTabChanged);
    if (widget.initialTab == 1) {
      _ensureScanner();
    }
  }

  void _onTabChanged() {
    if (_tabController.index == 1) {
      _ensureScanner();
    }
    if (mounted) setState(() {});
  }

  void _ensureScanner() {
    _scannerController ??= MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
      facing: CameraFacing.back,
    );
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    _scannerController?.dispose();
    super.dispose();
  }

  Future<void> _handleInviteString(String raw) async {
    if (_processingScan) return;
    setState(() {
      _processingScan = true;
      _scanError = null;
    });

    try {
      final PeerContact friend =
          await widget.controller.addFriendFromQrPayload(raw);
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      Navigator.of(context).pop(friend);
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
          _scanError = 'Failed to pair friend: $e';
          _processingScan = false;
        });
      }
    }
  }

  Future<void> _pasteFromClipboard() async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final text = clip?.text?.trim() ?? '';
    if (text.isEmpty) {
      setState(() => _scanError = 'Clipboard is empty.');
      return;
    }
    await _handleInviteString(text);
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.controller.identity!;
    final qrUri = me.toQrInviteUri();

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Offline Key Exchange',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: DrimColors.cyanAccent,
          labelColor: DrimColors.cyanAccent,
          unselectedLabelColor: DrimColors.textSecondary,
          tabs: const [
            Tab(icon: Icon(Icons.qr_code_2_rounded), text: 'My QR Pass'),
            Tab(icon: Icon(Icons.center_focus_strong_rounded), text: 'Scan Friend'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // Tab 1: Display My QR Pass
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: DrimColors.surface,
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(
                          color: DrimColors.cyanAccent.withAlpha(80),
                          width: 1.4,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: DrimColors.cyanAccent.withAlpha(25),
                            blurRadius: 30,
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          Text(
                            me.nickname,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: DrimColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: DrimColors.violetPrimary.withAlpha(45),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              'DrimLink ${me.shortTag}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: DrimColors.cyanAccent,
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: QrImageView(
                              data: qrUri,
                              version: QrVersions.auto,
                              size: 230,
                              gapless: true,
                              errorCorrectionLevel: QrErrorCorrectLevel.M,
                            ),
                          ),
                          const SizedBox(height: 18),
                          const Text(
                            'Ask your friend to scan this QR pass to verify your X25519 public key offline.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.35,
                              color: DrimColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    OutlinedButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: qrUri));
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Copied offline invite URI to clipboard'),
                          ),
                        );
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: DrimColors.textPrimary,
                        side: const BorderSide(color: DrimColors.border),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 13,
                        ),
                      ),
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('Copy Invite URI'),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Tab 2: Camera QR Scanner
          Column(
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (_scannerController != null && _tabController.index == 1)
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
                      const Center(child: CircularProgressIndicator()),
                    // Framing overlay reticle
                    Center(
                      child: Container(
                        width: 250,
                        height: 250,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: DrimColors.cyanAccent,
                            width: 2.5,
                          ),
                        ),
                      ),
                    ),
                    if (_scanError != null)
                      Positioned(
                        left: 20,
                        right: 20,
                        bottom: 20,
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: DrimColors.coralError.withAlpha(230),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            _scanError!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                color: DrimColors.surface,
                child: SafeArea(
                  top: false,
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Point camera at a friend’s DrimLink QR Pass (pair both ways so both devices know each other).',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: DrimColors.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      TextButton.icon(
                        onPressed: _pasteFromClipboard,
                        icon: const Icon(Icons.content_paste_rounded, size: 18),
                        label: const Text('Paste'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
