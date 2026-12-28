import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../theme/drim_theme.dart';

/// Decorates outgoing text/media bubbles with custom patterns, animated holo shimmer,
/// and out-of-frame ornaments (bow/heart, neko ears, VIP crown, starlight sparkles).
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

class _DrimBubbleDecoratorState extends State<DrimBubbleDecorator>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;

  @override
  void initState() {
    super.initState();
    _syncAnim();
  }

  @override
  void didUpdateWidget(covariant DrimBubbleDecorator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.style != widget.style ||
        oldWidget.reduceMotion != widget.reduceMotion) {
      _syncAnim();
    }
  }

  void _syncAnim() {
    if (widget.style.isAnimated && !widget.reduceMotion) {
      _ctrl ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 3400),
      );
      if (!_ctrl!.isAnimating) _ctrl!.repeat();
    } else {
      _ctrl?.stop();
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    final finish = widget.finish;
    final noMotion = widget.reduceMotion || MediaQuery.disableAnimationsOf(context);

    if (style == DrimBubbleStyle.matteClassic) {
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

    Widget buildStyled(double phase) {
      final Color textColor = switch (style) {
        DrimBubbleStyle.matteClassic => finish.bubbleInk,
        DrimBubbleStyle.neonOutline ||
        DrimBubbleStyle.cyberCircuit ||
        DrimBubbleStyle.holoShimmer ||
        DrimBubbleStyle.ribbonHeart ||
        DrimBubbleStyle.catEarFrame ||
        DrimBubbleStyle.crownVip ||
        DrimBubbleStyle.starlightCosmic =>
          DrimColors.inkPrimary,
      };

      final BoxDecoration boxDeco = switch (style) {
        DrimBubbleStyle.neonOutline => BoxDecoration(
            color: const Color(0xFF101312),
            borderRadius: widget.borderRadius,
            border: Border.all(color: finish.accent, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: finish.accent.withAlpha(46),
                blurRadius: 12,
                spreadRadius: 0,
              ),
            ],
          ),
        DrimBubbleStyle.cyberCircuit => BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF0E1B26), Color(0xFF131320)],
            ),
            borderRadius: widget.borderRadius,
            border: Border.all(color: const Color(0x9938BDF8), width: 1.2),
          ),
        DrimBubbleStyle.holoShimmer => BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(-1.2 + phase * 2.4, -1.0),
              end: Alignment(0.6 + phase * 1.4, 1.0),
              colors: const [
                Color(0xFF281945),
                Color(0xFF16324A),
                Color(0xFF331B4A),
              ],
            ),
            borderRadius: widget.borderRadius,
            border: Border.all(color: const Color(0x88C084FC), width: 1.2),
          ),
        DrimBubbleStyle.ribbonHeart => BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF3B1528), Color(0xFF22111D)],
            ),
            borderRadius: widget.borderRadius,
            border: Border.all(color: const Color(0x99F472B6), width: 1.2),
          ),
        DrimBubbleStyle.catEarFrame => BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF10242A), Color(0xFF141822)],
            ),
            borderRadius: widget.borderRadius,
            border: Border.all(color: const Color(0x9922D3EE), width: 1.2),
          ),
        DrimBubbleStyle.crownVip => BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF2D210B), Color(0xFF18130B)],
            ),
            borderRadius: widget.borderRadius,
            border: Border.all(color: const Color(0xBBF59E0B), width: 1.3),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFF59E0B).withAlpha(38),
                blurRadius: 10,
              ),
            ],
          ),
        DrimBubbleStyle.starlightCosmic => BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF1A163B), Color(0xFF101930)],
            ),
            borderRadius: widget.borderRadius,
            border: Border.all(color: const Color(0x99818CF8), width: 1.2),
          ),
        DrimBubbleStyle.matteClassic => BoxDecoration(
            color: finish.bubbleFill,
            borderRadius: widget.borderRadius,
          ),
      };

      final hasTopOrnament = style == DrimBubbleStyle.ribbonHeart ||
          style == DrimBubbleStyle.catEarFrame ||
          style == DrimBubbleStyle.crownVip ||
          style == DrimBubbleStyle.starlightCosmic;

      final Widget bubbleBox = ClipRRect(
        borderRadius: widget.borderRadius,
        child: Stack(
          children: [
            // Inner decorative texture (circuit traces, shimmer beam, stars)
            Positioned.fill(
              child: CustomPaint(
                painter: _BubbleInnerPatternPainter(
                  style: style,
                  accent: finish.accent,
                  phase: noMotion ? 0.25 : phase,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
              child: widget.builder(textColor),
            ),
          ],
        ),
      );

      final Widget framed = Container(
        constraints: BoxConstraints(maxWidth: widget.maxWidth),
        decoration: boxDeco,
        child: bubbleBox,
      );

      if (!hasTopOrnament) return framed;

      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            framed,
            Positioned(
              right: 8,
              top: -9,
              child: IgnorePointer(
                child: _BubbleCornerOrnament(
                  style: style,
                  phase: noMotion ? 0.25 : phase,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final c = _ctrl;
    if (c == null || !style.isAnimated || noMotion) {
      return buildStyled(0.25);
    }
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) => buildStyled(c.value),
    );
  }
}

class _BubbleInnerPatternPainter extends CustomPainter {
  final DrimBubbleStyle style;
  final Color accent;
  final double phase;

  const _BubbleInnerPatternPainter({
    required this.style,
    required this.accent,
    required this.phase,
  });

  @override
  void paint(Canvas canvas, Size size) {
    switch (style) {
      case DrimBubbleStyle.cyberCircuit:
        final p = Paint()
          ..color = const Color(0xFF38BDF8).withAlpha(32)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0;
        final w = size.width;
        final h = size.height;
        canvas.drawPath(
          Path()
            ..moveTo(0, h * 0.35)
            ..lineTo(w * 0.16, h * 0.35)
            ..lineTo(w * 0.24, h * 0.65)
            ..lineTo(w * 0.38, h * 0.65),
          p,
        );
        canvas.drawCircle(
          Offset(w * 0.38, h * 0.65),
          2.2,
          Paint()..color = const Color(0xFF38BDF8).withAlpha(65),
        );
        canvas.drawPath(
          Path()
            ..moveTo(w, h * 0.7)
            ..lineTo(w * 0.84, h * 0.7)
            ..lineTo(w * 0.76, h * 0.32),
          p,
        );

      case DrimBubbleStyle.holoShimmer:
        final bandX = -size.width * 0.4 + (phase * size.width * 1.8);
        final rect = Rect.fromLTWH(bandX, 0, size.width * 0.42, size.height);
        canvas.drawRect(
          rect,
          Paint()
            ..shader = LinearGradient(
              colors: [
                Colors.transparent,
                Colors.white.withAlpha(24),
                const Color(0xFF38BDF8).withAlpha(26),
                Colors.transparent,
              ],
            ).createShader(rect),
        );

      case DrimBubbleStyle.starlightCosmic:
        final twinkle = 0.45 + 0.55 * math.sin(phase * math.pi * 2.0);
        final starPaint = Paint()
          ..color = const Color(0xFFE0E7FF).withAlpha((110 * twinkle).round());
        canvas.drawCircle(Offset(size.width * 0.14, size.height * 0.28), 1.4, starPaint);
        canvas.drawCircle(Offset(size.width * 0.82, size.height * 0.72), 1.6, starPaint);
        canvas.drawCircle(Offset(size.width * 0.55, size.height * 0.22), 1.1, starPaint);

      case DrimBubbleStyle.crownVip:
        final shimmerX = -size.width * 0.3 + (phase * size.width * 1.6);
        final rect = Rect.fromLTWH(shimmerX, 0, size.width * 0.32, size.height);
        canvas.drawRect(
          rect,
          Paint()
            ..shader = LinearGradient(
              colors: [
                Colors.transparent,
                const Color(0xFFFDE047).withAlpha(22),
                Colors.transparent,
              ],
            ).createShader(rect),
        );

      default:
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _BubbleInnerPatternPainter oldDelegate) =>
      oldDelegate.style != style ||
      oldDelegate.phase != phase ||
      oldDelegate.accent != accent;
}

class _BubbleCornerOrnament extends StatelessWidget {
  final DrimBubbleStyle style;
  final double phase;

  const _BubbleCornerOrnament({
    required this.style,
    required this.phase,
  });

  @override
  Widget build(BuildContext context) {
    final bob = math.sin(phase * math.pi * 2.0) * 1.5;
    return Transform.translate(
      offset: Offset(0, bob),
      child: switch (style) {
        DrimBubbleStyle.ribbonHeart => const SizedBox(
            width: 20,
            height: 16,
            child: CustomPaint(painter: _MiniBowPainter()),
          ),
        DrimBubbleStyle.catEarFrame => const SizedBox(
            width: 24,
            height: 14,
            child: CustomPaint(painter: _MiniCatEarsPainter()),
          ),
        DrimBubbleStyle.crownVip => const SizedBox(
            width: 20,
            height: 15,
            child: CustomPaint(painter: _MiniCrownPainter()),
          ),
        DrimBubbleStyle.starlightCosmic => const SizedBox(
            width: 18,
            height: 18,
            child: CustomPaint(painter: _MiniSparklePainter()),
          ),
        _ => const SizedBox.shrink(),
      },
    );
  }
}

class _MiniBowPainter extends CustomPainter {
  const _MiniBowPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final fill = Paint()..color = const Color(0xFFF472B6);
    final left = Path()
      ..moveTo(w * 0.5, h * 0.55)
      ..lineTo(w * 0.08, h * 0.15)
      ..lineTo(w * 0.08, h * 0.92)
      ..close();
    final right = Path()
      ..moveTo(w * 0.5, h * 0.55)
      ..lineTo(w * 0.92, h * 0.15)
      ..lineTo(w * 0.92, h * 0.92)
      ..close();
    canvas.drawPath(left, fill);
    canvas.drawPath(right, fill);
    canvas.drawCircle(
      Offset(w * 0.5, h * 0.55),
      2.8,
      Paint()..color = const Color(0xFFFCE7F3),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _MiniCatEarsPainter extends CustomPainter {
  const _MiniCatEarsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = const Color(0xFF22D3EE)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeJoin = StrokeJoin.round;
    final bg = Paint()..color = const Color(0xFF10242A);

    final l = Path()
      ..moveTo(1, h)
      ..lineTo(4, 1)
      ..lineTo(10, h)
      ..close();
    final r = Path()
      ..moveTo(w - 10, h)
      ..lineTo(w - 4, 1)
      ..lineTo(w - 1, h)
      ..close();
    canvas.drawPath(l, bg);
    canvas.drawPath(l, stroke);
    canvas.drawPath(r, bg);
    canvas.drawPath(r, stroke);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _MiniCrownPainter extends CustomPainter {
  const _MiniCrownPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final p = Path()
      ..moveTo(2, h - 1)
      ..lineTo(1, 3)
      ..lineTo(w * 0.32, h * 0.52)
      ..lineTo(w * 0.5, 1)
      ..lineTo(w * 0.68, h * 0.52)
      ..lineTo(w - 1, 3)
      ..lineTo(w - 2, h - 1)
      ..close();
    canvas.drawPath(p, Paint()..color = const Color(0xFFFDE047));
    canvas.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0xFF0A0A0D),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _MiniSparklePainter extends CustomPainter {
  const _MiniSparklePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.5;
    final r = size.width * 0.44;
    final p = Path()
      ..moveTo(cx, cy - r)
      ..quadraticBezierTo(cx, cy, cx + r, cy)
      ..quadraticBezierTo(cx, cy, cx, cy + r)
      ..quadraticBezierTo(cx, cy, cx - r, cy)
      ..quadraticBezierTo(cx, cy, cx, cy - r)
      ..close();
    canvas.drawPath(p, Paint()..color = const Color(0xFFE0E7FF));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Full-bleed Matte OLED & Animated Chat Wallpaper backdrop (zero text interference).
class DrimChatWallpaperBackdrop extends StatefulWidget {
  final DrimChatWallpaper wallpaper;
  final Color accent;
  final bool reduceMotion;

  const DrimChatWallpaperBackdrop({
    super.key,
    required this.wallpaper,
    required this.accent,
    this.reduceMotion = false,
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
    _sync();
  }

  @override
  void didUpdateWidget(covariant DrimChatWallpaperBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.wallpaper != widget.wallpaper ||
        oldWidget.reduceMotion != widget.reduceMotion) {
      _sync();
    }
  }

  void _sync() {
    if (widget.wallpaper.isAnimated && !widget.reduceMotion) {
      _ctrl ??= AnimationController(
        vsync: this,
        duration: const Duration(seconds: 12),
      );
      if (!_ctrl!.isAnimating) _ctrl!.repeat();
    } else {
      _ctrl?.stop();
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.wallpaper == DrimChatWallpaper.pureOled) {
      return const ColoredBox(color: DrimColors.canvas);
    }

    final noMotion =
        widget.reduceMotion || MediaQuery.disableAnimationsOf(context);
    final c = _ctrl;

    if (c == null || !widget.wallpaper.isAnimated || noMotion) {
      return RepaintBoundary(
        child: CustomPaint(
          painter: _ChatWallpaperPainter(
            wallpaper: widget.wallpaper,
            accent: widget.accent,
            phase: 0.18,
          ),
          child: const SizedBox.expand(),
        ),
      );
    }

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: c,
        builder: (context, _) => CustomPaint(
          painter: _ChatWallpaperPainter(
            wallpaper: widget.wallpaper,
            accent: widget.accent,
            phase: c.value,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _ChatWallpaperPainter extends CustomPainter {
  final DrimChatWallpaper wallpaper;
  final Color accent;
  final double phase;

  const _ChatWallpaperPainter({
    required this.wallpaper,
    required this.accent,
    required this.phase,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = DrimColors.canvas);
    final w = size.width;
    final h = size.height;

    switch (wallpaper) {
      case DrimChatWallpaper.pureOled:
        break;

      case DrimChatWallpaper.topoMesh:
        final line = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9
          ..color = accent.withAlpha(24);
        for (var i = 0; i < 9; i++) {
          final baseY = (h / 9) * i + 20;
          final path = Path()..moveTo(0, baseY);
          for (double x = 0; x <= w; x += 28) {
            final y = baseY +
                math.sin((x / w) * math.pi * 2.5 + i * 0.9) * 22 +
                math.cos((x / w) * math.pi * 4.0 - i) * 8;
            path.lineTo(x, y);
          }
          canvas.drawPath(path, line);
        }

      case DrimChatWallpaper.starfieldDrift:
        canvas.drawRect(
          Offset.zero & size,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF070914), Color(0xFF03040A), Color(0xFF000000)],
            ).createShader(Offset.zero & size),
        );
        for (var i = 0; i < 42; i++) {
          final seedX = ((i * 73 + 19) % 100) / 100.0;
          final seedY = ((i * 41 + 7) % 100) / 100.0;
          final speed = (i % 3 == 0) ? 1.0 : 0.5;
          final y = ((seedY + phase * speed) % 1.0) * h;
          final x = seedX * w;
          final twinkle =
              0.35 + 0.65 * math.sin((phase * math.pi * 4) + i * 1.3).abs();
          final radius = (i % 5 == 0) ? 1.7 : 1.0;
          canvas.drawCircle(
            Offset(x, y),
            radius,
            Paint()..color = const Color(0xFFE2E8F0).withAlpha((155 * twinkle).round()),
          );
        }

      case DrimChatWallpaper.cyberGrid:
        final p = Paint()
          ..color = const Color(0xFF38BDF8).withAlpha(22)
          ..strokeWidth = 0.8;
        const step = 34.0;
        for (double x = 0; x < w; x += step) {
          canvas.drawLine(Offset(x, 0), Offset(x, h), p);
        }
        for (double y = 0; y < h; y += step) {
          canvas.drawLine(Offset(0, y), Offset(w, y), p);
        }
        // Subtle glow wash at top-right
        canvas.drawCircle(
          Offset(w * 0.85, h * 0.14),
          w * 0.55,
          Paint()
            ..shader = RadialGradient(
              colors: [
                const Color(0xFF0A84FF).withAlpha(32),
                Colors.transparent,
              ],
            ).createShader(
              Rect.fromCircle(center: Offset(w * 0.85, h * 0.14), radius: w * 0.55),
            ),
        );

      case DrimChatWallpaper.auroraNight:
        final driftX = math.sin(phase * math.pi * 2.0) * (w * 0.16);
        final driftY = math.cos(phase * math.pi * 2.0) * (h * 0.06);
        final c1 = Offset(w * 0.25 + driftX, h * 0.22 + driftY);
        final c2 = Offset(w * 0.78 - driftX, h * 0.45 - driftY);
        final c3 = Offset(w * 0.45 + driftX * 0.6, h * 0.76 + driftY);
        canvas.drawCircle(
          c1,
          w * 0.65,
          Paint()
            ..shader = RadialGradient(
              colors: [const Color(0xFF7C3AED).withAlpha(46), Colors.transparent],
            ).createShader(Rect.fromCircle(center: c1, radius: w * 0.65)),
        );
        canvas.drawCircle(
          c2,
          w * 0.60,
          Paint()
            ..shader = RadialGradient(
              colors: [const Color(0xFF06B6D4).withAlpha(40), Colors.transparent],
            ).createShader(Rect.fromCircle(center: c2, radius: w * 0.60)),
        );
        canvas.drawCircle(
          c3,
          w * 0.55,
          Paint()
            ..shader = RadialGradient(
              colors: [const Color(0xFF10B981).withAlpha(28), Colors.transparent],
            ).createShader(Rect.fromCircle(center: c3, radius: w * 0.55)),
        );

      case DrimChatWallpaper.neonRain:
        for (var i = 0; i < 24; i++) {
          final x = ((i * 53 + 11) % 100) / 100.0 * w;
          final speed = 1.0 + (i % 3) * 0.5;
          final y = (((i * 29) / 100.0 + phase * speed) % 1.2) * h - 60;
          final len = 36.0 + (i % 4) * 14.0;
          final col = i.isEven ? const Color(0xFF22D3EE) : accent;
          canvas.drawLine(
            Offset(x, y),
            Offset(x, y + len),
            Paint()
              ..strokeWidth = 1.2
              ..strokeCap = StrokeCap.round
              ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, col.withAlpha(70)],
              ).createShader(Rect.fromLTWH(x - 1, y, 2, len)),
          );
        }

      case DrimChatWallpaper.sakuraNight:
        canvas.drawCircle(
          Offset(w * 0.8, h * 0.18),
          w * 0.6,
          Paint()
            ..shader = RadialGradient(
              colors: [const Color(0xFFF472B6).withAlpha(28), Colors.transparent],
            ).createShader(
              Rect.fromCircle(center: Offset(w * 0.8, h * 0.18), radius: w * 0.6),
            ),
        );
        for (var i = 0; i < 18; i++) {
          final startX = ((i * 61 + 13) % 100) / 100.0;
          final startY = ((i * 37 + 5) % 100) / 100.0;
          final y = ((startY + phase) % 1.0) * h;
          final x = (startX * w) + math.sin((phase * math.pi * 2) + i) * 18;
          canvas.save();
          canvas.translate(x, y);
          canvas.rotate(phase * math.pi * 2 + i);
          final petal = Path()
            ..moveTo(-5, 0)
            ..quadraticBezierTo(0, -3.5, 5, 0)
            ..quadraticBezierTo(0, 3.5, -5, 0);
          canvas.drawPath(
            petal,
            Paint()..color = const Color(0xFFF9A8D4).withAlpha(90),
          );
          canvas.restore();
        }

      case DrimChatWallpaper.hexMatrix:
        const r = 24.0;
        final dx = r * 1.5;
        final dy = r * math.sqrt(3);
        final hexPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8
          ..color = const Color(0xFF10B981).withAlpha(24);
        for (var col = 0; col * dx < w + r; col++) {
          for (var row = 0; row * dy < h + r; row++) {
            final cx = col * dx;
            final cy = row * dy + (col.isOdd ? dy / 2 : 0);
            final p = Path();
            for (var k = 0; k < 6; k++) {
              final ang = (math.pi / 3) * k;
              final px = cx + r * math.cos(ang);
              final py = cy + r * math.sin(ang);
              if (k == 0) {
                p.moveTo(px, py);
              } else {
                p.lineTo(px, py);
              }
            }
            p.close();
            canvas.drawPath(p, hexPaint);
          }
        }
    }
  }

  @override
  bool shouldRepaint(covariant _ChatWallpaperPainter oldDelegate) =>
      oldDelegate.wallpaper != wallpaper ||
      oldDelegate.phase != phase ||
      oldDelegate.accent != accent;
}
