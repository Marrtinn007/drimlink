import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../theme/drim_theme.dart';
import 'idle_motion.dart';

/// Full-app Living Theme ambient layer rendered smoothly behind Home, Nearby,
/// Profile, Spark Shop, and theme preview cards.
///
/// Renders each theme's atmospheric sky glow, delicate UI corner ornaments
/// (frosted snowflakes, golden New Year filigree, cyber HUD brackets, sakura twigs),
/// and gentle OLED-friendly animated particles (snowfall, fireworks, drifting petals,
/// aurora waves, rising embers, neon rain, gold dust, fireflies).
class DrimThemeAtmosphere extends StatefulWidget {
  final DrimFinish finish;
  final bool reduceMotion;
  final bool compact;
  final double intensity;

  const DrimThemeAtmosphere({
    super.key,
    required this.finish,
    this.reduceMotion = false,
    this.compact = false,
    this.intensity = 1.0,
  });

  @override
  State<DrimThemeAtmosphere> createState() => _DrimThemeAtmosphereState();
}

class _DrimThemeAtmosphereState extends State<DrimThemeAtmosphere>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;

  @override
  void initState() {
    super.initState();
    IdleMotion.isQuiet.addListener(_syncAnim);
    _syncAnim();
  }

  @override
  void didUpdateWidget(covariant DrimThemeAtmosphere oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.finish != widget.finish ||
        oldWidget.reduceMotion != widget.reduceMotion) {
      _syncAnim();
    }
  }

  void _syncAnim() {
    if (widget.finish.isAnimated && !widget.reduceMotion &&
        !IdleMotion.isQuiet.value) {
      _ctrl ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 14000),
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
    final noMotion =
        widget.reduceMotion || MediaQuery.disableAnimationsOf(context);
    final c = _ctrl;

    Widget paintAt(double phase) {
      return RepaintBoundary(
        child: IgnorePointer(
          child: CustomPaint(
            painter: _ThemeAtmospherePainter(
              finish: widget.finish,
              phase: phase,
              compact: widget.compact,
              intensity: widget.intensity,
            ),
            child: const SizedBox.expand(),
          ),
        ),
      );
    }

    if (c == null || !widget.finish.isAnimated || noMotion) {
      return paintAt(0.28);
    }
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) => paintAt(c.value),
    );
  }
}

class _ThemeAtmospherePainter extends CustomPainter {
  final DrimFinish finish;
  final double phase;
  final bool compact;
  final double intensity;

  const _ThemeAtmospherePainter({
    required this.finish,
    required this.phase,
    required this.compact,
    required this.intensity,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Rich vertical velvet atmospheric canvas gradient (upgraded so every theme is unmistakably distinct)
    final topTint = Color.lerp(
          finish.canvasColor,
          finish.accent,
          (compact ? 0.14 : 0.10) * intensity,
        ) ??
        finish.canvasColor;
    final botTint = Color.lerp(
          finish.canvasColor,
          finish.secondaryAccent,
          (compact ? 0.10 : 0.07) * intensity,
        ) ??
        finish.canvasColor;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [topTint, finish.canvasColor, botTint],
          stops: const [0.0, 0.52, 1.0],
        ).createShader(Offset.zero & size),
    );

    // 2. Signature atmospheric top-right & bottom-left soft OLED horizon glow
    final glowR = size.shortestSide * (compact ? 1.10 : 0.96);
    final topGlow = Offset(
      size.width * (0.82 + math.sin(phase * math.pi * 2.0) * 0.06),
      size.height * (compact ? 0.16 : 0.10),
    );
    canvas.drawCircle(
      topGlow,
      glowR,
      Paint()
        ..shader = RadialGradient(
          colors: [
            finish.accent.withAlpha((52 * intensity).round().clamp(0, 96)),
            finish.secondaryAccent
                .withAlpha((24 * intensity).round().clamp(0, 58)),
            Colors.transparent,
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(Rect.fromCircle(center: topGlow, radius: glowR)),
    );

    final botGlow = Offset(
      size.width * 0.18,
      size.height * (compact ? 0.90 : 0.86),
    );
    canvas.drawCircle(
      botGlow,
      glowR * 0.88,
      Paint()
        ..shader = RadialGradient(
          colors: [
            finish.secondaryAccent
                .withAlpha((36 * intensity).round().clamp(0, 72)),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: botGlow, radius: glowR * 0.88)),
    );

    // 3. Theme-specific living particles, silhouettes & delicate ornaments
    switch (finish.atmosphere) {
      case DrimAtmosphereKind.horizonGlow:
        break;
      case DrimAtmosphereKind.starlight:
        _paintStarlight(canvas, size);
      case DrimAtmosphereKind.snowfall:
        _paintSnowfall(canvas, size);
      case DrimAtmosphereKind.newYearFireworks:
        _paintNewYearFireworks(canvas, size);
      case DrimAtmosphereKind.sakuraPetals:
        _paintSakuraPetals(canvas, size);
      case DrimAtmosphereKind.auroraWaves:
        _paintAuroraWaves(canvas, size);
      case DrimAtmosphereKind.risingEmbers:
        _paintRisingEmbers(canvas, size);
      case DrimAtmosphereKind.cyberRain:
        _paintCyberRain(canvas, size);
      case DrimAtmosphereKind.goldDust:
        _paintGoldDust(canvas, size);
      case DrimAtmosphereKind.forestFireflies:
        _paintForestFireflies(canvas, size);
      case DrimAtmosphereKind.jellyfishGlow:
        _paintJellyfishGlow(canvas, size);
      case DrimAtmosphereKind.matchaPollen:
        _paintMatchaPollen(canvas, size);
    }
  }

  void _paintSnowfall(Canvas canvas, Size size) {
    final count = compact ? 16 : 38;
    // Delicate frosted ice crystal ornament in top-right & bottom-left
    if (!compact) {
      _drawSnowflake(
        canvas,
        Offset(size.width * 0.88, size.height * 0.13),
        18,
        const Color(0xFFBAE6FD).withAlpha((72 * intensity).round()),
        phase * math.pi * 0.6,
      );
      _drawSnowflake(
        canvas,
        Offset(size.width * 0.12, size.height * 0.84),
        14,
        const Color(0xFF93E2FF).withAlpha((55 * intensity).round()),
        -phase * math.pi * 0.5,
      );
    } else {
      _drawSnowflake(
        canvas,
        Offset(size.width * 0.82, size.height * 0.24),
        10,
        const Color(0xFFBAE6FD).withAlpha(115),
        phase * math.pi * 0.6,
      );
    }

    for (var i = 0; i < count; i++) {
      final seed = (i * 0.6180339887) % 1.0;
      final speed = 1.0 + (i % 3) * 0.45;
      final y = ((seed + phase * speed) % 1.0) * size.height;
      final baseX = ((i * 73.17) % 100.0) / 100.0 * size.width;
      final drift = math.sin(phase * math.pi * 4.0 + i * 1.1) *
          (compact ? 6.0 : 14.0);
      final x = (baseX + drift) % size.width;
      final r = (compact ? 1.1 : 1.4) + (i % 4) * (compact ? 0.5 : 0.75);
      final al = ((48 + (i % 5) * 26) * intensity).round().clamp(16, 195);

      if (i % 7 == 0 && !compact) {
        _drawSnowflake(
          canvas,
          Offset(x, y),
          r * 2.2,
          const Color(0xFFE0F2FE).withAlpha(al),
          phase * math.pi * 2.0 + i,
        );
      } else {
        canvas.drawCircle(
          Offset(x, y),
          r,
          Paint()..color = const Color(0xFFE0F2FE).withAlpha(al),
        );
      }
    }
  }

  void _drawSnowflake(
    Canvas canvas,
    Offset c,
    double radius,
    Color color,
    double rotation,
  ) {
    final p = Paint()
      ..color = color
      ..strokeWidth = (radius * 0.09).clamp(0.8, 1.5)
      ..strokeCap = StrokeCap.round;
    for (var k = 0; k < 6; k++) {
      final ang = rotation + k * (math.pi / 3.0);
      final end = Offset(
        c.dx + math.cos(ang) * radius,
        c.dy + math.sin(ang) * radius,
      );
      canvas.drawLine(c, end, p);
      final mid = Offset(
        c.dx + math.cos(ang) * radius * 0.56,
        c.dy + math.sin(ang) * radius * 0.56,
      );
      for (final s in const [-1.0, 1.0]) {
        final twig = ang + s * 0.65;
        canvas.drawLine(
          mid,
          Offset(
            mid.dx + math.cos(twig) * radius * 0.30,
            mid.dy + math.sin(twig) * radius * 0.30,
          ),
          p,
        );
      }
    }
  }

  void _paintNewYearFireworks(Canvas canvas, Size size) {
    // 3 rhythmic golden & rose-gold celebratory bursts in upper sky
    final bursts = [
      (
        x: size.width * 0.80,
        y: size.height * (compact ? 0.25 : 0.14),
        r: compact ? 22.0 : 54.0,
        offset: 0.0,
        col: const Color(0xFFFCD34D),
      ),
      (
        x: size.width * 0.24,
        y: size.height * (compact ? 0.36 : 0.22),
        r: compact ? 16.0 : 42.0,
        offset: 0.34,
        col: const Color(0xFFF472B6),
      ),
      (
        x: size.width * 0.56,
        y: size.height * (compact ? 0.20 : 0.10),
        r: compact ? 14.0 : 34.0,
        offset: 0.67,
        col: const Color(0xFFFEF08A),
      ),
    ];

    for (final b in bursts) {
      final t = ((phase * 3.0) + b.offset) % 1.0;
      final expand = Curves.easeOutCubic.transform(t.clamp(0.0, 0.85) / 0.85);
      final fade = t < 0.2
          ? (t / 0.2)
          : (1.0 - ((t - 0.2) / 0.8)).clamp(0.0, 1.0);
      final al = (fade * 165 * intensity).round().clamp(0, 210);
      if (al <= 4) continue;

      final rays = compact ? 12 : 18;
      final rayPaint = Paint()
        ..color = b.col.withAlpha((al * 0.65).round())
        ..strokeWidth = compact ? 0.9 : 1.2
        ..strokeCap = StrokeCap.round;
      final dotPaint = Paint()..color = const Color(0xFFFFFBEB).withAlpha(al);

      for (var i = 0; i < rays; i++) {
        final ang = (i / rays) * math.pi * 2.0;
        final len = b.r * expand * (0.78 + (i % 3) * 0.11);
        final inner = len * 0.38;
        final droop = expand * expand * (compact ? 3.0 : 9.0);
        final p1 = Offset(
          b.x + math.cos(ang) * inner,
          b.y + math.sin(ang) * inner + droop * 0.4,
        );
        final p2 = Offset(
          b.x + math.cos(ang) * len,
          b.y + math.sin(ang) * len + droop,
        );
        canvas.drawLine(p1, p2, rayPaint);
        canvas.drawCircle(p2, compact ? 1.1 : 1.7, dotPaint);
      }
    }

    // Drifting golden champagne sparkle specks
    final sparks = compact ? 12 : 24;
    for (var i = 0; i < sparks; i++) {
      final seed = (i * 0.371) % 1.0;
      final x = ((i * 61.3) % 100.0) / 100.0 * size.width;
      final y = ((1.0 - ((seed + phase * 1.4) % 1.0)) * size.height);
      final tw = 0.4 + 0.6 * math.sin(phase * math.pi * 8.0 + i * 1.7);
      final al = (tw * 125 * intensity).round().clamp(12, 165);
      canvas.drawCircle(
        Offset(x, y),
        compact ? 1.1 : 1.6,
        Paint()
          ..color = (i.isEven
                  ? const Color(0xFFFCD34D)
                  : const Color(0xFFF9A8D4))
              .withAlpha(al),
      );
    }

    // Subtle Art-Deco champagne corner lines
    if (!compact) {
      _paintCornerBrackets(
        canvas,
        size,
        const Color(0xFFFCD34D).withAlpha((42 * intensity).round()),
      );
    }
  }

  void _paintSakuraPetals(Canvas canvas, Size size) {
    // Soft glowing crescent moon behind upper-right drifting petals
    final moonPos = Offset(size.width * 0.82, size.height * (compact ? 0.24 : 0.18));
    final moonR = compact ? 13.0 : 28.0;
    canvas.drawCircle(
      moonPos,
      moonR * 2.4,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFBCFE8).withAlpha((54 * intensity).round().clamp(0, 90)),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: moonPos, radius: moonR * 2.4)),
    );
    canvas.drawCircle(
      moonPos,
      moonR,
      Paint()..color = const Color(0xFFFFF1F2).withAlpha((110 * intensity).round().clamp(0, 150)),
    );
    canvas.drawCircle(
      moonPos.translate(moonR * 0.34, -moonR * 0.14),
      moonR * 0.88,
      Paint()..color = finish.canvasColor,
    );

    final count = compact ? 10 : 24;
    for (var i = 0; i < count; i++) {
      final seed = (i * 0.531) % 1.0;
      final progress = (seed + phase * (0.9 + (i % 3) * 0.3)) % 1.0;
      final y = progress * (size.height + 24) - 12;
      final startX = ((i * 67.3) % 100.0) / 100.0 * size.width;
      final x = (startX +
              math.sin(progress * math.pi * 3.0 + i) * (compact ? 12 : 34) +
              progress * (compact ? 16 : 42)) %
          size.width;
      final pw = (compact ? 5.5 : 8.5) + (i % 3) * 1.8;
      final ph = pw * 0.56;
      final al = ((68 + (i % 4) * 24) * intensity).round().clamp(24, 165);

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(progress * math.pi * 2.5 + i);
      final petal = Path()
        ..moveTo(-pw / 2, 0)
        ..quadraticBezierTo(0, -ph, pw / 2, 0)
        ..quadraticBezierTo(0, ph, -pw / 2, 0);
      canvas.drawPath(
        petal,
        Paint()
          ..color = (i.isEven
                  ? const Color(0xFFF9A8D4)
                  : const Color(0xFFFBCFE8))
              .withAlpha(al),
      );
      canvas.restore();
    }
  }

  void _paintAuroraWaves(Canvas canvas, Size size) {
    final drift = math.sin(phase * math.pi * 2.0);
    final c1 = Offset(
      size.width * (0.28 + drift * 0.14),
      size.height * (compact ? 0.24 : 0.15),
    );
    final c2 = Offset(
      size.width * (0.76 - drift * 0.14),
      size.height * (compact ? 0.30 : 0.22),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: c1,
        width: size.width * 0.95,
        height: size.height * 0.28,
      ),
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF34D399).withAlpha((40 * intensity).round()),
            Colors.transparent,
          ],
        ).createShader(
          Rect.fromCircle(center: c1, radius: size.width * 0.55),
        ),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: c2,
        width: size.width * 0.85,
        height: size.height * 0.26,
      ),
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFA78BFA).withAlpha((34 * intensity).round()),
            Colors.transparent,
          ],
        ).createShader(
          Rect.fromCircle(center: c2, radius: size.width * 0.5),
        ),
    );
    _paintStarlight(canvas, size, maxCount: compact ? 10 : 18);
  }

  void _paintRisingEmbers(Canvas canvas, Size size) {
    // Signature glowing solar eclipse corona ring in upper center-right
    final ec = Offset(size.width * 0.76, size.height * (compact ? 0.26 : 0.20));
    final er = compact ? 14.0 : 34.0;
    canvas.drawCircle(
      ec,
      er * 2.2,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFF5A47).withAlpha((62 * intensity).round().clamp(0, 95)),
            const Color(0xFFF59E0B).withAlpha((24 * intensity).round().clamp(0, 48)),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: ec, radius: er * 2.2)),
    );
    canvas.drawCircle(ec, er, Paint()..color = finish.canvasColor);
    canvas.drawCircle(
      ec,
      er,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = compact ? 1.5 : 2.2
        ..color = const Color(0xFFFF785A).withAlpha((140 * intensity).round().clamp(0, 185)),
    );

    final count = compact ? 12 : 24;
    for (var i = 0; i < count; i++) {
      final seed = (i * 0.413) % 1.0;
      final t = (seed + phase * (1.2 + (i % 3) * 0.4)) % 1.0;
      final y = size.height * (1.0 - t);
      final x = (((i * 83.7) % 100.0) / 100.0 * size.width) +
          math.sin(t * math.pi * 4.0 + i) * 10;
      final fade = (1.0 - t) * (t < 0.15 ? t / 0.15 : 1.0);
      final al = (fade * 165 * intensity).round().clamp(0, 190);
      canvas.drawCircle(
        Offset(x, y),
        (compact ? 1.2 : 1.9) * (1.0 - t * 0.4),
        Paint()
          ..color = (i.isEven
                  ? const Color(0xFFFF6B4A)
                  : const Color(0xFFFBBF24))
              .withAlpha(al),
      );
    }
  }

  void _paintCyberRain(Canvas canvas, Size size) {
    final count = compact ? 10 : 20;
    for (var i = 0; i < count; i++) {
      final seed = (i * 0.479) % 1.0;
      final x = ((i + 0.5) / count) * size.width;
      final y = ((seed + phase * (2.4 + (i % 3) * 0.7)) % 1.0) *
          (size.height + 60) -
          30;
      final len = (compact ? 16.0 : 38.0) + (i % 3) * 14.0;
      final col = i.isEven
          ? const Color(0xFF22D3EE)
          : const Color(0xFFC084FC);
      canvas.drawLine(
        Offset(x, y),
        Offset(x, y + len),
        Paint()
          ..strokeWidth = compact ? 1.0 : 1.3
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              col.withAlpha((72 * intensity).round()),
            ],
          ).createShader(Rect.fromLTWH(x - 1, y, 2, len)),
      );
    }
    if (!compact) {
      _paintCornerBrackets(
        canvas,
        size,
        const Color(0xFF22D3EE).withAlpha((46 * intensity).round()),
      );
    }
  }

  void _paintGoldDust(Canvas canvas, Size size) {
    final count = compact ? 12 : 24;
    for (var i = 0; i < count; i++) {
      final seed = (i * 0.719) % 1.0;
      final x = ((i * 59.3) % 100.0) / 100.0 * size.width +
          math.cos(phase * math.pi * 2.0 + i) * 8;
      final y = ((1.0 - ((seed + phase * 0.8) % 1.0)) * size.height);
      final tw = 0.45 + 0.55 * math.sin(phase * math.pi * 6.0 + i * 2.1);
      final al = (tw * 125 * intensity).round().clamp(14, 160);
      canvas.drawCircle(
        Offset(x, y),
        compact ? 1.1 : 1.7,
        Paint()..color = const Color(0xFFFDE68A).withAlpha(al),
      );
    }
    if (!compact) {
      _paintCornerBrackets(
        canvas,
        size,
        const Color(0xFFF59E0B).withAlpha((44 * intensity).round()),
      );
    }
  }

  void _paintForestFireflies(Canvas canvas, Size size) {
    final count = compact ? 10 : 18;
    for (var i = 0; i < count; i++) {
      final bx = ((i * 71.1) % 100.0) / 100.0 * size.width;
      final by = ((i * 43.7 + 12) % 92.0) / 100.0 * size.height;
      final x = bx + math.sin(phase * math.pi * 2.0 + i * 1.4) * (compact ? 8 : 22);
      final y = by + math.cos(phase * math.pi * 2.0 + i * 1.9) * (compact ? 6 : 16);
      final pulse = 0.3 + 0.7 * (0.5 + 0.5 * math.sin(phase * math.pi * 6.0 + i * 2.3));
      final r = (compact ? 3.5 : 6.0) * pulse;
      final col = i % 3 == 0 ? const Color(0xFFFDE047) : const Color(0xFF34D399);
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              col.withAlpha((155 * pulse * intensity).round().clamp(0, 210)),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: Offset(x, y), radius: r)),
      );
    }
  }

  void _paintJellyfishGlow(Canvas canvas, Size size) {
    // Luminous drifting ocean orbs & rising bioluminescent pearls
    final count = compact ? 10 : 22;
    for (var i = 0; i < count; i++) {
      final seed = (i * 0.437) % 1.0;
      final t = (seed + phase * (0.65 + (i % 3) * 0.25)) % 1.0;
      final y = size.height * (1.0 - t);
      final x = (((i * 79.3) % 100.0) / 100.0 * size.width) +
          math.sin(t * math.pi * 4.0 + i) * (compact ? 8 : 20);
      final pulse = 0.4 + 0.6 * math.sin(phase * math.pi * 4.0 + i * 1.7);
      final r = (compact ? 3.2 : 7.5) * (0.6 + (i % 3) * 0.35);
      final col = i.isEven ? const Color(0xFF7AE8FF) : const Color(0xFFF0ABFC);
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              col.withAlpha((145 * pulse * intensity).round().clamp(0, 195)),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: Offset(x, y), radius: r)),
      );
    }
  }

  void _paintMatchaPollen(Canvas canvas, Size size) {
    // Calm floating botanical matcha & warm sunlit pollen motes
    final count = compact ? 10 : 20;
    for (var i = 0; i < count; i++) {
      final bx = ((i * 63.7) % 100.0) / 100.0 * size.width;
      final by = ((i * 39.1 + 10) % 90.0) / 100.0 * size.height;
      final x = bx + math.sin(phase * math.pi * 2.0 + i * 1.3) * (compact ? 7 : 18);
      final y = by + math.cos(phase * math.pi * 2.0 + i * 1.7) * (compact ? 5 : 14);
      final pulse = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(phase * math.pi * 4.0 + i));
      final r = (compact ? 3.0 : 5.8) * pulse;
      final col = i % 3 == 0 ? const Color(0xFFFDE68A) : const Color(0xFFA7E887);
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              col.withAlpha((130 * pulse * intensity).round().clamp(0, 185)),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: Offset(x, y), radius: r)),
      );
    }
  }

  void _paintStarlight(Canvas canvas, Size size, {int? maxCount}) {
    final count = maxCount ?? (compact ? 14 : 30);
    for (var i = 0; i < count; i++) {
      final x = ((i * 97.3 + 11) % 100.0) / 100.0 * size.width;
      final y = ((i * 53.7 + 7) % 100.0) / 100.0 * size.height;
      final tw = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(phase * math.pi * 4.0 + i * 1.8));
      final al = (tw * 145 * intensity).round().clamp(18, 195);
      canvas.drawCircle(
        Offset(x, y),
        (i % 4 == 0 ? 1.8 : 1.0),
        Paint()..color = const Color(0xFFE0F2FE).withAlpha(al),
      );
    }
    // Delicate periodic shooting star in full-screen view
    if (!compact && maxCount == null) {
      final st = (phase * 2.0) % 1.0;
      if (st < 0.18) {
        final p = st / 0.18;
        final sx = size.width * (0.88 - p * 0.42);
        final sy = size.height * (0.12 + p * 0.18);
        final fade = math.sin(p * math.pi);
        canvas.drawLine(
          Offset(sx, sy),
          Offset(sx + 48, sy - 21),
          Paint()
            ..strokeWidth = 1.6
            ..strokeCap = StrokeCap.round
            ..shader = LinearGradient(
              colors: [
                const Color(0xFFE0F2FE).withAlpha((180 * fade * intensity).round()),
                Colors.transparent,
              ],
            ).createShader(Rect.fromPoints(Offset(sx, sy), Offset(sx + 48, sy - 21))),
        );
      }
    }
  }

  void _paintCornerBrackets(Canvas canvas, Size size, Color color) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    const m = 12.0;
    const len = 18.0;
    // Top-left & top-right delicate luxury corner ticks
    canvas.drawPath(
      Path()
        ..moveTo(m, m + len)
        ..lineTo(m, m)
        ..lineTo(m + len, m),
      p,
    );
    canvas.drawPath(
      Path()
        ..moveTo(size.width - m - len, m)
        ..lineTo(size.width - m, m)
        ..lineTo(size.width - m, m + len),
      p,
    );
  }

  @override
  bool shouldRepaint(covariant _ThemeAtmospherePainter oldDelegate) =>
      oldDelegate.finish != finish ||
      oldDelegate.phase != phase ||
      oldDelegate.compact != compact ||
      oldDelegate.intensity != intensity;
}
