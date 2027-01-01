import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../theme/drim_theme.dart';
import 'idle_motion.dart';

/// Renders high-craft 3D transparent PNG avatar decoration frames
/// (Royal Crown, Cyber Neko, Sakura Bloom, Seraph Wings, Frost Wings, New Year Gold,
/// Crimson Royal, Volt Neko) with subtle animated breathing/sparkle VFX,
/// plus luminous glowing halo rings for minimalist styles.
///
/// Every frame PNG is normalized so its inner circular aperture sits at exact center
/// and aligns pixel-perfectly with [size] via [DrimAvatarFrame.artScale].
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
    IdleMotion.isQuiet.addListener(_syncController);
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
    if (widget.frame.isAnimated && !IdleMotion.isQuiet.value) {
      _ctrl ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 4800),
      );
      if (!_ctrl!.isAnimating) _ctrl!.repeat();
    } else {
      _ctrl?.stop();
    }
  }

  @override
  void dispose() {
    IdleMotion.isQuiet.removeListener(_syncController);
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frame = widget.frame;
    if (frame == DrimAvatarFrame.none || frame.colors.isEmpty) {
      return widget.child;
    }

    final noMotion = MediaQuery.disableAnimationsOf(context);
    final assetPath = frame.assetPath;

    Widget buildVisual(double phase) {
      final glowColor = frame.colors.first;
      final secondary = frame.colors.length > 1 ? frame.colors[1] : glowColor;

      // Mode A: High-craft 3D PNG artwork frame + live ambient sparkles
      if (assetPath != null) {
        final artExtent = widget.size * frame.artScale;
        final breath = noMotion
            ? 1.0
            : 1.0 + math.sin(phase * math.pi * 2.0) * 0.016;
        final innerDiameter = widget.size * 0.94;

        return SizedBox(
          width: widget.size,
          height: widget.size,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              // Soft ambient glow behind frame
              Container(
                width: widget.size * 1.04,
                height: widget.size * 1.04,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: glowColor.withAlpha(
                        (38 + (noMotion ? 0 : math.sin(phase * math.pi * 2.0) * 14))
                            .round()
                            .clamp(16, 72),
                      ),
                      blurRadius: (widget.size * 0.24).clamp(8.0, 22.0),
                      spreadRadius: 0,
                    ),
                  ],
                ),
              ),

              // Crisp avatar seated cleanly inside the frame's circular opening
              SizedBox(
                width: innerDiameter,
                height: innerDiameter,
                child: widget.child,
              ),

              // High-craft transparent 3D frame PNG overflowing smoothly outside the avatar
              Positioned(
                left: (widget.size - artExtent) / 2,
                top: (widget.size - artExtent) / 2,
                width: artExtent,
                height: artExtent,
                child: IgnorePointer(
                  child: Transform.scale(
                    scale: frame.pieces.isNotEmpty ? 1.0 : breath,
                    child: Image.asset(
                      assetPath,
                      width: artExtent,
                      height: artExtent,
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.medium,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),

              // Independent multi-piece animated charm layers (ears, wings, jellyfish, wisps, clouds)
              for (final piece in frame.pieces)
                _buildAnimatedPiece(
                  piece: piece,
                  avatarSize: widget.size,
                  phase: phase,
                  noMotion: noMotion,
                ),

              // Delicate orbiting sparkles / glints around 3D frame (only on medium+ avatars)
              if (widget.size >= 38)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _FrameSparklePainter(
                        primary: glowColor,
                        secondary: secondary,
                        phase: noMotion ? 0.2 : phase,
                        isFrost: frame == DrimAvatarFrame.frostWings,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      }

      // Mode B: Sleek luminous glowing gradient halo ring (minimalist styles)
      final angle = frame.isAnimated && !noMotion ? phase * math.pi * 2.0 : 0.0;
      final ringStroke = (widget.size * 0.058).clamp(2.2, 3.8);
      final innerGap = (widget.size * 0.036).clamp(1.4, 2.4);

      return SizedBox(
        width: widget.size,
        height: widget.size,
        child: Container(
          width: widget.size,
          height: widget.size,
          padding: EdgeInsets.all(ringStroke),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: SweepGradient(
              colors: [...frame.colors, frame.colors.first],
              transform: GradientRotation(angle),
            ),
            boxShadow: [
              BoxShadow(
                color: glowColor.withAlpha(64),
                blurRadius: (widget.size * 0.22).clamp(6.0, 18.0),
                spreadRadius: 0,
              ),
            ],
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
      );
    }

    final c = _ctrl;
    if (c == null || !frame.isAnimated || noMotion) {
      return buildVisual(0.2);
    }

    return AnimatedBuilder(
      animation: c,
      builder: (context, _) => buildVisual(c.value),
    );
  }

  /// Positions and animates one independent ornament piece around the avatar ring.
  Widget _buildAnimatedPiece({
    required DrimFramePieceSpec piece,
    required double avatarSize,
    required double phase,
    required bool noMotion,
  }) {
    final pSize = avatarSize * piece.sizeRatio;
    final t = (phase + piece.phaseOffset) % 1.0;
    final rad = t * math.pi * 2.0;

    var ox = piece.dx * avatarSize;
    var oy = piece.dy * avatarSize;
    var angle = 0.0;
    var scaleX = 1.0;
    var scaleY = 1.0;
    var opacity = 1.0;
    Alignment pivot = Alignment.center;

    if (!noMotion) {
      switch (piece.motion) {
        case DrimFramePieceMotion.earTwitch:
          // Playful quick double-twitch once per cycle, calm in between.
          final burst = (t < 0.22)
              ? math.sin((t / 0.22) * math.pi * 2.0) * 0.17
              : math.sin(rad) * 0.035;
          angle = burst * piece.amplitude;
          pivot = Alignment.bottomCenter;
        case DrimFramePieceMotion.wingFlapLeft:
          final flap = math.sin(rad * 2.0);
          angle = -0.10 + flap * 0.18;
          scaleX = 0.92 + flap * 0.10;
          pivot = Alignment.centerRight;
        case DrimFramePieceMotion.wingFlapRight:
          final flap = math.sin(rad * 2.0);
          angle = 0.10 - flap * 0.18;
          scaleX = 0.92 + flap * 0.10;
          pivot = Alignment.centerLeft;
        case DrimFramePieceMotion.bobFloat:
          oy += math.sin(rad) * (avatarSize * 0.065 * piece.amplitude);
          ox += math.cos(rad) * (avatarSize * 0.022 * piece.amplitude);
          angle = math.sin(rad * 0.5) * 0.08 * piece.amplitude;
        case DrimFramePieceMotion.orbit360:
          final orbitR = avatarSize * piece.amplitude;
          ox = math.cos(rad) * orbitR;
          oy = math.sin(rad) * orbitR;
          final pulse = 0.92 + 0.14 * math.sin(rad * 3.0);
          scaleX = pulse;
          scaleY = pulse;
        case DrimFramePieceMotion.swayPendulum:
          angle = math.sin(rad * 2.0) * 0.16 * piece.amplitude;
          pivot = Alignment.topCenter;
        case DrimFramePieceMotion.twinkle:
          final tw = 0.5 + 0.5 * math.sin(rad * 2.0);
          final sc = 0.86 + tw * 0.24;
          scaleX = sc;
          scaleY = sc;
          opacity = 0.65 + tw * 0.35;
          oy -= tw * (avatarSize * 0.04);
      }
    }

    Widget img = Image.asset(
      piece.assetPath,
      width: pSize,
      height: pSize,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
    );

    if (angle != 0.0) {
      img = Transform.rotate(
        angle: angle,
        alignment: pivot,
        child: img,
      );
    }
    if (scaleX != 1.0 || scaleY != 1.0) {
      img = Transform.scale(
        scaleX: scaleX,
        scaleY: scaleY,
        alignment: pivot,
        child: img,
      );
    }
    if (opacity < 0.99) {
      img = Opacity(opacity: opacity.clamp(0.0, 1.0), child: img);
    }

    return Positioned(
      left: (avatarSize - pSize) / 2 + ox,
      top: (avatarSize - pSize) / 2 + oy,
      width: pSize,
      height: pSize,
      child: IgnorePointer(child: img),
    );
  }
}

class _FrameSparklePainter extends CustomPainter {
  final Color primary;
  final Color secondary;
  final double phase;
  final bool isFrost;

  const _FrameSparklePainter({
    required this.primary,
    required this.secondary,
    required this.phase,
    required this.isFrost,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = size.width * 0.62;

    const angles = [-2.25, -0.65, 0.85, 2.45];
    for (var i = 0; i < angles.length; i++) {
      final tw = 0.5 + 0.5 * math.sin(phase * math.pi * 4.0 + i * 1.6);
      if (tw < 0.25) continue;
      final ang = angles[i] + math.sin(phase * math.pi * 2.0 + i) * 0.08;
      final pos = Offset(cx + math.cos(ang) * r, cy + math.sin(ang) * r);
      final sr = (size.width * 0.075 * tw).clamp(2.0, 5.5);
      final col = (i.isEven ? primary : secondary)
          .withAlpha((tw * 215).round().clamp(0, 230));
      if (isFrost) {
        canvas.drawCircle(pos, sr * 0.55, Paint()..color = col);
      } else {
        _drawSparkle(canvas, pos, sr, col);
      }
    }
  }

  void _drawSparkle(Canvas canvas, Offset c, double radius, Color color) {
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
  bool shouldRepaint(covariant _FrameSparklePainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.primary != primary ||
      oldDelegate.isFrost != isFrost;
}
