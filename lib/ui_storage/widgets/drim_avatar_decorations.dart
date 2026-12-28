import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../theme/drim_theme.dart';

/// Renders animated Discord/TikTok-style avatar rings and out-of-frame ornaments
/// (crowns, cyber horns, neon cat ears, floating angel halo, flames, orbiting stars, sakura petals)
/// without ever clipping the avatar or online presence dot.
class DrimAvatarFrameRing extends StatefulWidget {
  final DrimAvatarFrame frame;
  final double size;
  final Color cutoutColor;
  final Widget child;

  const DrimAvatarFrameRing({
    super.key,
    required this.frame,
    required this.size,
    required this.cutoutColor,
    required this.child,
  });

  @override
  State<DrimAvatarFrameRing> createState() => _DrimAvatarFrameRingState();
}

class _DrimAvatarFrameRingState extends State<DrimAvatarFrameRing>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;

  @override
  void initState() {
    super.initState();
    _syncController();
  }

  @override
  void didUpdateWidget(covariant DrimAvatarFrameRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.frame != widget.frame) {
      _syncController();
    }
  }

  void _syncController() {
    if (widget.frame.isAnimated) {
      _ctrl ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 4200),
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
    final frame = widget.frame;
    if (frame == DrimAvatarFrame.none || frame.colors.length < 2) {
      return widget.child;
    }

    final noMotion = MediaQuery.disableAnimationsOf(context);
    final ringStroke = (widget.size * 0.056).clamp(2.0, 3.6);
    final innerGap = (widget.size * 0.036).clamp(1.4, 2.4);

    Widget buildVisual(double phase) {
      final angle = frame.isAnimated && !noMotion ? phase * math.pi * 2.0 : 0.0;
      return SizedBox(
        width: widget.size,
        height: widget.size,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            // Animated gradient ring
            Container(
              width: widget.size,
              height: widget.size,
              padding: EdgeInsets.all(ringStroke),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: SweepGradient(
                  colors: [...frame.colors, frame.colors.first],
                  transform: GradientRotation(angle),
                ),
              ),
              child: Container(
                padding: EdgeInsets.all(innerGap),
                decoration: BoxDecoration(
                  color: widget.cutoutColor,
                  shape: BoxShape.circle,
                ),
                child: widget.child,
              ),
            ),

            // Out-of-frame ornaments (Discord / TikTok style!)
            if (widget.size >= 34 && _hasOrnament(frame))
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _AvatarOrnamentPainter(
                      frame: frame,
                      phase: noMotion ? 0.15 : phase,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    final c = _ctrl;
    if (c == null || !frame.isAnimated || noMotion) {
      return buildVisual(0.0);
    }

    return AnimatedBuilder(
      animation: c,
      builder: (context, _) => buildVisual(c.value),
    );
  }

  static bool _hasOrnament(DrimAvatarFrame frame) {
    return switch (frame) {
      DrimAvatarFrame.goldCrown ||
      DrimAvatarFrame.cyberHorns ||
      DrimAvatarFrame.catEarsNeon ||
      DrimAvatarFrame.angelHalo ||
      DrimAvatarFrame.flameAura ||
      DrimAvatarFrame.orbitStars ||
      DrimAvatarFrame.sakuraDrift =>
        true,
      _ => false,
    };
  }
}

class _AvatarOrnamentPainter extends CustomPainter {
  final DrimAvatarFrame frame;
  final double phase;

  const _AvatarOrnamentPainter({
    required this.frame,
    required this.phase,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final cx = w / 2;
    final cy = w / 2;
    final r = w / 2;
    final bob = math.sin(phase * math.pi * 2.0) * (w * 0.025);

    switch (frame) {
      case DrimAvatarFrame.goldCrown:
        _paintCrown(canvas, cx, -w * 0.03 + bob, w * 0.34);
      case DrimAvatarFrame.cyberHorns:
        _paintCyberHorns(canvas, cx, cy, r, bob);
      case DrimAvatarFrame.catEarsNeon:
        _paintCatEars(canvas, cx, cy, r, bob * 0.6);
      case DrimAvatarFrame.angelHalo:
        _paintAngelHalo(canvas, cx, -w * 0.09 + bob, w * 0.34, phase);
      case DrimAvatarFrame.flameAura:
        _paintFlameSparks(canvas, cx, cy, r, phase);
      case DrimAvatarFrame.orbitStars:
        _paintOrbitingStars(canvas, cx, cy, r, phase);
      case DrimAvatarFrame.sakuraDrift:
        _paintSakuraPetals(canvas, cx, cy, r, phase);
      default:
        break;
    }
  }

  void _paintCrown(Canvas canvas, double cx, double baseY, double width) {
    final h = width * 0.62;
    final left = cx - width / 2;
    final path = Path()
      ..moveTo(left + width * 0.08, baseY + h * 0.25)
      ..lineTo(left, baseY - h * 0.55)
      ..lineTo(left + width * 0.28, baseY - h * 0.12)
      ..lineTo(cx, baseY - h * 0.78)
      ..lineTo(left + width * 0.72, baseY - h * 0.12)
      ..lineTo(left + width, baseY - h * 0.55)
      ..lineTo(left + width * 0.92, baseY + h * 0.25)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFEF08A), Color(0xFFF59E0B)],
        ).createShader(Rect.fromLTWH(left, baseY - h, width, h * 1.4)),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (width * 0.07).clamp(1.0, 2.0)
        ..color = const Color(0xFF0A0A0D),
    );
    // Tiny gem dot at center peak
    canvas.drawCircle(
      Offset(cx, baseY - h * 0.22),
      (width * 0.075).clamp(1.5, 3.0),
      Paint()..color = const Color(0xFFFF453A),
    );
  }

  void _paintCyberHorns(
    Canvas canvas,
    double cx,
    double cy,
    double r,
    double bob,
  ) {
    for (final dir in const [-1.0, 1.0]) {
      final baseX = cx + dir * r * 0.52;
      final baseY = cy - r * 0.72;
      final tipX = cx + dir * r * 0.96;
      final tipY = cy - r * 1.18 + bob * 0.6;
      final path = Path()
        ..moveTo(baseX - dir * r * 0.14, baseY + r * 0.06)
        ..quadraticBezierTo(
          baseX + dir * r * 0.12,
          baseY - r * 0.34,
          tipX,
          tipY,
        )
        ..quadraticBezierTo(
          baseX + dir * r * 0.34,
          baseY - r * 0.14,
          baseX + dir * r * 0.14,
          baseY + r * 0.12,
        )
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFF472B6), Color(0xFF9333EA)],
          ).createShader(
            Rect.fromCircle(center: Offset(cx, cy - r * 0.8), radius: r),
          ),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..color = const Color(0xFF0A0A0D),
      );
    }
  }

  void _paintCatEars(
    Canvas canvas,
    double cx,
    double cy,
    double r,
    double bob,
  ) {
    for (final dir in const [-1.0, 1.0]) {
      final p1 = Offset(cx + dir * r * 0.28, cy - r * 0.82);
      final p2 = Offset(cx + dir * r * 0.84, cy - r * 1.15 + bob);
      final p3 = Offset(cx + dir * r * 0.86, cy - r * 0.48);
      final outer = Path()
        ..moveTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy)
        ..lineTo(p3.dx, p3.dy)
        ..close();
      canvas.drawPath(outer, Paint()..color = const Color(0xFF141820));
      canvas.drawPath(
        outer,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (r * 0.085).clamp(1.6, 2.8)
          ..strokeJoin = StrokeJoin.round
          ..color = const Color(0xFF22D3EE),
      );
      // Inner neon volt triangle
      final inner = Path()
        ..moveTo(cx + dir * r * 0.44, cy - r * 0.80)
        ..lineTo(cx + dir * r * 0.74, cy - r * 0.99 + bob)
        ..lineTo(cx + dir * r * 0.75, cy - r * 0.60)
        ..close();
      canvas.drawPath(inner, Paint()..color = const Color(0xFFC8FF2E).withAlpha(200));
    }
  }

  void _paintAngelHalo(
    Canvas canvas,
    double cx,
    double y,
    double rx,
    double phase,
  ) {
    final ry = rx * 0.28;
    final rect = Rect.fromCenter(center: Offset(cx, y), width: rx * 2, height: ry * 2);
    // Soft glow
    canvas.drawOval(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (rx * 0.28).clamp(3.0, 5.5)
        ..color = const Color(0xFFFEF08A).withAlpha(75),
    );
    // Crisp golden ring
    canvas.drawOval(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (rx * 0.14).clamp(1.8, 3.0)
        ..color = const Color(0xFFFEF08A),
    );
    // Twinkling mini star at right edge of halo
    final twinkle = 0.65 + 0.35 * math.sin(phase * math.pi * 4.0);
    _drawFourPointStar(
      canvas,
      Offset(cx + rx * 0.95, y - ry * 0.4),
      (rx * 0.24 * twinkle).clamp(2.5, 5.5),
      Colors.white,
    );
  }

  void _paintFlameSparks(
    Canvas canvas,
    double cx,
    double cy,
    double r,
    double phase,
  ) {
    for (var i = 0; i < 6; i++) {
      final t = (phase + i / 6.0) % 1.0;
      final angle = -math.pi * 0.85 + (i * math.pi * 0.34);
      final lift = r * (0.98 + t * 0.28);
      final x = cx + math.cos(angle) * lift;
      final y = cy + math.sin(angle) * lift - (t * r * 0.18);
      final alpha = ((1.0 - t) * 235).round().clamp(0, 235);
      final dotR = (r * 0.085 * (1.0 - t * 0.55)).clamp(1.5, 4.2);
      canvas.drawCircle(
        Offset(x, y),
        dotR,
        Paint()
          ..color = (i.isEven
                  ? const Color(0xFFFF9500)
                  : const Color(0xFFFDE047))
              .withAlpha(alpha),
      );
    }
  }

  void _paintOrbitingStars(
    Canvas canvas,
    double cx,
    double cy,
    double r,
    double phase,
  ) {
    final a1 = phase * math.pi * 2.0;
    final a2 = a1 + math.pi;
    final orbitR = r * 1.08;
    _drawFourPointStar(
      canvas,
      Offset(cx + math.cos(a1) * orbitR, cy + math.sin(a1) * orbitR),
      (r * 0.21).clamp(3.6, 8.0),
      const Color(0xFFFDE047),
    );
    _drawFourPointStar(
      canvas,
      Offset(cx + math.cos(a2) * orbitR, cy + math.sin(a2) * orbitR),
      (r * 0.15).clamp(2.8, 6.0),
      const Color(0xFF38BDF8),
    );
  }

  void _paintSakuraPetals(
    Canvas canvas,
    double cx,
    double cy,
    double r,
    double phase,
  ) {
    const anchors = [
      (angle: -2.35, scale: 1.0),
      (angle: -0.70, scale: 0.85),
      (angle: 0.55, scale: 0.78),
    ];
    for (var i = 0; i < anchors.length; i++) {
      final a = anchors[i];
      final sway = math.sin((phase * math.pi * 2.0) + i * 2.0) * 0.14;
      final pos = Offset(
        cx + math.cos(a.angle + sway) * (r * 1.02),
        cy + math.sin(a.angle + sway) * (r * 1.02),
      );
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(a.angle + sway + 0.6);
      final pw = (r * 0.22 * a.scale).clamp(3.2, 8.5);
      final ph = pw * 0.62;
      final petal = Path()
        ..moveTo(-pw / 2, 0)
        ..quadraticBezierTo(0, -ph, pw / 2, 0)
        ..quadraticBezierTo(0, ph, -pw / 2, 0);
      canvas.drawPath(petal, Paint()..color = const Color(0xFFF9A8D4));
      canvas.restore();
    }
  }

  void _drawFourPointStar(Canvas canvas, Offset c, double radius, Color color) {
    final p = Path()
      ..moveTo(c.dx, c.dy - radius)
      ..quadraticBezierTo(c.dx, c.dy, c.dx + radius, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + radius)
      ..quadraticBezierTo(c.dx, c.dy, c.dx - radius, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - radius)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _AvatarOrnamentPainter oldDelegate) =>
      oldDelegate.frame != frame || oldDelegate.phase != phase;
}
