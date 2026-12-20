import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ble_transport/ble_transport_service.dart';
import '../theme/drim_theme.dart';

/// Tactile press wrapper respecting iOS 44pt minimum touch target and Reduced Motion.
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
      scale: (!reduceMotion && _pressed && enabled) ? 0.98 : 1.0,
      duration: reduceMotion ? Duration.zero : DrimTokens.microFast,
      curve: DrimTokens.curveOut,
      child: AnimatedOpacity(
        opacity: !enabled ? 0.42 : (_pressed ? 0.82 : 1.0),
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

/// Official DrimLink brand logo emblem used across AppBar, Onboarding, and Passes.
/// Uses the generated high-res `assets/icon/app_icon.png` asset with vector fallback.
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
    final radius = (size * 0.24).clamp(6.0, 14.0);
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
    final stroke = (w * 0.105).clamp(1.8, 4.5);

    final linkPaint = Paint()
      ..color = DrimColors.inkPrimary
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;

    final r1 = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.08, w * 0.24, w * 0.54, w * 0.34),
      Radius.circular(w * 0.17),
    );
    final r2 = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.38, w * 0.42, w * 0.54, w * 0.34),
      Radius.circular(w * 0.17),
    );

    canvas.drawRRect(r1, linkPaint);
    canvas.drawRRect(r2, linkPaint);

    // Single crisp accent node at the link intersection
    final dotPaint = Paint()..color = accent;
    canvas.drawCircle(
      Offset(w * 0.50, w * 0.50),
      (w * 0.105).clamp(2.2, 5.0),
      dotPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _DrimBrandMarkPainter oldDelegate) {
    return oldDelegate.accent != accent;
  }
}

/// Structured avatar displaying a compressed profile photo or crisp monogram fallback.
class DrimAvatar extends StatelessWidget {
  final String label;
  final Uint8List? avatarBytes;
  final double size;
  final bool highlighted;
  final DrimFinish finish;
  final bool isGroup;

  const DrimAvatar({
    super.key,
    required this.label,
    this.avatarBytes,
    this.size = 44,
    this.highlighted = false,
    required this.finish,
    this.isGroup = false,
  });

  @override
  Widget build(BuildContext context) {
    final radius = (size * 0.24).clamp(8.0, 14.0);
    final initial = label.trim().isNotEmpty
        ? label.trim().characters.first.toUpperCase()
        : '?';
    final hasPhoto = avatarBytes != null && avatarBytes!.isNotEmpty;

    if (hasPhoto) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox(
          width: size,
          height: size,
          child: Image.memory(
            avatarBytes!,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => _buildFallbackBox(radius, initial),
          ),
        ),
      );
    }

    return _buildFallbackBox(radius, initial);
  }

  Widget _buildFallbackBox(double radius, String initial) {
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: highlighted ? finish.accentMuted : DrimColors.surfaceRaised,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: highlighted ? finish.bubbleBorder : DrimColors.hairline,
        ),
      ),
      child: _buildFallback(initial),
    );
  }

  Widget _buildFallback(String initial) {
    if (isGroup) {
      return Icon(
        Icons.workspaces_outline,
        size: size * 0.45,
        color: highlighted ? finish.accent : DrimColors.inkPrimary,
      );
    }
    return Text(
      initial,
      style: TextStyle(
        fontSize: size * 0.36,
        fontWeight: FontWeight.w600,
        color: highlighted ? finish.accent : DrimColors.inkPrimary,
      ),
    );
  }
}

/// DrimLink's signature 4-bar RF signal meter converting real BLE RSSI into visual bars.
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
    final desc = rssi == null
        ? 'Out of Bluetooth range'
        : 'Signal strength $bars of 4 bars, $rssi dBm';

    return Semantics(
      label: desc,
      child: Row(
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
      ),
    );
  }
}

/// Animated icon swap (e.g. Copy -> Check) using Jakub Krehel's scale + opacity transition.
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

/// The ONE rich crafted visual moment on the Home Screen:
/// A field-transceiver proximity dial plotting live nearby BLE nodes by real RSSI distance.
/// Zero infinite loop — sweeps once only when user explicitly taps Scan!
class DrimProximityFieldCard extends StatefulWidget {
  final bool bleReady;
  final String statusDetail;
  final List<NearbyBlePeer> nearbyPeers;
  final Set<String> pairedFriendIds;
  final Color accent;
  final Future<void> Function() onRefreshScan;

  const DrimProximityFieldCard({
    super.key,
    required this.bleReady,
    required this.statusDetail,
    required this.nearbyPeers,
    required this.pairedFriendIds,
    required this.accent,
    required this.onRefreshScan,
  });

  @override
  State<DrimProximityFieldCard> createState() => _DrimProximityFieldCardState();
}

class _DrimProximityFieldCardState extends State<DrimProximityFieldCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweepCtrl;

  @override
  void initState() {
    super.initState();
    _sweepCtrl = AnimationController(
      vsync: this,
      duration: DrimTokens.radarSweep,
    );
  }

  @override
  void dispose() {
    _sweepCtrl.dispose();
    super.dispose();
  }

  Future<void> _triggerScan() async {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (!reduceMotion && !_sweepCtrl.isAnimating) {
      _sweepCtrl.forward(from: 0);
    }
    await widget.onRefreshScan();
  }

  @override
  Widget build(BuildContext context) {
    final friendNearbyCount = widget.nearbyPeers
        .where(
          (p) =>
              p.userId != null &&
              widget.pairedFriendIds.contains(p.userId!.toLowerCase()),
        )
        .length;

    return Container(
      padding: const EdgeInsets.all(DrimTokens.s16),
      decoration: BoxDecoration(
        color: DrimColors.surface,
        borderRadius: BorderRadius.circular(DrimTokens.radiusPanel),
        border: Border.all(color: DrimColors.hairline),
      ),
      child: Row(
        children: [
          // Left: Precision Proximity Dial
          SizedBox(
            width: 88,
            height: 88,
            child: AnimatedBuilder(
              animation: _sweepCtrl,
              builder: (context, _) {
                return CustomPaint(
                  painter: _ProximityDialPainter(
                    bleReady: widget.bleReady,
                    peers: widget.nearbyPeers,
                    pairedFriendIds: widget.pairedFriendIds,
                    accent: widget.accent,
                    sweepProgress:
                        _sweepCtrl.isAnimating ? _sweepCtrl.value : null,
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: DrimTokens.s16),

          // Right: Calm Instrument Readout + Action
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: widget.bleReady
                            ? DrimColors.signalLive
                            : DrimColors.warning,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.bleReady
                            ? 'Bluetooth mesh radio active'
                            : 'Bluetooth radio paused',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: DrimColors.inkSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  widget.bleReady
                      ? '${widget.nearbyPeers.length} in range · $friendNearbyCount paired'
                      : widget.statusDetail,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                    color: DrimColors.inkPrimary,
                    fontFeatures: DrimType.tabular,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.bleReady
                            ? 'Direct P2P · E2EE ChaCha20'
                            : 'Enable Bluetooth in Settings',
                        overflow: TextOverflow.ellipsis,
                        style: DrimType.meta,
                      ),
                    ),
                    DrimTouchable(
                      haptic: true,
                      semanticLabel: 'Scan nearby Bluetooth nodes',
                      onTap: _triggerScan,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: DrimColors.surfaceRaised,
                          borderRadius:
                              BorderRadius.circular(DrimTokens.radiusControl),
                          border: Border.all(color: DrimColors.hairline),
                        ),
                        child: const Text(
                          'Scan',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: DrimColors.inkPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProximityDialPainter extends CustomPainter {
  final bool bleReady;
  final List<NearbyBlePeer> peers;
  final Set<String> pairedFriendIds;
  final Color accent;
  final double? sweepProgress;

  const _ProximityDialPainter({
    required this.bleReady,
    required this.peers,
    required this.pairedFriendIds,
    required this.accent,
    required this.sweepProgress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = math.min(size.width, size.height) / 2 - 2;

    final dialBg = Paint()..color = DrimColors.canvas;
    canvas.drawCircle(center, outerR, dialBg);

    final ringPaint = Paint()
      ..color = DrimColors.hairline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    // 3 concentric range rings (near / mid / outer BLE range)
    canvas.drawCircle(center, outerR, ringPaint);
    canvas.drawCircle(center, outerR * 0.66, ringPaint);
    canvas.drawCircle(center, outerR * 0.34, ringPaint);

    // Subtle crosshair ticks
    final tickPaint = Paint()
      ..color = DrimColors.hairline.withAlpha(150)
      ..strokeWidth = 1.0;
    canvas.drawLine(
      Offset(center.dx - outerR, center.dy),
      Offset(center.dx + outerR, center.dy),
      tickPaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - outerR),
      Offset(center.dx, center.dy + outerR),
      tickPaint,
    );

    // User-triggered single scan sweep (zero idle animation!)
    if (sweepProgress != null) {
      final angle = (sweepProgress! * math.pi * 2) - (math.pi / 2);
      final sweepRect = Rect.fromCircle(center: center, radius: outerR);
      final sweepPaint = Paint()
        ..color = accent.withAlpha(((1.0 - sweepProgress!) * 75).round())
        ..style = PaintingStyle.fill;
      canvas.drawArc(sweepRect, angle - 0.55, 0.55, true, sweepPaint);
    }

    // Center node (You)
    final selfPaint = Paint()
      ..color = bleReady ? DrimColors.inkPrimary : DrimColors.inkMuted;
    canvas.drawCircle(center, 3.2, selfPaint);

    // Plot each discovered BLE peer deterministically by ID angle & RSSI radius
    for (final p in peers) {
      final hash = p.peripheralId.codeUnits.fold<int>(
        17,
        (acc, c) => (acc * 31 + c) & 0x7FFFFFFF,
      );
      final theta = (hash % 360) * (math.pi / 180.0);

      // Map RSSI [-42..-95 dBm] -> normalized distance [0.26..0.88]
      final clampedRssi = p.rssi.clamp(-95, -42);
      final norm = ((-42 - clampedRssi) / 53.0);
      final r = outerR * (0.26 + norm * 0.62);

      final pos = Offset(
        center.dx + math.cos(theta) * r,
        center.dy + math.sin(theta) * r,
      );

      final isFriend = p.userId != null &&
          pairedFriendIds.contains(p.userId!.toLowerCase());
      final blipPaint = Paint()
        ..color = isFriend ? accent : DrimColors.inkSecondary;

      canvas.drawCircle(pos, isFriend ? 4.0 : 2.8, blipPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ProximityDialPainter oldDelegate) {
    return oldDelegate.bleReady != bleReady ||
        oldDelegate.peers != peers ||
        oldDelegate.accent != accent ||
        oldDelegate.sweepProgress != sweepProgress;
  }
}

/// Physical festival laminate card painter with lanyard slot & ticket side notches.
class BackstagePassPainter extends CustomPainter {
  final Color surfaceColor;
  final Color borderColor;
  final Color accentColor;
  final double dividerY;

  const BackstagePassPainter({
    required this.surfaceColor,
    required this.borderColor,
    required this.accentColor,
    required this.dividerY,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const r = 20.0;
    const notchR = 10.0;
    final ny = dividerY.clamp(60.0, size.height - 60.0);

    final path = Path()
      ..moveTo(r, 0)
      ..lineTo(size.width - r, 0)
      ..arcToPoint(
        Offset(size.width, r),
        radius: const Radius.circular(r),
      )
      ..lineTo(size.width, ny - notchR)
      ..arcToPoint(
        Offset(size.width, ny + notchR),
        radius: const Radius.circular(notchR),
        clockwise: false,
      )
      ..lineTo(size.width, size.height - r)
      ..arcToPoint(
        Offset(size.width - r, size.height),
        radius: const Radius.circular(r),
      )
      ..lineTo(r, size.height)
      ..arcToPoint(
        Offset(0, size.height - r),
        radius: const Radius.circular(r),
      )
      ..lineTo(0, ny + notchR)
      ..arcToPoint(
        Offset(0, ny - notchR),
        radius: const Radius.circular(notchR),
        clockwise: false,
      )
      ..lineTo(0, r)
      ..arcToPoint(
        const Offset(r, 0),
        radius: const Radius.circular(r),
      )
      ..close();

    // Top lanyard punch slot
    final slotRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(size.width / 2, 16),
        width: 44,
        height: 6,
      ),
      const Radius.circular(3),
    );
    final finalPath = Path.combine(
      PathOperation.difference,
      path,
      Path()..addRRect(slotRect),
    );

    canvas.drawPath(finalPath, Paint()..color = surfaceColor);

    // Top accent strip bar (4px precision bar)
    final barPaint = Paint()
      ..color = accentColor
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(size.width * 0.34, 29),
      Offset(size.width * 0.66, 29),
      barPaint,
    );

    canvas.drawPath(
      finalPath,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Perforated dashed ticket divider between notches
    final dashPaint = Paint()
      ..color = borderColor
      ..strokeWidth = 1.0;
    var x = notchR + 8;
    final maxX = size.width - notchR - 8;
    while (x < maxX) {
      canvas.drawLine(Offset(x, ny), Offset(math.min(x + 5, maxX), ny), dashPaint);
      x += 10;
    }
  }

  @override
  bool shouldRepaint(covariant BackstagePassPainter oldDelegate) {
    return oldDelegate.accentColor != accentColor ||
        oldDelegate.dividerY != dividerY;
  }
}
