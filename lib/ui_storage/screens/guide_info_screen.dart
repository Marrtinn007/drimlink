import 'package:flutter/material.dart';

import '../l10n/drim_l10n.dart';
import '../theme/drim_theme.dart';
import '../widgets/drim_primitives.dart';

/// Clean Matte OLED User Guide, Privacy & Security Overview, and Symbols Legend
/// modeled cleanly after bitchat mesh's `Info` tab.
class DrimGuideInfoBody extends StatelessWidget {
  final DrimFinish finish;

  const DrimGuideInfoBody({super.key, required this.finish});

  @override
  Widget build(BuildContext context) {
    final l10n = DrimL10n.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Calm intro summary card
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: DrimColors.surface,
            borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.waves_rounded,
                    size: 20,
                    color: finish.accent,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'DrimLink',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                l10n.infoIntro,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: DrimColors.inkSecondary,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),

        // Quick Guide
        DrimSectionHeader(title: l10n.infoQuickGuideTitle),
        _InfoGroupCard(
          items: [
            _InfoRowData(
              icon: Icons.verified_user_outlined,
              iconColor: DrimColors.signalLive,
              title: l10n.infoGuideChatsTitle,
              body: l10n.infoGuideChatsBody,
            ),
            _InfoRowData(
              icon: Icons.tag_rounded,
              iconColor: finish.accent,
              title: l10n.infoGuideMeshTitle,
              body: l10n.infoGuideMeshBody,
            ),
            _InfoRowData(
              icon: Icons.bolt_rounded,
              iconColor: DrimColors.warning,
              title: l10n.infoGuideWifiTitle,
              body: l10n.infoGuideWifiBody,
            ),
            _InfoRowData(
              icon: Icons.swipe_rounded,
              iconColor: DrimColors.inkPrimary,
              title: l10n.infoGuideGesturesTitle,
              body: l10n.infoGuideGesturesBody,
            ),
          ],
        ),
        const SizedBox(height: 22),

        // Privacy & Security
        DrimSectionHeader(title: l10n.infoPrivacyTitle),
        _InfoGroupCard(
          items: [
            _InfoRowData(
              icon: Icons.lock_outline_rounded,
              iconColor: DrimColors.signalLive,
              title: l10n.infoPrivacyE2eeTitle,
              body: l10n.infoPrivacyE2eeBody,
            ),
            _InfoRowData(
              icon: Icons.visibility_off_outlined,
              iconColor: DrimColors.inkPrimary,
              title: l10n.infoPrivacyNoAcctTitle,
              body: l10n.infoPrivacyNoAcctBody,
            ),
            _InfoRowData(
              icon: Icons.bluetooth_connected_rounded,
              iconColor: finish.accent,
              title: l10n.infoPrivacyBgTitle,
              body: l10n.infoPrivacyBgBody,
            ),
            _InfoRowData(
              icon: Icons.cloud_sync_outlined,
              iconColor: DrimColors.warning,
              title: l10n.infoPrivacyZkCloudTitle,
              body: l10n.infoPrivacyZkCloudBody,
            ),
            _InfoRowData(
              icon: Icons.shield_outlined,
              iconColor: DrimColors.danger,
              title: l10n.infoPrivacyWipeTitle,
              body: l10n.infoPrivacyWipeBody,
            ),
          ],
        ),
        const SizedBox(height: 22),

        // 2-column Symbols & Status Legend
        DrimSectionHeader(title: l10n.infoLegendTitle),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 2,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 2.35,
          children: [
            _LegendTile(
              leading: Container(
                width: 11,
                height: 11,
                decoration: const BoxDecoration(
                  color: DrimColors.signalLive,
                  shape: BoxShape.circle,
                ),
              ),
              title: l10n.legendOnline,
              subtitle: l10n.legendOnlineSub,
            ),
            _LegendTile(
              leading: const Icon(
                Icons.verified_rounded,
                size: 16,
                color: DrimColors.signalLive,
              ),
              title: l10n.legendMutual,
              subtitle: l10n.legendMutualSub,
            ),
            _LegendTile(
              leading: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: finish.accent,
                  shape: BoxShape.circle,
                ),
              ),
              title: l10n.legendUnread,
              subtitle: l10n.legendUnreadSub,
            ),
            _LegendTile(
              leading: const Icon(
                Icons.done_all_rounded,
                size: 16,
                color: DrimColors.inkSecondary,
              ),
              title: l10n.legendDelivered,
              subtitle: l10n.legendDeliveredSub,
            ),
            _LegendTile(
              leading: const Icon(
                Icons.wifi_tethering_rounded,
                size: 16,
                color: DrimColors.warning,
              ),
              title: l10n.legendWifi,
              subtitle: l10n.legendWifiSub,
            ),
            _LegendTile(
              leading: const Icon(
                Icons.mic_none_rounded,
                size: 16,
                color: DrimColors.inkPrimary,
              ),
              title: l10n.legendVoice,
              subtitle: l10n.legendVoiceSub,
            ),
            _LegendTile(
              leading: const Icon(
                Icons.block_rounded,
                size: 16,
                color: DrimColors.inkMuted,
              ),
              title: l10n.legendBlocked,
              subtitle: l10n.legendBlockedSub,
            ),
            _LegendTile(
              leading: const Icon(
                Icons.warning_amber_rounded,
                size: 16,
                color: DrimColors.danger,
              ),
              title: l10n.legendSos,
              subtitle: l10n.legendSosSub,
            ),
          ],
        ),
      ],
    );
  }
}

class _InfoRowData {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String body;

  const _InfoRowData({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.body,
  });
}

class _InfoGroupCard extends StatelessWidget {
  final List<_InfoRowData> items;

  const _InfoGroupCard({required this.items});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: DrimColors.surface,
        borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
      ),
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const DrimDivider(indent: 52),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: DrimColors.surfaceRaised,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      items[i].icon,
                      size: 16,
                      color: items[i].iconColor,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          items[i].title,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: DrimColors.inkPrimary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          items[i].body,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: DrimColors.inkSecondary,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LegendTile extends StatelessWidget {
  final Widget leading;
  final String title;
  final String subtitle;

  const _LegendTile({
    required this.leading,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: DrimColors.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: DrimColors.surfaceRaised,
              borderRadius: BorderRadius.circular(8),
            ),
            child: leading,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: DrimColors.inkPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: DrimColors.inkMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
