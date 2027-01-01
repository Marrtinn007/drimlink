import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui show Image, ImageFilter;
import 'package:flutter/material.dart';

import '../theme/drim_theme.dart';
import 'idle_motion.dart';

/// Unified one-piece 9-slice bubble decorator (100% original DrimLink designs).
///
/// Renders each sculpted `300x150` (@3x) bubble PNG using explicit 9-patch
/// `canvas.drawImageRect` slicing (bypassing iOS Impeller's `drawImageNine` scale
/// bug!) so the entire frame stretches pixel-perfectly from tiny 1-word replies
/// up to multi-line paragraphs with zero seams and zero floating stickers.
class DrimBubbleDecorator extends StatefulWidget {
  final DrimBubbleStyle style;
  final DrimFinish finish;
  final BorderRadius borderRadius;
  final double maxWidth;
  final bool reduceMotion;
  final Widget Function(Color textColor) builder;

  const DrimBubbleDecorator({
    super.key,
    required this.style,
    required this.finish,
    required this.borderRadius,
    required this.maxWidth,
    this.reduceMotion = false,
    required this.builder,
  });

  @override
  State<DrimBubbleDecorator> createState() => _DrimBubbleDecoratorState();
}

class _DrimBubbleDecoratorState extends State<DrimBubbleDecorator> {
  static final Map<String, ui.Image> _decodedCache = {};
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    _resolveAsset();
  }

  @override
  void didUpdateWidget(covariant DrimBubbleDecorator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.style.bubbleAsset != widget.style.bubbleAsset) {
      _resolveAsset();
    }
  }

  void _resolveAsset() {
    _detachStream();
    final asset = widget.style.bubbleAsset;
    if (asset == null) {
      _image = null;
      return;
    }
    final cached = _decodedCache[asset];
    if (cached != null) {
      _image = cached;
      return;
    }
    final provider = AssetImage(asset);
    final stream = provider.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (ImageInfo info, bool _) {
        _decodedCache[asset] = info.image;
        if (mounted && widget.style.bubbleAsset == asset) {
          setState(() => _image = info.image);
        }
      },
      onError: (_, __) {},
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  void _detachStream() {
    if (_stream != null && _listener != null) {
      _stream!.removeListener(_listener!);
    }
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _detachStream();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    final finish = widget.finish;
    final asset = style.bubbleAsset;

    if (style == DrimBubbleStyle.matteClassic || asset == null) {
      return Container(
        constraints: BoxConstraints(maxWidth: widget.maxWidth),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
        decoration: BoxDecoration(
          color: finish.bubbleFill,
          borderRadius: widget.borderRadius,
        ),
        child: widget.builder(finish.bubbleInk),
      );
    }

    final safeMaxW = math.max(96.0, widget.maxWidth);
    final decoded = _image ?? _decodedCache[asset];

    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: 74,
        minHeight: 46,
        maxWidth: safeMaxW,
      ),
      child: CustomPaint(
        painter: decoded != null
            ? _NineSliceBubblePainter(image: decoded)
            : _NineSliceFallbackPainter(tint: style.previewTint),
        child: Padding(
          padding: style.contentPadding,
          child: Center(
            widthFactor: 1.0,
            heightFactor: 1.0,
            child: widget.builder(style.textColor),
          ),
        ),
      ),
    );
  }
}

/// Impeller-safe explicit 9-slice renderer using 9 `canvas.drawImageRect` calls.
/// Source PNGs are `300x150` (@3x) with stretchable center band `x=[108..192], y=[60..90]`.
class _NineSliceBubblePainter extends CustomPainter {
  final ui.Image image;

  const _NineSliceBubblePainter({required this.image});

  static const double _srcL = 108.0;
  static const double _srcR = 192.0;
  static const double _srcT = 60.0;
  static const double _srcB = 90.0;
  static const double _scale = 3.0;

  @override
  void paint(Canvas canvas, Size size) {
    final sw = image.width.toDouble();
    final sh = image.height.toDouble();
    if (sw <= 0 || sh <= 0 || size.width <= 0 || size.height <= 0) return;

    // Logical corner cap dimensions (shrink proportionally only if container is smaller than caps)
    final rawCapL = _srcL / _scale; // 36.0 lp
    final rawCapR = (sw - _srcR) / _scale; // 36.0 lp
    final rawCapT = _srcT / _scale; // 20.0 lp
    final rawCapB = (sh - _srcB) / _scale; // 20.0 lp

    final hScale = size.width < (rawCapL + rawCapR)
        ? size.width / (rawCapL + rawCapR)
        : 1.0;
    final vScale = size.height < (rawCapT + rawCapB)
        ? size.height / (rawCapT + rawCapB)
        : 1.0;

    final dl = rawCapL * hScale;
    final dr = rawCapR * hScale;
    final dt = rawCapT * vScale;
    final db = rawCapB * vScale;

    final dx1 = dl;
    final dx2 = math.max(dx1, size.width - dr);
    final dy1 = dt;
    final dy2 = math.max(dy1, size.height - db);

    final sx = [0.0, _srcL, _srcR, sw];
    final sy = [0.0, _srcT, _srcB, sh];
    final dx = [0.0, dx1, dx2, size.width];
    final dy = [0.0, dy1, dy2, size.height];

    final paint = Paint()..filterQuality = FilterQuality.medium;

    for (var row = 0; row < 3; row++) {
      final dstTop = dy[row];
      final dstBot = dy[row + 1];
      if (dstBot <= dstTop) continue;
      final srcTop = sy[row];
      final srcBot = sy[row + 1];
      for (var col = 0; col < 3; col++) {
        final dstLeft = dx[col];
        final dstRight = dx[col + 1];
        if (dstRight <= dstLeft) continue;
        final srcLeft = sx[col];
        final srcRight = sx[col + 1];
        canvas.drawImageRect(
          image,
          Rect.fromLTRB(srcLeft, srcTop, srcRight, srcBot),
          Rect.fromLTRB(dstLeft, dstTop, dstRight, dstBot),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _NineSliceBubblePainter oldDelegate) =>
      oldDelegate.image != image;
}

/// Instant fallback while the tiny 8 KB PNG decodes on its very first frame.
class _NineSliceFallbackPainter extends CustomPainter {
  final Color tint;

  const _NineSliceFallbackPainter({required this.tint});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(8, 8, math.max(0, size.width - 16), math.max(0, size.height - 16));
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(18));
    canvas.drawRRect(rrect, Paint()..color = const Color(0xFF141820));
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = tint.withAlpha(180)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
  }

  @override
  bool shouldRepaint(covariant _NineSliceFallbackPainter oldDelegate) =>
      oldDelegate.tint != tint;
}

/// Renders Dark Luxury Illustrated OLED, Custom Album Photo, & Animated Chat Wallpapers
/// cleanly behind the message list (with optional live Gaussian Blur + Brightness Dimmer).
class DrimChatWallpaperBackdrop extends StatefulWidget {
  final DrimChatWallpaper wallpaper;
  final Color accent;
  final bool reduceMotion;
  final bool compact;
  final bool blurEnabled;
  final double dimLevel;
  final String? customImagePath;

  const DrimChatWallpaperBackdrop({
    super.key,
    required this.wallpaper,
    required this.accent,
    this.reduceMotion = false,
    this.compact = false,
    this.blurEnabled = false,
    this.dimLevel = 0.0,
    this.customImagePath,
  });

  @override
  State<DrimChatWallpaperBackdrop> createState() =>
      _DrimChatWallpaperBackdropState();
}

class _DrimChatWallpaperBackdropState extends State<DrimChatWallpaperBackdrop>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;

  @override
  void initState() {
    super.initState();
    IdleMotion.isQuiet.addListener(_syncAnim);
    _syncAnim();
  }

  @override
  void didUpdateWidget(covariant DrimChatWallpaperBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.wallpaper != widget.wallpaper ||
        oldWidget.reduceMotion != widget.reduceMotion ||
        oldWidget.customImagePath != widget.customImagePath) {
      _syncAnim();
    }
  }

  void _syncAnim() {
    final hasCustom = widget.customImagePath != null &&
        widget.customImagePath!.isNotEmpty;
    if (!hasCustom && widget.wallpaper.isAnimated && !widget.reduceMotion &&
        !IdleMotion.isQuiet.value) {
      _ctrl ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 12000),
      );
      if (!_ctrl!.isAnimating) _ctrl!.repeat();
    } else {
      _ctrl?.stop();
    }
  }

  @override
  void dispose() {
    IdleMotion.isQuiet.removeListener(_syncAnim);
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final customPath = widget.customImagePath;
    final hasCustom = customPath != null &&
        customPath.isNotEmpty &&
        File(customPath).existsSync();
    final wall = widget.wallpaper;

    if (!hasCustom && wall == DrimChatWallpaper.pureOled) {
      return const ColoredBox(color: DrimColors.canvas);
    }

    final noMotion =
        widget.reduceMotion || MediaQuery.disableAnimationsOf(context);
    final c = _ctrl;
    final asset = wall.assetPath;

    Widget baseImage;
    if (hasCustom) {
      baseImage = Image.file(
        File(customPath),
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => const ColoredBox(color: DrimColors.canvas),
      );
    } else if (asset != null) {
      baseImage = Image.asset(
        asset,
        fit: BoxFit.cover,
        // Frame top sky (moon, fireworks, aurora, eclipse) cleanly in compact shop cards!
        alignment: widget.compact ? Alignment.topCenter : Alignment.center,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => ColoredBox(color: wall.swatch),
      );
    } else {
      baseImage = ColoredBox(color: wall.swatch);
    }

    if (widget.blurEnabled) {
      final sigma = widget.compact ? 6.0 : 16.0;
      baseImage = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: baseImage,
      );
    }

    Widget buildMotionOverlay(double phase) {
      return CustomPaint(
        painter: _WallpaperMotionPainter(
          wallpaper: wall,
          accent: widget.accent,
          phase: phase,
          compact: widget.compact,
        ),
        child: const SizedBox.expand(),
      );
    }

    final dimAlpha = (widget.dimLevel.clamp(0.0, 0.72) * 255).round();

    return RepaintBoundary(
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: hasCustom ? DrimColors.canvas : wall.swatch),
            baseImage,
            if (!hasCustom)
              if (c == null || !wall.isAnimated || noMotion)
                buildMotionOverlay(0.28)
              else
                AnimatedBuilder(
                  animation: c,
                  builder: (context, _) => buildMotionOverlay(c.value),
                ),
            if (dimAlpha > 0)
              ColoredBox(color: Colors.black.withAlpha(dimAlpha)),
          ],
        ),
      ),
    );
  }
}

class _WallpaperMotionPainter extends CustomPainter {
  final DrimChatWallpaper wallpaper;
  final Color accent;
  final double phase;
  final bool compact;

  const _WallpaperMotionPainter({
    required this.wallpaper,
    required this.accent,
    required this.phase,
    required this.compact,
  });

  @override
  void paint(Canvas canvas, Size size) {
    switch (wallpaper) {
      case DrimChatWallpaper.pureOled:
        break;
      case DrimChatWallpaper.topoMesh:
        _paintTopo(canvas, size);
      case DrimChatWallpaper.winterSnow:
      case DrimChatWallpaper.snowyOnsen:
        _paintSnowfall(canvas, size);
      case DrimChatWallpaper.newYearEve:
        _paintFireworks(canvas, size);
      case DrimChatWallpaper.sakuraNight:
        _paintSakura(canvas, size);
      case DrimChatWallpaper.auroraNight:
        _paintAuroraShimmer(canvas, size);
      case DrimChatWallpaper.crimsonEclipse:
        _paintEmbers(canvas, size);
      case DrimChatWallpaper.cyberGrid:
      case DrimChatWallpaper.neonRainAlley:
        _paintNeonRain(canvas, size);
      case DrimChatWallpaper.jellyfishTide:
      case DrimChatWallpaper.starlightCamp:
      case DrimChatWallpaper.origamiSky:
      case DrimChatWallpaper.cloudCitadel:
      case DrimChatWallpaper.deepNebula:
      case DrimChatWallpaper.moonlitSea:
      case DrimChatWallpaper.velvetPrism:
        _paintAuroraShimmer(canvas, size);
      case DrimChatWallpaper.lanternAlley:
      case DrimChatWallpaper.rainyGreenhouse:
      case DrimChatWallpaper.twilightPier:
      case DrimChatWallpaper.matchaMorning:
      case DrimChatWallpaper.velvetDunes:
      case DrimChatWallpaper.kyotoBamboo:
      case DrimChatWallpaper.lofiRooftop:
      case DrimChatWallpaper.midnightLibrary:
      case DrimChatWallpaper.midnightKoi:
        break;
    }
  }

  void _paintTopo(Canvas canvas, Size size) {
    final p = Paint()
      ..color = accent.withAlpha(24)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    final rows = compact ? 5 : 10;
    for (var i = 0; i < rows; i++) {
      final baseY = (i + 0.5) * (size.height / rows);
      final path = Path()..moveTo(0, baseY);
      for (var x = 0.0; x <= size.width; x += 26) {
        final wave = math.sin((x / size.width) * math.pi * 2.5 + i * 0.9) *
            (compact ? 10.0 : 22.0);
        path.lineTo(x, baseY + wave);
      }
      canvas.drawPath(path, p);
    }
  }

  void _paintSnowfall(Canvas canvas, Size size) {
    final count = compact ? 16 : 36;
    for (var i = 0; i < count; i++) {
      final seed = (i * 0.6180339) % 1.0;
      final speed = 1.0 + (i % 3) * 0.4;
      final y = ((seed + phase * speed) % 1.0) * size.height;
      final bx = ((i * 73.17) % 100.0) / 100.0 * size.width;
      final x = (bx + math.sin(phase * math.pi * 4.0 + i) * 12) % size.width;
      final r = (compact ? 1.1 : 1.5) + (i % 4) * 0.6;
      final al = 65 + (i % 4) * 32;
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()..color = const Color(0xFFE0F2FE).withAlpha(al),
      );
    }
  }

  void _paintFireworks(Canvas canvas, Size size) {
    final bursts = [
      (
        x: size.width * 0.28,
        y: size.height * 0.17,
        r: compact ? 18.0 : 48.0,
        off: 0.0,
        col: const Color(0xFFFCD34D),
      ),
      (
        x: size.width * 0.76,
        y: size.height * 0.22,
        r: compact ? 15.0 : 38.0,
        off: 0.45,
        col: const Color(0xFFF472B6),
      ),
    ];
    for (final b in bursts) {
      final t = ((phase * 3.0) + b.off) % 1.0;
      final expand = Curves.easeOutCubic.transform(t.clamp(0.0, 0.85) / 0.85);
      final fade = t < 0.2 ? t / 0.2 : (1.0 - ((t - 0.2) / 0.8)).clamp(0.0, 1.0);
      final al = (fade * 175).round().clamp(0, 200);
      if (al < 6) continue;
      final rays = compact ? 12 : 16;
      for (var i = 0; i < rays; i++) {
        final ang = (i / rays) * math.pi * 2.0;
        final len = b.r * expand;
        final ex = b.x + math.cos(ang) * len;
        final ey = b.y + math.sin(ang) * len + expand * expand * 6;
        canvas.drawCircle(
          Offset(ex, ey),
          compact ? 1.1 : 1.6,
          Paint()..color = b.col.withAlpha(al),
        );
      }
    }
    final sparks = compact ? 10 : 22;
    for (var i = 0; i < sparks; i++) {
      final x = ((i * 63.7) % 100.0) / 100.0 * size.width;
      final y = (1.0 - (((i * 0.37) + phase * 1.3) % 1.0)) * size.height;
      final tw = 0.4 + 0.6 * math.sin(phase * math.pi * 8.0 + i);
      canvas.drawCircle(
        Offset(x, y),
        compact ? 1.0 : 1.5,
        Paint()..color = const Color(0xFFFDE68A).withAlpha((tw * 130).round()),
      );
    }
  }

  void _paintSakura(Canvas canvas, Size size) {
    final count = compact ? 10 : 22;
    for (var i = 0; i < count; i++) {
      final progress = ((i * 0.531) + phase * (0.9 + (i % 3) * 0.25)) % 1.0;
      final y = progress * (size.height + 24) - 12;
      final startX = ((i * 67.3) % 100.0) / 100.0 * size.width;
      final x = (startX +
              math.sin(progress * math.pi * 3.0 + i) * 24 +
              progress * 32) %
          size.width;
      final pw = (compact ? 5.0 : 8.5) + (i % 3) * 1.5;
      final ph = pw * 0.58;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(progress * math.pi * 2.5 + i);
      final petal = Path()
        ..moveTo(-pw / 2, 0)
        ..quadraticBezierTo(0, -ph, pw / 2, 0)
        ..quadraticBezierTo(0, ph, -pw / 2, 0);
      canvas.drawPath(
        petal,
        Paint()..color = const Color(0xFFF9A8D4).withAlpha(110),
      );
      canvas.restore();
    }
  }

  void _paintAuroraShimmer(Canvas canvas, Size size) {
    final drift = math.sin(phase * math.pi * 2.0);
    final c = Offset(size.width * (0.5 + drift * 0.18), size.height * 0.22);
    canvas.drawCircle(
      c,
      size.width * 0.65,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF34D399).withAlpha(24),
            const Color(0xFF8B5CF6).withAlpha(16),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: c, radius: size.width * 0.65)),
    );
  }

  void _paintEmbers(Canvas canvas, Size size) {
    final count = compact ? 12 : 24;
    for (var i = 0; i < count; i++) {
      final t = ((i * 0.413) + phase * (1.2 + (i % 3) * 0.3)) % 1.0;
      final y = size.height * (1.0 - t);
      final x = (((i * 83.7) % 100.0) / 100.0 * size.width) +
          math.sin(t * math.pi * 4.0 + i) * 10;
      final fade = (1.0 - t) * (t < 0.15 ? t / 0.15 : 1.0);
      canvas.drawCircle(
        Offset(x, y),
        (compact ? 1.1 : 1.8),
        Paint()..color = const Color(0xFFFF7A45).withAlpha((fade * 160).round()),
      );
    }
  }

  void _paintNeonRain(Canvas canvas, Size size) {
    final count = compact ? 10 : 18;
    for (var i = 0; i < count; i++) {
      final x = ((i + 0.5) / count) * size.width;
      final y = (((i * 0.479) + phase * (2.2 + (i % 3) * 0.6)) % 1.0) *
              (size.height + 50) -
          25;
      final len = (compact ? 18.0 : 38.0) + (i % 3) * 12.0;
      final col = i.isEven ? const Color(0xFF22D3EE) : const Color(0xFFC084FC);
      canvas.drawLine(
        Offset(x, y),
        Offset(x, y + len),
        Paint()
          ..strokeWidth = 1.2
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, col.withAlpha(82)],
          ).createShader(Rect.fromLTWH(x - 1, y, 2, len)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WallpaperMotionPainter oldDelegate) =>
      oldDelegate.wallpaper != wallpaper ||
      oldDelegate.phase != phase ||
      oldDelegate.accent != accent;
}
