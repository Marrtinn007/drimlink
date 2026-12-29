import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/drim_controller.dart';
import '../l10n/drim_l10n.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';

/// Real delivery results measured on this phone, for walking tests with friends.
class FieldTestScreen extends StatefulWidget {
  final DrimController controller;

  const FieldTestScreen({super.key, required this.controller});

  @override
  State<FieldTestScreen> createState() => _FieldTestScreenState();
}

class _FieldTestScreenState extends State<FieldTestScreen> {
  ({DateTime startedAt, FieldTestStats stats, int? batteryUsed})? _result;
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    _load();
    _refresh = Timer.periodic(const Duration(seconds: 3), (_) => _load());
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final result = await widget.controller.readFieldTest();
    if (mounted) setState(() => _result = result);
  }

  Future<void> _start() async {
    HapticFeedback.selectionClick();
    await widget.controller.startFieldTest();
    await _load();
  }

  static String _duration(Duration d) {
    if (d.inHours > 0) return '${d.inHours} h ${d.inMinutes % 60} min';
    if (d.inMinutes > 0) return '${d.inMinutes} min ${d.inSeconds % 60} s';
    return '${d.inSeconds} s';
  }

  List<(String, String)> _rows(DrimL10n l10n) {
    final result = _result!;
    final stats = result.stats;
    final delay = stats.medianDelay;
    final percent =
        stats.sent == 0 ? 0 : (stats.delivered * 100 / stats.sent).round();
    return [
      (
        l10n.fieldTestDuration,
        _duration(DateTime.now().difference(result.startedAt)),
      ),
      (
        l10n.fieldTestDelivered,
        stats.sent == 0 ? '–' : '${stats.delivered}/${stats.sent} ($percent%)',
      ),
      (l10n.fieldTestDelay, delay == null ? '–' : _duration(delay)),
      (l10n.fieldTestHops, stats.maxHops == 0 ? '–' : '${stats.maxHops}'),
      (l10n.fieldTestNearby, '${widget.controller.nearbyPeers.length}'),
      (l10n.fieldTestCarrying, '${widget.controller.custodyCount}'),
      (
        l10n.fieldTestBattery,
        result.batteryUsed == null ? '–' : '${result.batteryUsed}%',
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = DrimL10n.of(context);
    final gutter = DrimTokens.pageGutter(context);
    final rows = _result == null ? null : _rows(l10n);
    return Scaffold(
      backgroundColor: DrimColors.canvas,
      appBar: AppBar(
        backgroundColor: DrimColors.canvas,
        title: Text(l10n.fieldTest, style: DrimType.title),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 32),
        children: [
          Text(l10n.fieldTestIntro, style: DrimType.meta),
          const SizedBox(height: 20),
          if (rows != null)
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: const TextStyle(
                          fontSize: 15,
                          color: DrimColors.inkSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      value,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        fontFeatures: DrimType.tabular,
                        color: DrimColors.inkPrimary,
                      ),
                    ),
                  ],
                ),
              ),
          const SizedBox(height: 16),
          Row(
            children: [
              FilledButton(
                onPressed: _start,
                child: Text(
                  rows == null ? l10n.fieldTestStart : l10n.fieldTestRestart,
                ),
              ),
              if (rows != null) ...[
                const SizedBox(width: 12),
                TextButton(
                  onPressed: () {
                    Clipboard.setData(
                      ClipboardData(
                        text: rows.map((r) => '${r.$1}: ${r.$2}').join('\n'),
                      ),
                    );
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(l10n.fieldTestCopied)),
                    );
                  },
                  child: Text(l10n.fieldTestCopy),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
