import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:drimlink_ble/drimlink_ble.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../theme/drim_theme.dart';

/// Interactive avatar layout & crop screen allowing users to pan and pinch-zoom
/// their profile photo cleanly before compressing it for BLE avatar sync.
class AvatarCropScreen extends StatefulWidget {
  final Uint8List sourceBytes;
  final DrimFinish finish;
  final DrimLinkBle platform;

  const AvatarCropScreen({
    super.key,
    required this.sourceBytes,
    required this.finish,
    required this.platform,
  });

  static Future<Uint8List?> open(
    BuildContext context, {
    required Uint8List sourceBytes,
    required DrimFinish finish,
    required DrimLinkBle platform,
  }) {
    return Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => AvatarCropScreen(
          sourceBytes: sourceBytes,
          finish: finish,
          platform: platform,
        ),
      ),
    );
  }

  @override
  State<AvatarCropScreen> createState() => _AvatarCropScreenState();
}

class _AvatarCropScreenState extends State<AvatarCropScreen> {
  final GlobalKey _cropKey = GlobalKey();
  final TransformationController _transformCtrl = TransformationController();
  bool _saving = false;

  @override
  void dispose() {
    _transformCtrl.dispose();
    super.dispose();
  }

  void _resetZoom() {
    HapticFeedback.selectionClick();
    _transformCtrl.value = Matrix4.identity();
  }

  Future<void> _confirmCrop() async {
    if (_saving) return;
    setState(() => _saving = true);
    HapticFeedback.mediumImpact();

    try {
      final boundary = _cropKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) {
        if (mounted) Navigator.of(context).pop(widget.sourceBytes);
        return;
      }
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();

      if (byteData == null) {
        if (mounted) Navigator.of(context).pop(widget.sourceBytes);
        return;
      }
      final pngBytes = byteData.buffer.asUint8List();
      final compressed = await widget.platform.compressImageBytes(
        bytes: pngBytes,
        maxDimension: 180,
        quality: 70,
      );
      if (!mounted) return;
      Navigator.of(context).pop(compressed ?? pngBytes);
    } catch (_) {
      if (mounted) {
        Navigator.of(context).pop(widget.sourceBytes);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final cropSize = (screenW - 48).clamp(240.0, 340.0);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        leading: TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text(
            'ยกเลิก',
            style: TextStyle(color: DrimColors.inkSecondary, fontSize: 15),
          ),
        ),
        leadingWidth: 76,
        centerTitle: true,
        title: const Text(
          'จัดวางรูปโปรไฟล์',
          style: TextStyle(
            fontSize: 16.5,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : _resetZoom,
            child: const Text(
              'รีเซ็ต',
              style: TextStyle(color: DrimColors.inkSecondary, fontSize: 14.5),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          const Spacer(),
          const Text(
            'ลากหรือใช้สองนิ้วซูมเพื่อจัดกรอบ',
            style: TextStyle(
              fontSize: 13.5,
              color: DrimColors.inkMuted,
            ),
          ),
          const SizedBox(height: 22),
          Center(
            child: Stack(
              alignment: Alignment.center,
              children: [
                RepaintBoundary(
                  key: _cropKey,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(cropSize * 0.24),
                    child: SizedBox(
                      width: cropSize,
                      height: cropSize,
                      child: ColoredBox(
                        color: DrimColors.surface,
                        child: InteractiveViewer(
                          transformationController: _transformCtrl,
                          minScale: 1.0,
                          maxScale: 4.5,
                          boundaryMargin: const EdgeInsets.all(180),
                          child: Image.memory(
                            widget.sourceBytes,
                            width: cropSize,
                            height: cropSize,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                IgnorePointer(
                  child: Container(
                    width: cropSize,
                    height: cropSize,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(cropSize * 0.24),
                      border: Border.all(
                        color: Colors.white.withAlpha(190),
                        width: 1.4,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  onPressed: _saving ? null : _confirmCrop,
                  style: FilledButton.styleFrom(
                    backgroundColor: widget.finish.accent,
                    foregroundColor: DrimColors.inkOnLight,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: DrimColors.inkOnLight,
                          ),
                        )
                      : const Text(
                          'ใช้รูปนี้',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
