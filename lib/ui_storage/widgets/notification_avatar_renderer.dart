import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/drim_theme.dart';

/// Composites a friend's circular profile photo together with their equipped
/// Spark [DrimAvatarFrame] (single 3D PNG, gradient halo, or multi-piece frame)
/// into a crisp `192x192` transparent PNG for rich local notifications.
///
/// Returns `null` when the friend has no avatar photo so the OS keeps showing
/// the standard DrimLink app icon.
class DrimNotificationAvatarRenderer {
  static const int _canvasSize = 192;
  static const int _maxCacheEntries = 24;
  static final Map<String, Uint8List> _cache = {};

  static Future<Uint8List?> renderFramedAvatarPng({
    required Uint8List? avatarBytes,
    required DrimAvatarFrame frame,
  }) async {
    if (avatarBytes == null || avatarBytes.isEmpty) return null;

    final key = _cacheKey(avatarBytes, frame);
    final cached = _cache[key];
    if (cached != null) return cached;

    ui.Image? avatarImg;
    final loadedExtra = <ui.Image>[];
    try {
      avatarImg = await _decodeBytes(avatarBytes, targetWidth: 160);
      if (avatarImg == null) return null;

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(
        recorder,
        const Rect.fromLTWH(0, 0, _canvasSize * 1.0, _canvasSize * 1.0),
      );
      const cx = _canvasSize / 2.0;
      const cy = _canvasSize / 2.0;

      final hasArtFrame =
          frame != DrimAvatarFrame.none && frame.assetPath != null;
      final hasHaloFrame = frame != DrimAvatarFrame.none &&
          frame.assetPath == null &&
          frame.colors.length >= 2;

      // Reserve enough outer breathing room so 3D frames & multi-piece charms are never clipped!
      final effectiveScale =
          frame.pieces.isNotEmpty ? 1.88 : (hasArtFrame ? frame.artScale : 1.0);
      final avatarDiameter = hasArtFrame
          ? (_canvasSize / effectiveScale).clamp(84.0, 128.0)
          : (hasHaloFrame ? _canvasSize * 0.80 : _canvasSize * 0.94);

      if (hasHaloFrame) {
        final ringRadius = _canvasSize * 0.46;
        final ringPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 10.0
          ..shader = SweepGradient(
            colors: [...frame.colors, frame.colors.first],
          ).createShader(
            Rect.fromCircle(center: const Offset(cx, cy), radius: ringRadius),
          );
        canvas.drawCircle(const Offset(cx, cy), ringRadius, ringPaint);
      }

      // Draw circular-cropped friend avatar cleanly centered
      final photoDiameter = hasArtFrame ? avatarDiameter * 0.94 : avatarDiameter;
      final photoRect = Rect.fromCenter(
        center: const Offset(cx, cy),
        width: photoDiameter,
        height: photoDiameter,
      );
      canvas.save();
      canvas.clipPath(Path()..addOval(photoRect));
      paintImage(
        canvas: canvas,
        rect: photoRect,
        image: avatarImg,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
      );
      canvas.restore();

      // Overlay base 3D frame ring PNG
      if (hasArtFrame) {
        final frameImg = await _decodeAsset(frame.assetPath!);
        if (frameImg != null) {
          loadedExtra.add(frameImg);
          final artExtent = avatarDiameter * frame.artScale;
          final artRect = Rect.fromCenter(
            center: const Offset(cx, cy),
            width: artExtent,
            height: artExtent,
          );
          paintImage(
            canvas: canvas,
            rect: artRect,
            image: frameImg,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
          );
        }

        // Overlay multi-piece animated frame charms in their resting pose
        for (final piece in frame.pieces) {
          final pImg = await _decodeAsset(piece.assetPath);
          if (pImg == null) continue;
          loadedExtra.add(pImg);
          final pSize = avatarDiameter * piece.sizeRatio;
          final pRect = Rect.fromCenter(
            center: Offset(
              cx + piece.dx * avatarDiameter,
              cy + piece.dy * avatarDiameter,
            ),
            width: pSize,
            height: pSize,
          );
          paintImage(
            canvas: canvas,
            rect: pRect,
            image: pImg,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
          );
        }
      }

      final picture = recorder.endRecording();
      final outImg = await picture.toImage(_canvasSize, _canvasSize);
      loadedExtra.add(outImg);
      final byteData = await outImg.toByteData(format: ui.ImageByteFormat.png);
      picture.dispose();
      if (byteData == null) return null;

      final png = byteData.buffer.asUint8List();
      if (_cache.length >= _maxCacheEntries) {
        _cache.remove(_cache.keys.first);
      }
      _cache[key] = png;
      return png;
    } catch (_) {
      return null;
    } finally {
      avatarImg?.dispose();
      for (final img in loadedExtra) {
        img.dispose();
      }
    }
  }

  static String _cacheKey(Uint8List bytes, DrimAvatarFrame frame) {
    final len = bytes.length;
    final h = len > 0 ? bytes[0] : 0;
    final m = len > 2 ? bytes[len ~/ 2] : 0;
    final t = len > 0 ? bytes[len - 1] : 0;
    return '${frame.id}:$len:$h:$m:$t';
  }

  static Future<ui.Image?> _decodeBytes(
    Uint8List bytes, {
    int? targetWidth,
  }) async {
    try {
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: targetWidth,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    } catch (_) {
      return null;
    }
  }

  static Future<ui.Image?> _decodeAsset(String assetPath) async {
    try {
      final data = await rootBundle.load(assetPath);
      return _decodeBytes(data.buffer.asUint8List(), targetWidth: 200);
    } catch (_) {
      return null;
    }
  }
}
