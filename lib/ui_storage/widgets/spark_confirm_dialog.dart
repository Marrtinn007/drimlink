import 'package:flutter/material.dart';

import '../l10n/drim_l10n.dart';
import '../theme/drim_theme.dart';

/// Prompts the user to confirm before spending Drim Spark on a locked cosmetic
/// item, preventing accidental taps while browsing Spark Shop or Chat Themes.
Future<bool> showSparkUnlockConfirmDialog(
  BuildContext context, {
  required String itemLabel,
  required int cost,
  required int currentBalance,
  required DrimFinish finish,
  required DrimL10n l10n,
}) async {
  final remaining = (currentBalance - cost).clamp(0, currentBalance);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: DrimColors.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
      ),
      title: Row(
        children: [
          Icon(Icons.bolt_rounded, size: 20, color: finish.accent),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              l10n.sparkConfirmTitle,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: DrimColors.inkPrimary,
              ),
            ),
          ),
        ],
      ),
      content: Text(
        l10n.sparkConfirmBody(itemLabel, cost, remaining),
        style: const TextStyle(
          fontSize: 14,
          height: 1.45,
          color: DrimColors.inkSecondary,
        ),
      ),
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
            l10n.sparkConfirmCta(cost),
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: finish.accent,
            ),
          ),
        ),
      ],
    ),
  );
  return confirmed == true;
}
