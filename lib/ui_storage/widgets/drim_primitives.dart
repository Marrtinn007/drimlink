import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/drim_theme.dart';
import 'drim_avatar_decorations.dart';
import 'idle_motion.dart';

/// Tactile press wrapper respecting iOS 44pt touch target & Reduced Motion.
class DrimTouchable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final bool haptic;

  const DrimTouchable({
    super.key,
    required this.child,
    this.onTap,
    this.semanticLabel,
    this.haptic = false,
  });

  @override
  State<DrimTouchable> createState() => _DrimTouchableState();
}

class _DrimTouchableState extends State<DrimTouchable> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final enabled = widget.onTap != null;

    Widget content = AnimatedScale(
      scale: (!reduceMotion && _pressed && enabled) ? 0.96 : 1.0,
      duration: reduceMotion ? Duration.zero : DrimTokens.microFast,
      curve: DrimTokens.curveOut,
      child: AnimatedOpacity(
        opacity: !enabled ? 0.42 : (_pressed ? 0.80 : 1.0),
        duration: reduceMotion ? Duration.zero : DrimTokens.microFast,
        curve: DrimTokens.curveOut,
        child: widget.child,
      ),
    );

    content = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _setPressed(true) : null,
        onTapUp: enabled ? (_) => _setPressed(false) : null,
        onTapCancel: enabled ? () => _setPressed(false) : null,
        onTap: enabled
            ? () {
                if (widget.haptic) HapticFeedback.selectionClick();
                widget.onTap?.call();
              }
            : null,
        child: content,
      ),
    );

    if (widget.semanticLabel != null) {
      return Semantics(
        button: true,
        enabled: enabled,
        label: widget.semanticLabel,
        child: content,
      );
    }
    return content;
  }
}

/// Official DrimLink brand emblem using `assets/icon/app_icon.png` with vector fallback.
class DrimBrandMark extends StatelessWidget {
  final double size;
  final Color accent;

  const DrimBrandMark({
    super.key,
    this.size = 30,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final radius = (size * 0.24).clamp(6.0, 18.0);
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox(
          width: size,
          height: size,
          child: Image.asset(
            'assets/icon/app_icon.png',
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => CustomPaint(
              painter: _DrimBrandMarkPainter(accent: accent),
            ),
          ),
        ),
      ),
    );
  }
}

class _DrimBrandMarkPainter extends CustomPainter {
  final Color accent;

  const _DrimBrandMarkPainter({required this.accent});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    const bg = Color(0xFF0B0B0F);
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);

    canvas.save();
    canvas.translate(w * 0.476, w * 0.524);
    canvas.rotate(-math.pi / 4);

    final stroke = (w * 0.052).clamp(2.0, 26.0);
    final cutStroke = stroke * 1.85;
    final len = w * 0.365;
    final h = w * 0.197;
    final off = w * 0.116;

    final leftR = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(-off, 0), width: len, height: h),
      Radius.circular(h / 2),
    );
    final rightR = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(off, 0), width: len, height: h),
      Radius.circular(h / 2),
    );

    final fgPaint = Paint()
      ..color = DrimColors.inkPrimary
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

    // Top half: left link weaves OVER right link
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(-w, -w, w * 2, w));
    canvas.drawRRect(leftR, cutPaint);
    canvas.drawRRect(leftR, fgPaint);
    canvas.restore();

    // Bottom half: right link weaves OVER left link
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(-w, 0, w * 2, w));
    canvas.drawRRect(rightR, cutPaint);
    canvas.drawRRect(rightR, fgPaint);
    canvas.restore();

    // Wireless mesh wave arc
    final arcCx = off + (len / 2) - (h / 2);
    final arcR = (h / 2) + w * 0.082;
    canvas.drawArc(
      Rect.fromCircle(center: Offset(arcCx, 0), radius: arcR),
      -1.08,
      2.16,
      false,
      Paint()
        ..color = DrimColors.inkPrimary
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke * 0.84
        ..strokeCap = StrokeCap.round,
    );

    // Signature Volt Spark dot
    final dotCx = -off - (len / 2) + (h / 2) + w * 0.005;
    canvas.drawCircle(
      Offset(dotCx, 0),
      w * 0.039,
      Paint()..color = accent,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DrimBrandMarkPainter oldDelegate) {
    return oldDelegate.accent != accent;
  }
}

/// Editorial dark circular avatar tones used when a user has no custom photo.
const List<({Color bg, Color fg})> _kAvatarTones = [
  (bg: Color(0xFF28342A), fg: Color(0xFFB7E4C7)),
  (bg: Color(0xFF2E2333), fg: Color(0xFFE5C1F5)),
  (bg: Color(0xFF1F2B38), fg: Color(0xFFBAE6FD)),
  (bg: Color(0xFF33261F), fg: Color(0xFFFED7AA)),
  (bg: Color(0xFF2A2A32), fg: Color(0xFFE4E4E7)),
  (bg: Color(0xFF1E302F), fg: Color(0xFF99F6E4)),
];

({Color bg, Color fg}) _toneForLabel(String label) {
  var hash = 0;
  for (final code in label.codeUnits) {
    hash = (hash * 31 + code) & 0x7fffffff;
  }
  return _kAvatarTones[hash % _kAvatarTones.length];
}

/// Content-keyed MemoryImage cache so SQLite reloads allocating fresh Uint8List
/// instances for the same avatar photo never miss Flutter's ImageCache or flash
/// while moving/animating avatars in chat.
class _DrimAvatarImageCache {
  static const int _maxEntries = 48;
  static final Map<int, ({int length, int head, int tail, MemoryImage image})>
      _cache = {};

  static MemoryImage providerFor(Uint8List bytes) {
    final len = bytes.length;
    var hash = len * 16777619;
    final step = len > 64 ? len ~/ 32 : 1;
    for (var i = 0; i < len; i += step) {
      hash = ((hash ^ bytes[i]) * 16777619) & 0x7fffffff;
    }
    final head = len > 0 ? bytes[0] : 0;
    final tail = len > 0 ? bytes[len - 1] : 0;

    final hit = _cache[hash];
    if (hit != null && hit.length == len && hit.head == head && hit.tail == tail) {
      return hit.image;
    }
    if (_cache.length >= _maxEntries) {
      _cache.remove(_cache.keys.first);
    }
    final img = MemoryImage(bytes);
    _cache[hash] = (length: len, head: head, tail: tail, image: img);
    return img;
  }
}

/// Circular avatar with optional Spark Shop gradient frame and unclipped bottom-right green presence dot.
class DrimAvatar extends StatelessWidget {
  final String label;
  final Uint8List? avatarBytes;
  final double size;
  final bool highlighted;
  final bool showOnlineDot;
  final Color onlineDotCutout;
  final DrimFinish finish;
  final DrimAvatarFrame frame;
  final bool isGroup;

  /// Shrinks a framed avatar so its artwork stays close to [size] in dense rows.
  final bool fitFrame;

  const DrimAvatar({
    super.key,
    required this.label,
    this.avatarBytes,
    this.size = 46,
    this.highlighted = false,
    this.showOnlineDot = false,
    this.onlineDotCutout = DrimColors.canvas,
    required this.finish,
    this.frame = DrimAvatarFrame.none,
    this.isGroup = false,
    this.fitFrame = false,
  });

  @override
  Widget build(BuildContext context) {
    if (fitFrame && !isGroup && frame.artScale > 1) {
      return SizedBox(
        width: size,
        height: size,
        child: Center(
          child: DrimAvatar(
            label: label,
            avatarBytes: avatarBytes,
            size: size / 1.35,
            highlighted: highlighted,
            showOnlineDot: showOnlineDot,
            onlineDotCutout: onlineDotCutout,
            finish: finish,
            frame: frame,
          ),
        ),
      );
    }
    final trimmed = label.trim();
    final initial = trimmed.isNotEmpty
        ? trimmed.characters.first.toUpperCase()
        : '?';
    final hasPhoto = avatarBytes != null && avatarBytes!.isNotEmpty;
    final hasFrame = !isGroup && frame != DrimAvatarFrame.none && frame.colors.length >= 2;
    final ringStroke = hasFrame ? (size * 0.052).clamp(2.0, 3.2) : 0.0;
    final innerGap = hasFrame ? (size * 0.036).clamp(1.4, 2.4) : 0.0;
    final innerSize = (size - (ringStroke + innerGap) * 2).clamp(14.0, size);

    final Widget coreCircle = ClipOval(
      child: SizedBox(
        width: innerSize,
        height: innerSize,
        child: hasPhoto
            ? Image(
                image: _DrimAvatarImageCache.providerFor(avatarBytes!),
                width: innerSize,
                height: innerSize,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.medium,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => _buildFallback(initial),
              )
            : _buildFallback(initial),
      ),
    );

    final Widget circle = hasFrame
        ? DrimAvatarFrameRing(
            frame: frame,
            size: size,
            cutoutColor: onlineDotCutout,
            child: coreCircle,
          )
        : coreCircle;

    if (!showOnlineDot) {
      return circle;
    }

    final dotSize = (size * 0.25).clamp(9.0, 14.0);
    final ringWidth = (size * 0.048).clamp(2.0, 2.8);

    // Presence dot lives outside ClipOval so it is never sliced.
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          circle,
          Positioned(
            right: -1,
            bottom: -1,
            child: Container(
              width: dotSize + ringWidth,
              height: dotSize + ringWidth,
              decoration: BoxDecoration(
                color: DrimColors.signalLive,
                shape: BoxShape.circle,
                border: Border.all(
                  color: onlineDotCutout,
                  width: ringWidth,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFallback(String initial) {
    final tone = _toneForLabel(label);
    return ColoredBox(
      color: isGroup ? DrimColors.surfaceRaised : tone.bg,
      child: Center(
        child: isGroup
            ? Icon(
                Icons.groups_rounded,
                size: size * 0.48,
                color: DrimColors.inkPrimary,
              )
            : Text(
                initial,
                style: TextStyle(
                  fontSize: size * 0.38,
                  fontWeight: FontWeight.w700,
                  color: tone.fg,
                  height: 1.0,
                ),
              ),
      ),
    );
  }
}

/// Overlapping dual-circle avatar stack for group conversations (v3 style).
class DrimGroupAvatar extends StatelessWidget {
  final String groupName;
  final List<({String nickname, Uint8List? avatarBytes})> members;
  final double size;
  final bool showOnlineDot;
  final Color cutoutColor;
  final DrimFinish finish;

  const DrimGroupAvatar({
    super.key,
    required this.groupName,
    this.members = const [],
    this.size = 54,
    this.showOnlineDot = false,
    this.cutoutColor = DrimColors.canvas,
    required this.finish,
  });

  @override
  Widget build(BuildContext context) {
    final mini = size * 0.62;
    final backLabel = members.length > 1
        ? members[1].nickname
        : (members.isNotEmpty ? members[0].nickname : groupName);
    final backBytes = members.length > 1 ? members[1].avatarBytes : null;
    final frontLabel = members.isNotEmpty ? members[0].nickname : groupName;
    final frontBytes = members.isNotEmpty ? members[0].avatarBytes : null;
    final dotSize = (size * 0.22).clamp(9.0, 12.5);

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            right: 0,
            top: 0,
            child: DrimAvatar(
              label: backLabel,
              avatarBytes: backBytes,
              size: mini,
              finish: finish,
            ),
          ),
          Positioned(
            left: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: cutoutColor,
                shape: BoxShape.circle,
              ),
              child: DrimAvatar(
                label: frontLabel,
                avatarBytes: frontBytes,
                size: mini - 2,
                finish: finish,
              ),
            ),
          ),
          if (showOnlineDot)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: dotSize + 3,
                height: dotSize + 3,
                decoration: BoxDecoration(
                  color: DrimColors.signalLive,
                  shape: BoxShape.circle,
                  border: Border.all(color: cutoutColor, width: 2.2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Calm uppercase/muted section label for grouped layouts.
class DrimSectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const DrimSectionHeader({
    super.key,
    required this.title,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: DrimType.section),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Subtle matte hairline divider.
class DrimDivider extends StatelessWidget {
  final double indent;
  final double endIndent;

  const DrimDivider({
    super.key,
    this.indent = 0,
    this.endIndent = 0,
  });

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 0.7,
      indent: indent,
      endIndent: endIndent,
      color: DrimColors.hairline,
    );
  }
}

/// DrimLink 4-bar RF signal indicator (accessible).
class DrimSignalMeter extends StatelessWidget {
  final int? rssi;
  final Color activeColor;

  const DrimSignalMeter({
    super.key,
    required this.rssi,
    this.activeColor = DrimColors.signalLive,
  });

  int get activeBars {
    final val = rssi;
    if (val == null) return 0;
    if (val >= -58) return 4;
    if (val >= -70) return 3;
    if (val >= -82) return 2;
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    final bars = activeBars;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(4, (i) {
        final height = 5.0 + (i * 3.0);
        final lit = i < bars;
        return Container(
          width: 3,
          height: height,
          margin: EdgeInsets.only(left: i == 0 ? 0 : 2.5),
          decoration: BoxDecoration(
            color: lit ? activeColor : DrimColors.hairline,
            borderRadius: BorderRadius.circular(1.5),
          ),
        );
      }),
    );
  }
}

/// Animated icon swap (e.g. Copy -> Check).
class DrimIconSwap extends StatelessWidget {
  final bool toggled;
  final IconData primaryIcon;
  final IconData toggledIcon;
  final Color primaryColor;
  final Color toggledColor;
  final double size;

  const DrimIconSwap({
    super.key,
    required this.toggled,
    required this.primaryIcon,
    required this.toggledIcon,
    this.primaryColor = DrimColors.inkSecondary,
    required this.toggledColor,
    this.size = 18,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedSwitcher(
      duration: reduceMotion ? Duration.zero : DrimTokens.stateTransition,
      switchInCurve: DrimTokens.curveOut,
      switchOutCurve: DrimTokens.curveOut,
      transitionBuilder: (child, anim) {
        if (reduceMotion) return child;
        return FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.88, end: 1.0).animate(anim),
            child: child,
          ),
        );
      },
      child: Icon(
        toggled ? toggledIcon : primaryIcon,
        key: ValueKey<bool>(toggled),
        size: size,
        color: toggled ? toggledColor : primaryColor,
      ),
    );
  }
}

/// iOS 26 Liquid Glass surface used STRICTLY for:
/// 1) The floating icon-only 3-tab bottom bar (`DrimLiquidTabBar`)
/// 2) The chat `+` attachment popover menu
///
/// Automatically falls back to crisp opaque matte when `reduceTransparency` is enabled in iOS Settings.
class DrimIosGlassSurface extends StatelessWidget {
  final double borderRadius;
  final bool reduceTransparency;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double? height;
  final Color? tintColor;
  final Widget child;

  const DrimIosGlassSurface({
    super.key,
    required this.borderRadius,
    required this.reduceTransparency,
    this.padding,
    this.width,
    this.height,
    this.tintColor,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);

    if (reduceTransparency) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: DrimColors.surfaceRaised,
          borderRadius: radius,
          border: Border.all(color: const Color(0x24FFFFFF), width: 0.9),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(140),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: padding != null
              ? Padding(padding: padding!, child: child)
              : child,
        ),
      );
    }

    final baseFill = tintColor ?? const Color(0xD91C1C22);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(135),
            blurRadius: 28,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
          child: Container(
            width: width,
            height: height,
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: const Color(0x2BFFFFFF), width: 0.9),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  // A gradient replaces the fill colour, so each stop is tinted over it.
                  Color.alphaBlend(Colors.white.withAlpha(24), baseFill),
                  Color.alphaBlend(Colors.white.withAlpha(6), baseFill),
                  Color.alphaBlend(Colors.black.withAlpha(14), baseFill),
                ],
                stops: const [0.0, 0.35, 1.0],
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Instagram-style floating glass tab bar, drawn by us where the system one is unavailable.
/// - A flat, borderless capsule marks the current tab
/// - While switching, the capsule turns into a glass lens that swells past the bar's edges,
///   then settles flat on the new tab
/// - Drag along the bar to scrub, with a rubber-band stretch past either end
/// - Reduce Motion moves the lens instantly; Reduce Transparency makes the bar opaque
class DrimLiquidTabBar extends StatefulWidget {
  final int currentIndex;
  final ValueChanged<int> onChanged;
  final int unreadCount;
  final int nearbyCount;
  final String userNickname;
  final Uint8List? userAvatarBytes;
  final DrimFinish finish;
  final bool reduceTransparency;
  final bool reduceMotion;

  const DrimLiquidTabBar({
    super.key,
    required this.currentIndex,
    required this.onChanged,
    this.unreadCount = 0,
    this.nearbyCount = 0,
    required this.userNickname,
    this.userAvatarBytes,
    required this.finish,
    this.reduceTransparency = false,
    this.reduceMotion = false,
  });

  @override
  State<DrimLiquidTabBar> createState() => _DrimLiquidTabBarState();
}

class _DrimLiquidTabBarState extends State<DrimLiquidTabBar>
    with TickerProviderStateMixin {
  static const double _barWidth = 300.0;
  static const double _barHeight = 64.0;
  static const double _innerPad = 4.0;
  static const double _slotW = (_barWidth - _innerPad * 2) / 3;

  late final AnimationController _settleCtrl;
  // 0 = lens at rest inside the bar, 1 = lens fully swollen.
  late final AnimationController _liftCtrl;
  // Normalized lens slot index in [0.0, 2.0] — immune to border/padding rounding.
  double _lensPos = 0.0;
  double _startLensPos = 0.0;
  double _targetLensPos = 0.0;
  double _dragRawPos = 0.0;
  double _overdrag = 0.0;
  double _startOverdrag = 0.0;
  bool _isDragging = false;
  int _hoverIndex = 0;

  @override
  void initState() {
    super.initState();
    _hoverIndex = widget.currentIndex.clamp(0, 2);
    _lensPos = _hoverIndex.toDouble();
    _targetLensPos = _lensPos;
    _settleCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    )
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && !_isDragging) {
          _liftCtrl.reverse();
        }
      })
      ..addListener(() {
        final t = DrimTokens.curveSpring.transform(_settleCtrl.value);
        setState(() {
          _lensPos = (_startLensPos + (_targetLensPos - _startLensPos) * t)
              .clamp(0.0, 2.0);
          _overdrag = _startOverdrag *
              (1.0 - DrimTokens.curveOut.transform(_settleCtrl.value));
        });
      });
    _liftCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 160),
      reverseDuration: const Duration(milliseconds: 240),
    )..addListener(() => setState(() {}));
  }

  @override
  void didUpdateWidget(covariant DrimLiquidTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex && !_isDragging) {
      _hoverIndex = widget.currentIndex.clamp(0, 2);
      _animateToIndex(_hoverIndex);
    }
  }

  @override
  void dispose() {
    _settleCtrl.dispose();
    _liftCtrl.dispose();
    super.dispose();
  }

  bool get _noMotion =>
      widget.reduceMotion || MediaQuery.disableAnimationsOf(context);

  double _rubber(double overPx) {
    if (overPx == 0) return 0;
    final sign = overPx < 0 ? -1.0 : 1.0;
    return sign * 18.0 * (1.0 - math.exp(-overPx.abs() / 72.0));
  }

  void _animateToIndex(int index) {
    final target = index.clamp(0, 2).toDouble();
    if (_noMotion) {
      _settleCtrl.stop();
      _liftCtrl.value = 0;
      setState(() {
        _lensPos = target;
        _overdrag = 0.0;
      });
      return;
    }
    _startLensPos = _lensPos;
    _targetLensPos = target;
    _startOverdrag = _overdrag;
    _liftCtrl.forward();
    _settleCtrl.forward(from: 0);
  }

  void _handleTapTab(int index) {
    if (index == widget.currentIndex) return;
    HapticFeedback.selectionClick();
    widget.onChanged(index);
    _hoverIndex = index;
    _animateToIndex(index);
  }

  void _onDragStart(DragStartDetails details) {
    _settleCtrl.stop();
    _isDragging = true;
    _dragRawPos = _lensPos;
    _overdrag = 0.0;
    _hoverIndex = widget.currentIndex;
    if (!_noMotion) _liftCtrl.forward();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    _dragRawPos += details.delta.dx / _slotW;
    final clampedPos = _dragRawPos.clamp(0.0, 2.0);
    final rawOverPx = (_dragRawPos - clampedPos) * _slotW;
    final newHover = clampedPos.round().clamp(0, 2);
    if (newHover != _hoverIndex) {
      _hoverIndex = newHover;
      HapticFeedback.selectionClick();
    }
    setState(() {
      _lensPos = clampedPos;
      _overdrag = _rubber(rawOverPx);
    });
  }

  void _onDragEnd([DragEndDetails? _]) {
    // Every plain tap also cancels the drag recogniser.
    if (!_isDragging) return;
    _isDragging = false;
    final targetIdx = _lensPos.round().clamp(0, 2);
    _hoverIndex = targetIdx;
    if (targetIdx != widget.currentIndex) {
      widget.onChanged(targetIdx);
    }
    _animateToIndex(targetIdx);
  }

  @override
  Widget build(BuildContext context) {
    final overFrac = (_overdrag.abs() / 18.0).clamp(0.0, 1.0);
    final stretchX = 1.0 + (overFrac * 0.075);
    final stretchY = 1.0 - (overFrac * 0.032);
    final lift = Curves.easeOut.transform(_liftCtrl.value);
    // Longest halfway through the trip, and longer the further it travels.
    final travel = _settleCtrl.isAnimating
        ? (_targetLensPos - _startLensPos).abs() *
            math.sin(math.pi * _settleCtrl.value)
        : 0.0;
    final lensW = _slotW * (1.0 + lift * 0.26 + travel * 0.24);
    final lensH = _barHeight - _innerPad * 2 + lift * 36;
    final lensCenter = _innerPad + (_lensPos + 0.5) * _slotW;
    final activeVisualIndex = _isDragging ? _hoverIndex : widget.currentIndex;
    final noMotion = _noMotion;

    return Semantics(
      container: true,
      label: 'Navigation bar',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: _onDragStart,
        onHorizontalDragUpdate: _onDragUpdate,
        onHorizontalDragEnd: _onDragEnd,
        onHorizontalDragCancel: () => _onDragEnd(),
        child: Transform.translate(
          offset: Offset(_overdrag * 0.55, 0),
          child: Transform.scale(
            scaleX: stretchX,
            scaleY: stretchY,
            alignment: _overdrag < 0
                ? Alignment.centerRight
                : (_overdrag > 0 ? Alignment.centerLeft : Alignment.center),
            child: SizedBox(
              width: _barWidth,
              height: _barHeight,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  DrimIosGlassSurface(
                    width: _barWidth,
                    height: _barHeight,
                    borderRadius: DrimTokens.radiusPill,
                    reduceTransparency: widget.reduceTransparency,
                    tintColor: const Color(0xA61C1C1E),
                    child: const SizedBox.shrink(),
                  ),
                  // Outside the glass surface, which clips, so it can swell past the edges.
                  Positioned(
                    left: lensCenter - lensW / 2,
                    top: (_barHeight - lensH) / 2,
                    width: lensW,
                    height: lensH,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius:
                            BorderRadius.circular(DrimTokens.radiusPill),
                        color: Color.lerp(
                          const Color(0x26FFFFFF),
                          const Color(0xF234343A),
                          lift,
                        ),
                        border: Border.all(
                          color: Colors.white.withAlpha((lift * 110).round()),
                          width: 0.8,
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(_innerPad),
                    child: Row(
                      children: [
                        Expanded(
                          child: _TabSlot(
                            onTap: () => _handleTapTab(0),
                            child: _bounceIcon(
                              active: activeVisualIndex == 0,
                              noMotion: noMotion,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  CustomPaint(
                                    size: const Size.square(27),
                                    painter: _TabIconPainter.chat(
                                      filled: activeVisualIndex == 0,
                                    ),
                                  ),
                                  if (widget.unreadCount > 0)
                                    Positioned(
                                      right: -3,
                                      top: -2,
                                      child: Container(
                                        width: 10,
                                        height: 10,
                                        decoration: const BoxDecoration(
                                          color: DrimColors.danger,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: _TabSlot(
                            onTap: () => _handleTapTab(1),
                            child: _bounceIcon(
                              active: activeVisualIndex == 1,
                              noMotion: noMotion,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  CustomPaint(
                                    size: const Size.square(27),
                                    painter: _TabIconPainter.nearby(
                                      filled: activeVisualIndex == 1,
                                    ),
                                  ),
                                  if (widget.nearbyCount > 0)
                                    Positioned(
                                      right: -3,
                                      top: -2,
                                      child: Container(
                                        width: 9,
                                        height: 9,
                                        decoration: const BoxDecoration(
                                          color: DrimColors.signalLive,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: _TabSlot(
                            onTap: () => _handleTapTab(2),
                            child: _bounceIcon(
                              active: activeVisualIndex == 2,
                              noMotion: noMotion,
                              child: DrimAvatar(
                                label: widget.userNickname,
                                avatarBytes: widget.userAvatarBytes,
                                size: 28,
                                finish: widget.finish,
                              ),
                            ),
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
      ),
    );
  }

  Widget _bounceIcon({
    required bool active,
    required bool noMotion,
    required Widget child,
  }) {
    return AnimatedScale(
      scale: active ? 1.08 : 0.96,
      duration: noMotion ? Duration.zero : const Duration(milliseconds: 220),
      curve: DrimTokens.curveSpring,
      child: child,
    );
  }
}

/// Rounded 24-unit line icons matching the SF Symbols on the native bar.
class _TabIconPainter extends CustomPainter {
  final bool isChat;
  final bool filled;

  const _TabIconPainter.chat({required this.filled}) : isChat = true;
  const _TabIconPainter.nearby({required this.filled}) : isChat = false;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final stroke = Paint()
      ..color = DrimColors.inkPrimary
      ..style = PaintingStyle.stroke
      ..strokeWidth = filled && !isChat ? 2.6 : 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = DrimColors.inkPrimary;

    if (isChat) {
      // A circle, open at the lower left where the tail pokes out.
      final bubble = Path()
        ..moveTo(3, 21)
        ..lineTo(4.4, 16.6)
        ..arcToPoint(
          const Offset(7.6, 19.8),
          radius: const Radius.circular(9),
          largeArc: true,
        )
        ..close();
      if (filled) canvas.drawPath(bubble, fill);
      canvas.drawPath(bubble, stroke);
      return;
    }

    const center = Offset(12, 12);
    canvas.drawCircle(center, filled ? 2.8 : 2.2, fill);
    for (final radius in const [6.0, 10.2]) {
      final rect = Rect.fromCircle(center: center, radius: radius);
      canvas.drawArc(rect, -math.pi / 4, math.pi / 2, false, stroke);
      canvas.drawArc(rect, math.pi * 3 / 4, math.pi / 2, false, stroke);
    }
  }

  @override
  bool shouldRepaint(_TabIconPainter old) =>
      old.filled != filled || old.isChat != isChat;
}

class _TabSlot extends StatelessWidget {
  final VoidCallback onTap;
  final Widget child;

  const _TabSlot({
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(child: child),
      ),
    );
  }
}

/// Pixel-aligned concentric Send / Mic action button inside a 44px (`radius: 22`) composer pill.
///
/// Geometry: `34×34` circle (`radius: 17`) with `5px` top, right, and bottom inset (`5 + 34 + 5 = 44px`,
/// `22 - 17 = 5px` uniform concentric margin). Morphs smoothly between Mic and Send with spring scale,
/// plus a crisp upward launch pulse when Send is tapped.
class DrimComposerActionBtn extends StatefulWidget {
  final bool canSend;
  final Color accent;
  final Color accentInk;
  final bool reduceMotion;
  final VoidCallback onSend;
  final VoidCallback onMic;

  const DrimComposerActionBtn({
    super.key,
    required this.canSend,
    required this.accent,
    required this.accentInk,
    this.reduceMotion = false,
    required this.onSend,
    required this.onMic,
  });

  @override
  State<DrimComposerActionBtn> createState() => _DrimComposerActionBtnState();
}

class _DrimComposerActionBtnState extends State<DrimComposerActionBtn>
    with SingleTickerProviderStateMixin {
  bool _pressed = false;
  late final AnimationController _launchCtrl;

  @override
  void initState() {
    super.initState();
    _launchCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
  }

  @override
  void dispose() {
    _launchCtrl.dispose();
    super.dispose();
  }

  void _handleTap() {
    if (widget.canSend) {
      if (!widget.reduceMotion && !MediaQuery.disableAnimationsOf(context)) {
        _launchCtrl.forward(from: 0);
      }
      widget.onSend();
    } else {
      widget.onMic();
    }
  }

  @override
  Widget build(BuildContext context) {
    final noMotion =
        widget.reduceMotion || MediaQuery.disableAnimationsOf(context);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: _handleTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 5, 5, 5),
        child: AnimatedBuilder(
          animation: _launchCtrl,
          builder: (context, child) {
            final t = _launchCtrl.value;
            // Subtle spring pulse when launching a sent message
            final pulse = (_launchCtrl.isAnimating && !noMotion)
                ? (1.0 - 0.14 * math.sin(t * math.pi))
                : 1.0;
            final pressScale = (!noMotion && _pressed) ? 0.90 : 1.0;
            return Transform.scale(
              scale: pressScale * pulse,
              child: child,
            );
          },
          child: AnimatedSwitcher(
            duration:
                noMotion ? Duration.zero : const Duration(milliseconds: 190),
            switchInCurve: DrimTokens.curveSpring,
            switchOutCurve: DrimTokens.curveOut,
            transitionBuilder: (child, anim) {
              if (noMotion) return child;
              return FadeTransition(
                opacity: anim,
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.72, end: 1.0).animate(anim),
                  child: child,
                ),
              );
            },
            child: widget.canSend
                ? Container(
                    key: const ValueKey<String>('composer_send'),
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: widget.accent,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.arrow_upward_rounded,
                      size: 19,
                      color: widget.accentInk,
                    ),
                  )
                : Container(
                    key: const ValueKey<String>('composer_mic'),
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: DrimColors.surfaceHover,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.mic_none_rounded,
                      size: 18,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Smooth iMessage / Instagram DM bubble entrance animation for newly sent & newly received messages.
///
/// - Outgoing messages spring up from bottom-right (the Send button corner).
/// - Incoming messages spring in from bottom-left (the sender avatar corner).
/// - Existing history messages (`animate: false`) render directly with zero wrapper overhead
///   so swipe-to-reveal timestamps and swipe-to-reply gestures are never clipped.
class DrimMessageEntrance extends StatefulWidget {
  final bool animate;
  final bool isOutgoing;
  final bool reduceMotion;
  final VoidCallback? onCompleted;
  final Widget child;

  const DrimMessageEntrance({
    super.key,
    required this.animate,
    required this.isOutgoing,
    this.reduceMotion = false,
    this.onCompleted,
    required this.child,
  });

  @override
  State<DrimMessageEntrance> createState() => _DrimMessageEntranceState();
}

class _DrimMessageEntranceState extends State<DrimMessageEntrance>
    with SingleTickerProviderStateMixin {
  // Keeps the child's state (avatar drop) alive when the wrapper is removed.
  final GlobalKey _childKey = GlobalKey();
  AnimationController? _ctrl;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    if (widget.animate && !widget.reduceMotion) {
      final c = AnimationController(
        vsync: this,
        duration: Duration(milliseconds: widget.isOutgoing ? 260 : 290),
      );
      _ctrl = c;
      c.addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() => _finished = true);
          widget.onCompleted?.call();
        }
      });
      c.forward();
    } else {
      _finished = true;
      if (widget.animate) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          widget.onCompleted?.call();
        });
      }
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _ctrl;
    final keyedChild = KeyedSubtree(key: _childKey, child: widget.child);
    if (_finished ||
        c == null ||
        widget.reduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      return keyedChild;
    }

    return AnimatedBuilder(
      animation: c,
      builder: (context, child) {
        final raw = c.value;
        final opacity = Curves.easeOut.transform((raw / 0.50).clamp(0.0, 1.0));
        final moveT = DrimTokens.curveOut.transform(raw);
        final springT = widget.isOutgoing
            ? DrimTokens.curveSpring.transform(raw)
            : DrimTokens.curveOut.transform(raw);
        final heightFactor =
            DrimTokens.curveOut.transform((raw / 0.80).clamp(0.0, 1.0));

        final dx = widget.isOutgoing ? (1.0 - moveT) * 6.0 : (1.0 - moveT) * -6.0;
        final dy = (1.0 - moveT) * (widget.isOutgoing ? 14.0 : 8.0);
        final scale = widget.isOutgoing
            ? 0.88 + (0.12 * springT)
            : 0.94 + (0.06 * springT);

        // Incoming rows stay unclipped so the dropping avatar and its frame are never cut.
        return ClipRect(
          clipBehavior: widget.isOutgoing ? Clip.hardEdge : Clip.none,
          child: Align(
            alignment: widget.isOutgoing
                ? Alignment.bottomRight
                : Alignment.bottomLeft,
            heightFactor: heightFactor.clamp(0.05, 1.0),
            child: Opacity(
              opacity: opacity,
              child: Transform.translate(
                offset: Offset(dx, dy),
                child: Transform.scale(
                  scale: scale,
                  alignment: widget.isOutgoing
                      ? Alignment.bottomRight
                      : Alignment.bottomLeft,
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
      child: keyedChild,
    );
  }
}

/// Smoothly glides the sender avatar down from the previous grouped bubble to
/// sit beside a newly received consecutive message.
///
/// Uses a self-contained AnimationController with a critically-damped ease-out
/// curve (no bounce jitter) so parent rebuilds or entrance completion never
/// abort or snap the avatar mid-flight.
class DrimAvatarDrop extends StatefulWidget {
  final bool animate;
  final Widget child;

  const DrimAvatarDrop({super.key, required this.animate, required this.child});

  @override
  State<DrimAvatarDrop> createState() => _DrimAvatarDropState();
}

class _DrimAvatarDropState extends State<DrimAvatarDrop>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;
  Animation<double>? _dyAnim;

  @override
  void initState() {
    super.initState();
    if (widget.animate) {
      final ctrl = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 280),
      );
      _ctrl = ctrl;
      _dyAnim = Tween<double>(begin: -28.0, end: 0.0).animate(
        CurvedAnimation(parent: ctrl, curve: Curves.easeOutCubic),
      );
      ctrl.forward();
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dyAnim = _dyAnim;
    if (dyAnim == null || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: dyAnim,
        builder: (context, child) => Transform.translate(
          offset: Offset(0, dyAnim.value),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

/// Calm, slow-breathing radar ripples behind the Nearby proximity rings.
/// Respects `reduceMotion` and pauses when Bluetooth listening is off.
class DrimRadarBreathingRipple extends StatefulWidget {
  final double size;
  final Color accent;
  final bool active;
  final bool reduceMotion;

  const DrimRadarBreathingRipple({
    super.key,
    this.size = 288,
    required this.accent,
    this.active = true,
    this.reduceMotion = false,
  });

  @override
  State<DrimRadarBreathingRipple> createState() =>
      _DrimRadarBreathingRippleState();
}

class _DrimRadarBreathingRippleState extends State<DrimRadarBreathingRipple>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    );
    IdleMotion.isQuiet.addListener(_syncRunning);
    _syncRunning();
  }

  void _syncRunning() {
    if (widget.active &&
        !widget.reduceMotion &&
        !IdleMotion.isQuiet.value) {
      if (!_ctrl.isAnimating) _ctrl.repeat();
    } else {
      if (_ctrl.isAnimating) _ctrl.stop();
    }
  }

  @override
  void didUpdateWidget(covariant DrimRadarBreathingRipple oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active ||
        oldWidget.reduceMotion != widget.reduceMotion) {
      _syncRunning();
    }
  }

  @override
  void dispose() {
    IdleMotion.isQuiet.removeListener(_syncRunning);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active ||
        widget.reduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      return SizedBox(width: widget.size, height: widget.size);
    }
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) => CustomPaint(
        size: Size(widget.size, widget.size),
        painter: _RadarRipplePainter(
          progress: _ctrl.value,
          accent: widget.accent,
        ),
      ),
    );
  }
}

class _RadarRipplePainter extends CustomPainter {
  final double progress;
  final Color accent;

  const _RadarRipplePainter({
    required this.progress,
    required this.accent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = (size.width / 2) - 10.0;
    const minR = 30.0;

    // Signature slow rotating radar sweep cone (subtle atmospheric beam)
    final sweepAngle = progress * math.pi * 2.0;
    final sweepRect = Rect.fromCircle(center: center, radius: maxR);
    final sweepPaint = Paint()
      ..shader = SweepGradient(
        // Full circle: a shorter arc clamps its last colour over the rest of the disc.
        colors: [
          accent.withAlpha(0),
          accent.withAlpha(0),
          accent.withAlpha(34),
        ],
        stops: const [0.0, 0.72, 1.0],
        transform: GradientRotation(sweepAngle),
      ).createShader(sweepRect);
    canvas.drawCircle(center, maxR, sweepPaint);

    // Expanding breathing ripple rings
    for (var i = 0; i < 2; i++) {
      final t = (progress + i * 0.5) % 1.0;
      final eased = Curves.easeOut.transform(t);
      final radius = minR + (maxR - minR) * eased;
      final alpha = ((1.0 - t) * (1.0 - t) * 44).round().clamp(0, 46);
      if (alpha <= 0) continue;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.35
        ..color = accent.withAlpha(alpha);
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RadarRipplePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.accent != accent;
}
