import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../mesh_router/crowd_simulator.dart';
import '../l10n/drim_l10n.dart';
import '../theme/drim_theme.dart';
import '../widgets/drim_primitives.dart';

/// In-app Interactive Festival Crowd Mesh Lab (simulates 30–140 people in a 120m concert venue).
class CrowdSimScreen extends StatefulWidget {
  final DrimFinish finish;

  const CrowdSimScreen({super.key, required this.finish});

  @override
  State<CrowdSimScreen> createState() => _CrowdSimScreenState();
}

class _CrowdSimScreenState extends State<CrowdSimScreen> {
  final CrowdMeshSimulator _sim = CrowdMeshSimulator();

  int _crowdSize = 100;
  double _adoptionPct = 0.40; // 40% of crowd has DrimLink installed
  int _maxTtl = 6;
  double _rfLoss = 0.12;

  late List<SimConcertNode> _nodes;
  CrowdSimResult? _result;
  int _msgSeq = 1;

  @override
  void initState() {
    super.initState();
    _regenerateAndFire();
  }

  void _regenerateAndFire() {
    _nodes = _sim.generateFestivalCrowd(
      totalPeople: _crowdSize,
      drimAdoptionFraction: _adoptionPct,
    );
    _fireTestPacket();
  }

  void _fireTestPacket() {
    _msgSeq++;
    final res = _sim.simulatePacketWave(
      nodes: _nodes,
      bleRangeMeters: 25.0,
      maxTtl: _maxTtl,
      rfPacketLossRate: _rfLoss,
      msgIdHex: _msgSeq.toRadixString(16).padLeft(16, '0'),
    );
    setState(() => _result = res);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = DrimL10n.of(context);
    final gutter = DrimTokens.pageGutter(context);
    final res = _result;
    final activeNodes = _nodes.where((n) => n.hasDrimLink).length;

    return Scaffold(
      backgroundColor: DrimColors.canvas,
      appBar: AppBar(
        backgroundColor: DrimColors.canvas,
        title: Text(
          l10n.simTitle,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.3,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              HapticFeedback.selectionClick();
              _regenerateAndFire();
            },
            child: Text(
              l10n.simRun,
              style: TextStyle(
                color: widget.finish.accent,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Arena Map Visualization
                  Container(
                    height: 236,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: DrimColors.surface,
                      borderRadius:
                          BorderRadius.circular(DrimTokens.radiusPanel),
                      border: Border.all(color: DrimColors.hairline),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Expanded(
                              child: Text(
                                'Main Stage (0m) → Rear Gate (120m)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: DrimType.meta,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '$activeNodes / $_crowdSize with DrimLink',
                              style: DrimType.monoFigure,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: CustomPaint(
                            size: Size.infinite,
                            painter: _ArenaSimPainter(
                              nodes: _nodes,
                              result: res,
                              accent: widget.finish.accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Metrics Row
                  if (res != null)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: DrimColors.surface,
                        borderRadius:
                            BorderRadius.circular(DrimTokens.radiusCard),
                        border: Border.all(
                          color: res.delivered
                              ? widget.finish.accent.withAlpha(110)
                              : DrimColors.danger,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _MetricBlock(
                              label: 'Outcome',
                              value: res.delivered
                                  ? '${res.hopCount} hops'
                                  : 'No bridge',
                              valueColor: res.delivered
                                  ? widget.finish.accent
                                  : DrimColors.danger,
                            ),
                          ),
                          Expanded(
                            child: _MetricBlock(
                              label: 'Distance',
                              value:
                                  '${res.straightLineMeters.round()}m',
                            ),
                          ),
                          Expanded(
                            child: _MetricBlock(
                              label: 'Est. time',
                              value: res.delivered
                                  ? '${res.estimatedLatencyMs}ms'
                                  : 'Queued',
                            ),
                          ),
                          Expanded(
                            child: _MetricBlock(
                              label: 'Loops blocked',
                              value: '${res.duplicatesSuppressed}',
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 16),

                  // Interactive Dials
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: DrimColors.surface,
                      borderRadius:
                          BorderRadius.circular(DrimTokens.radiusCard),
                      border: Border.all(color: DrimColors.hairline),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SliderRow(
                          label: 'Crowd size in arena',
                          valueText: '$_crowdSize people',
                          value: _crowdSize.toDouble(),
                          min: 30,
                          max: 150,
                          accent: widget.finish.accent,
                          onChanged: (v) {
                            _crowdSize = v.round();
                            _regenerateAndFire();
                          },
                        ),
                        _SliderRow(
                          label: 'People with DrimLink installed',
                          valueText: '${(_adoptionPct * 100).round()}%',
                          value: _adoptionPct,
                          min: 0.10,
                          max: 1.0,
                          accent: widget.finish.accent,
                          onChanged: (v) {
                            _adoptionPct = v;
                            _regenerateAndFire();
                          },
                        ),
                        _SliderRow(
                          label: 'Max relay hops (TTL)',
                          valueText: '$_maxTtl hops',
                          value: _maxTtl.toDouble(),
                          min: 1,
                          max: 7,
                          accent: widget.finish.accent,
                          onChanged: (v) {
                            _maxTtl = v.round();
                            _fireTestPacket();
                          },
                        ),
                        _SliderRow(
                          label: '2.4 GHz crowd packet loss',
                          valueText: '${(_rfLoss * 100).round()}%',
                          value: _rfLoss,
                          min: 0.0,
                          max: 0.35,
                          accent: widget.finish.accent,
                          onChanged: (v) {
                            _rfLoss = v;
                            _fireTestPacket();
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Clear architectural explanation answering hop-to-hop requirement
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: DrimColors.surface,
                      borderRadius:
                          BorderRadius.circular(DrimTokens.radiusCard),
                      border: Border.all(color: DrimColors.hairline),
                    ),
                    child: const Text(
                      'How hop-to-hop bridges work: Only phones with DrimLink open (bright dots) can relay packets — iOS & Android block unknown apps from hijacking Bluetooth on bystander phones (dim dots). Even at 30–40% festival adoption, 25m BLE hops bridge a 120m crowd while keeping every message 100% encrypted.',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: DrimColors.inkSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  DrimTouchable(
                    haptic: true,
                    semanticLabel: 'Send another simulated encrypted packet',
                    onTap: _fireTestPacket,
                    child: Container(
                      height: 50,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: DrimColors.inkPrimary,
                        borderRadius:
                            BorderRadius.circular(DrimTokens.radiusControl),
                      ),
                      child: const Text(
                        'Fire encrypted test packet',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: DrimColors.inkOnLight,
                        ),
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
  }
}

class _MetricBlock extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;

  const _MetricBlock({
    required this.label,
    required this.value,
    this.valueColor = DrimColors.inkPrimary,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: DrimType.meta),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: valueColor,
            fontFeatures: DrimType.tabular,
          ),
        ),
      ],
    );
  }
}

class _SliderRow extends StatelessWidget {
  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final Color accent;
  final ValueChanged<double> onChanged;

  const _SliderRow({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.accent,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                color: DrimColors.inkSecondary,
              ),
            ),
            Text(valueText, style: DrimType.monoFigure),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: accent,
            inactiveTrackColor: DrimColors.hairline,
            thumbColor: DrimColors.inkPrimary,
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            trackHeight: 3,
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _ArenaSimPainter extends CustomPainter {
  final List<SimConcertNode> nodes;
  final CrowdSimResult? result;
  final Color accent;

  const _ArenaSimPainter({
    required this.nodes,
    required this.result,
    required this.accent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final bgRect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(12),
    );
    canvas.drawRRect(bgRect, Paint()..color = DrimColors.canvas);

    Offset toPx(SimConcertNode n) {
      final px =
          (n.xMeters / CrowdMeshSimulator.arenaWidthMeters) * size.width;
      final py =
          (n.yMeters / CrowdMeshSimulator.arenaHeightMeters) * size.height;
      return Offset(px, py);
    }

    final byId = {for (final n in nodes) n.id: n};

    // Draw flood mesh relay edges (faint)
    if (result != null) {
      final floodPaint = Paint()
        ..color = DrimColors.hairline
        ..strokeWidth = 1.0;
      for (final e in result!.allTransmissions) {
        final a = byId[e.fromId];
        final b = byId[e.toId];
        if (a != null && b != null) {
          canvas.drawLine(toPx(a), toPx(b), floodPaint);
        }
      }

      // Draw winning shortest encrypted multi-hop path (accent)
      if (result!.winningPath.length >= 2) {
        final pathPaint = Paint()
          ..color = accent
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round;
        for (var i = 0; i < result!.winningPath.length - 1; i++) {
          final a = byId[result!.winningPath[i]]!;
          final b = byId[result!.winningPath[i + 1]]!;
          canvas.drawLine(toPx(a), toPx(b), pathPaint);
        }
      }
    }

    final winningSet = result?.winningPath.toSet() ?? const <int>{};
    final reachedSet = result?.reachedNodeIds ?? const <int>{};

    // Draw crowd nodes
    for (final n in nodes) {
      final p = toPx(n);
      if (n.id == 0 || n.id == 1) {
        // Endpoint rings (You & Friend)
        canvas.drawCircle(
          p,
          7.5,
          Paint()..color = n.id == 0 ? DrimColors.inkPrimary : accent,
        );
        canvas.drawCircle(p, 3.2, Paint()..color = DrimColors.canvas);
      } else if (!n.hasDrimLink) {
        // Bystander without DrimLink (cannot relay)
        canvas.drawCircle(
          p,
          2.2,
          Paint()..color = DrimColors.hairline,
        );
      } else if (winningSet.contains(n.id)) {
        // Active relay bridge on the winning path
        canvas.drawCircle(p, 4.5, Paint()..color = accent);
      } else if (reachedSet.contains(n.id)) {
        canvas.drawCircle(p, 3.0, Paint()..color = DrimColors.inkSecondary);
      } else {
        canvas.drawCircle(p, 2.6, Paint()..color = DrimColors.inkMuted);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ArenaSimPainter oldDelegate) => true;
}
