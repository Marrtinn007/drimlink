import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/drim_controller.dart';
import '../l10n/drim_l10n.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';
import '../widgets/drim_primitives.dart';

/// Clean Matte OLED Storage Usage & Auto-Delete Expiration manager.
class StorageScreen extends StatefulWidget {
  final DrimController controller;

  const StorageScreen({super.key, required this.controller});

  @override
  State<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<StorageScreen> {
  DrimController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    controller.refreshStorageStats();
  }

  Future<void> _confirmClearMedia(BuildContext context) async {
    final l10n = DrimL10n.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DrimColors.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
        ),
        title: Text(
          l10n.clearMediaConfirmTitle,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        content: Text(l10n.clearMediaConfirmBody, style: DrimType.meta),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              l10n.cancel,
              style: const TextStyle(color: DrimColors.inkSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              l10n.clearMediaTitle,
              style: const TextStyle(
                color: DrimColors.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      HapticFeedback.mediumImpact();
      final removed = await controller.clearStoredMedia();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.clearMediaDone(removed))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final l10n = DrimL10n.of(context);
        final finish = controller.activeFinish;
        final stats = controller.storageStats;
        final gutter = DrimTokens.pageGutter(context);

        final totalForBar = (stats.photoBytes +
                stats.voiceBytes +
                stats.custodyBytes +
                stats.otherBytes)
            .clamp(1, 1 << 30);

        return Scaffold(
          backgroundColor: DrimColors.canvas,
          appBar: AppBar(
            backgroundColor: DrimColors.canvas,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            title: Text(
              l10n.storageScreenTitle,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: DrimColors.inkPrimary,
              ),
            ),
          ),
          body: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(gutter, 10, gutter, 36),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Total usage summary card
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: DrimColors.surface,
                          borderRadius:
                              BorderRadius.circular(DrimTokens.radiusCard),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.storageUsedTotal,
                              style: const TextStyle(
                                fontSize: 13,
                                color: DrimColors.inkSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              DrimStorageStats.formatBytes(stats.dbFileBytes),
                              style: const TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w700,
                                color: DrimColors.inkPrimary,
                                fontFeatures: DrimType.tabular,
                                letterSpacing: -0.6,
                              ),
                            ),
                            const SizedBox(height: 14),
                            // Segmented horizontal usage bar
                            ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: SizedBox(
                                height: 8,
                                width: double.infinity,
                                child: stats.dbFileBytes <= 0
                                    ? const ColoredBox(
                                        color: DrimColors.surfaceRaised,
                                      )
                                    : Row(
                                        children: [
                                          if (stats.photoBytes > 0)
                                            Expanded(
                                              flex: ((stats.photoBytes /
                                                          totalForBar) *
                                                      1000)
                                                  .round()
                                                  .clamp(12, 1000),
                                              child: ColoredBox(
                                                color: finish.accent,
                                              ),
                                            ),
                                          if (stats.voiceBytes > 0)
                                            Expanded(
                                              flex: ((stats.voiceBytes /
                                                          totalForBar) *
                                                      1000)
                                                  .round()
                                                  .clamp(12, 1000),
                                              child: const ColoredBox(
                                                color: DrimColors.signalLive,
                                              ),
                                            ),
                                          Expanded(
                                            flex: (((stats.custodyBytes +
                                                            stats.otherBytes) /
                                                        totalForBar) *
                                                    1000)
                                                .round()
                                                .clamp(12, 1000),
                                            child: const ColoredBox(
                                              color: DrimColors.surfaceHover,
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            _UsageLegendRow(
                              dotColor: finish.accent,
                              label:
                                  '${l10n.storagePhotosLabel} (${stats.photoCount})',
                              value: DrimStorageStats.formatBytes(
                                stats.photoBytes,
                              ),
                            ),
                            const SizedBox(height: 8),
                            _UsageLegendRow(
                              dotColor: DrimColors.signalLive,
                              label:
                                  '${l10n.storageVoiceLabel} (${stats.voiceCount})',
                              value: DrimStorageStats.formatBytes(
                                stats.voiceBytes,
                              ),
                            ),
                            const SizedBox(height: 8),
                            _UsageLegendRow(
                              dotColor: DrimColors.surfaceHover,
                              label: l10n.storageChatsRelayLabel,
                              value: DrimStorageStats.formatBytes(
                                stats.custodyBytes + stats.otherBytes,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          l10n.storageWhereNote,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: DrimColors.inkMuted,
                            height: 1.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),

                      // Auto-delete expiration options
                      DrimSectionHeader(title: l10n.storageAutoDeleteTitle),
                      Container(
                        decoration: BoxDecoration(
                          color: DrimColors.surface,
                          borderRadius:
                              BorderRadius.circular(DrimTokens.radiusCard),
                        ),
                        child: Column(
                          children: [
                            for (var i = 0; i < 4; i++) ...[
                              if (i > 0) const DrimDivider(indent: 16),
                              Builder(
                                builder: (context) {
                                  const options = [1, 7, 30, 0];
                                  final days = options[i];
                                  final selected =
                                      controller.retentionDays == days;
                                  return InkWell(
                                    borderRadius: BorderRadius.circular(
                                      DrimTokens.radiusCard,
                                    ),
                                    onTap: () async {
                                      HapticFeedback.selectionClick();
                                      await controller.setRetentionDays(days);
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 14,
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              l10n.retentionOption(days),
                                              style: const TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w500,
                                                color: DrimColors.inkPrimary,
                                              ),
                                            ),
                                          ),
                                          if (selected)
                                            Icon(
                                              Icons.check_rounded,
                                              size: 20,
                                              color: finish.accent,
                                            ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          l10n.storageAutoDeleteSub,
                          style: const TextStyle(
                            fontSize: 12,
                            color: DrimColors.inkMuted,
                            height: 1.35,
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),

                      // Manual clear media button
                      Container(
                        decoration: BoxDecoration(
                          color: DrimColors.surface,
                          borderRadius:
                              BorderRadius.circular(DrimTokens.radiusCard),
                        ),
                        child: InkWell(
                          borderRadius:
                              BorderRadius.circular(DrimTokens.radiusCard),
                          onTap: (stats.photoCount == 0 &&
                                  stats.voiceCount == 0)
                              ? null
                              : () => _confirmClearMedia(context),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        l10n.clearMediaTitle,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: (stats.photoCount == 0 &&
                                                  stats.voiceCount == 0)
                                              ? DrimColors.inkMuted
                                              : DrimColors.danger,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        l10n.clearMediaSub,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: DrimColors.inkMuted,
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

class _UsageLegendRow extends StatelessWidget {
  final Color dotColor;
  final String label;
  final String value;

  const _UsageLegendRow({
    required this.dotColor,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: dotColor,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 13.5,
              color: DrimColors.inkSecondary,
            ),
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: DrimColors.inkPrimary,
            fontFeatures: DrimType.tabular,
          ),
        ),
      ],
    );
  }
}
