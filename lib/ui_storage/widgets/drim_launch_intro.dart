import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/drim_theme.dart';

/// Netflix-style cold-launch intro animation:
/// 1. Two chain links slide in from opposite angles and physically interlock (over/under weave).
/// 2. Signature accent spark ignites with a clean radial pulse + tactile haptic snap.
/// 3. `DRIMLINK` wordmark expands smoothly underneath.
/// 4. Cinematic zoom-through + dissolve reveals the live app seamlessly.
class DrimLaunchIntroOverlay extends StatefulWidget {
  final Color accent;
  final bool reduceMotion;
  final VoidCallback onFinished;

  const DrimLaunchIntroOverlay({
    super.key,
    required this.accent,
    this.reduceMotion = false,
    required this.onFinished,
  });

  @override
  State<DrimLaunchIntroOverlay> createState() => _DrimLaunchIntroOverlayState();
}

class _DrimLaunchIntroOverlayState extends State<DrimLaunchIntroOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _firedLockHaptic = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.reduceMotion ? 320 : 1550),
    );
    _ctrl.addListener(() {
      if (!_firedLockHaptic && !widget.reduceMotion && _ctrl.value >= 0.34) {
        _firedLockHaptic = true;
        HapticFeedback.mediumImpact();
      }
    });
    _ctrl.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        widget.onFinished();
      }
    });
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final t = _ctrl.value;

        if (widget.reduceMotion) {
          final fade = (1.0 - ((t - 0.5) / 0.5).clamp(0.0, 1.0));
          return IgnorePointer(
            child: Opacity(
              opacity: fade,
              child: const ColoredBox(color: DrimColors.canvas),
            ),
          );
        }

        // Phase 1 (0.00 -> 0.36): Links fly in & lock together
        final lockT = Curves.easeOutCubic.transform((t / 0.36).clamp(0.0, 1.0));
        // Phase 2 (0.32 -> 0.62): Spark dot pops + radial ring blooms
        final sparkT =
            Curves.easeOutBack.transform(((t - 0.30) / 0.24).clamp(0.0, 1.0));
        final rippleT =
            Curves.easeOut.transform(((t - 0.34) / 0.36).clamp(0.0, 1.0));
        // Phase 3 (0.38 -> 0.68): Wordmark fades & opens tracking
        final textT =
            Curves.easeOutCubic.transform(((t - 0.38) / 0.26).clamp(0.0, 1.0));
        // Phase 4 (0.76 -> 1.00): Netflix-style zoom-through & dissolve
        final zoomOutT =
            Curves.easeInCubic.transform(((t - 0.76) / 0.24).clamp(0.0, 1.0));

        final overlayOpacity = (1.0 - zoomOutT).clamp(0.0, 1.0);
        final zoomScale = 1.0 + (zoomOutT * 2.6);
        final wordmarkOpacity =
            (textT * (1.0 - (zoomOutT * 1.35))).clamp(0.0, 1.0);
        final letterSpacing = 1.8 + (textT * 4.4) + (zoomOutT * 5.0);

        return IgnorePointer(
          child: Opacity(
            opacity: overlayOpacity,
            child: ColoredBox(
              color: const Color(0xFF000000),
              child: Center(
                child: Transform.scale(
                  scale: zoomScale,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 146,
                        height: 146,
                        child: CustomPaint(
                          painter: _ChainIntroPainter(
                            lockProgress: lockT,
                            sparkProgress: sparkT,
                            rippleProgress: rippleT,
                            accent: widget.accent,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Opacity(
                        opacity: wordmarkOpacity,
                        child: Text(
                          'DRIMLINK',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: letterSpacing,
                            color: DrimColors.inkPrimary,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ChainIntroPainter extends CustomPainter {
  final double lockProgress;
  final double sparkProgress;
  final double rippleProgress;
  final Color accent;

  const _ChainIntroPainter({
    required this.lockProgress,
    required this.sparkProgress,
    required this.rippleProgress,
    required this.accent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    const bg = Color(0xFF000000);

    // Expanding subtle accent pulse when links lock
    if (rippleProgress > 0.0 && rippleProgress < 1.0) {
      final r = (w * 0.22) + (w * 0.42 * rippleProgress);
      final alpha = ((1.0 - rippleProgress) * (1.0 - rippleProgress) * 90)
          .round()
          .clamp(0, 90);
      canvas.drawCircle(
        Offset(w / 2, w / 2),
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..color = accent.withAlpha(alpha),
      );
    }

    canvas.save();
    canvas.translate(w * 0.48, w * 0.52);
    canvas.rotate(-math.pi / 4);

    final stroke = w * 0.072;
    final cutStroke = stroke * 1.85;
    final len = w * 0.50;
    final h = w * 0.27;
    final baseOff = w * 0.16;
    // Slide apart at start, snap tightly into true chain interlock as lockProgress -> 1
    final extraSlide = (1.0 - lockProgress) * (w * 0.24);
    final leftCx = -baseOff - extraSlide;
    final rightCx = baseOff + extraSlide;

    final leftR = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(leftCx, 0), width: len, height: h),
      Radius.circular(h / 2),
    );
    final rightR = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(rightCx, 0), width: len, height: h),
      Radius.circular(h / 2),
    );

    final linkAlpha = (lockProgress * 1.4).clamp(0.0, 1.0);
    final fgPaint = Paint()
      ..color = DrimColors.inkPrimary.withAlpha((255 * linkAlpha).round())
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final cutPaint = Paint()
      ..color = bg
      ..style = PaintingStyle.stroke
      ..strokeWidth = cutStroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawRRect(leftR, fgPaint);
    canvas.drawRRect(rightR, fgPaint);

    // Physical over/under chain weave
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(-w, -w, w * 2, w));
    canvas.drawRRect(leftR, cutPaint);
    canvas.drawRRect(leftR, fgPaint);
    canvas.restore();

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(-w, 0, w * 2, w));
    canvas.drawRRect(rightR, cutPaint);
    canvas.drawRRect(rightR, fgPaint);
    canvas.restore();

    // Signal wave arc emerges once links lock
    if (sparkProgress > 0.05) {
      final arcCx = rightCx + (len / 2) - (h / 2);
      final arcR = (h / 2) + w * 0.11;
      final waveAlpha = (sparkProgress.clamp(0.0, 1.0) * 255).round();
      canvas.drawArc(
        Rect.fromCircle(center: Offset(arcCx, 0), radius: arcR),
        -1.08,
        2.16 * sparkProgress.clamp(0.0, 1.0),
        false,
        Paint()
          ..color = DrimColors.inkPrimary.withAlpha(waveAlpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke * 0.84
          ..strokeCap = StrokeCap.round,
      );
    }

    // Volt Spark dot ignites inside left link eye
    if (sparkProgress > 0.0) {
      final dotCx = leftCx - (len / 2) + (h / 2) + w * 0.008;
      final dotR = (w * 0.055) * sparkProgress.clamp(0.0, 1.25);
      canvas.drawCircle(
        Offset(dotCx, 0),
        dotR,
        Paint()..color = accent,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ChainIntroPainter oldDelegate) =>
      oldDelegate.lockProgress != lockProgress ||
      oldDelegate.sparkProgress != sparkProgress ||
      oldDelegate.rippleProgress != rippleProgress ||
      oldDelegate.accent != accent;
}
