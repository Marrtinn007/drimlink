import 'package:flutter/material.dart';

import '../controller/drim_controller.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';
import '../widgets/drim_primitives.dart';
import 'chat_screen.dart';
import 'qr_pair_screen.dart';

class HomeScreen extends StatelessWidget {
  final DrimController controller;

  const HomeScreen({super.key, required this.controller});

  Future<void> _openQrScreen(BuildContext context, {int initialTab = 0}) async {
    final added = await Navigator.of(context).push<PeerContact>(
      MaterialPageRoute(
        builder: (_) => QrPairScreen(
          controller: controller,
          initialTab: initialTab,
        ),
      ),
    );
    if (added != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Paired with ${added.nickname} (${added.shortTag})'),
        ),
      );
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            controller: controller,
            peer: added,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final me = controller.identity!;
        final finish = controller.activeFinish;
        final contacts = controller.contacts;
        final nearbyAll = controller.nearbyPeers;
        final ble = controller.bleState;
        final gutter = DrimTokens.pageGutter(context);
        final pairedIds = contacts.map((c) => c.userId.toLowerCase()).toSet();

        return Scaffold(
          appBar: AppBar(
            titleSpacing: gutter,
            title: Row(
              children: [
                DrimBrandMark(size: 26, accent: finish.accent),
                const SizedBox(width: 10),
                const Text(
                  'DrimLink',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                  ),
                ),
              ],
            ),
            actions: [
              // Tappable Pass & Cosmetic Finish Studio pill
              DrimTouchable(
                haptic: true,
                semanticLabel: 'Open pass and finish settings',
                onTap: () => _showFinishAndNodeSheet(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: DrimColors.surface,
                      borderRadius:
                          BorderRadius.circular(DrimTokens.radiusControl),
                      border: Border.all(color: DrimColors.hairline),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: finish.accent,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Text(
                          me.nickname,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: DrimColors.inkPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'Show my QR pass',
                icon: const Icon(
                  Icons.qr_code_2_rounded,
                  size: 22,
                  color: DrimColors.inkPrimary,
                ),
                onPressed: () => _openQrScreen(context, initialTab: 0),
              ),
              SizedBox(width: gutter - 8 > 0 ? gutter - 8 : 8),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // The ONE rich visual moment: Live BLE Proximity Field Dial
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        gutter,
                        DrimTokens.s8,
                        gutter,
                        DrimTokens.s16,
                      ),
                      child: DrimProximityFieldCard(
                        bleReady: ble.isReady,
                        statusDetail:
                            '${ble.centralState} / ${ble.peripheralState}',
                        nearbyPeers: nearbyAll,
                        pairedFriendIds: pairedIds,
                        accent: finish.accent,
                        onRefreshScan: controller.refreshBleRadar,
                      ),
                    ),

                    // Section label (sentence case, closer to its own items)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        gutter,
                        DrimTokens.s4,
                        gutter,
                        DrimTokens.s8,
                      ),
                      child: Row(
                        children: [
                          const Text(
                            'Paired contacts',
                            style: DrimType.section,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${contacts.length}',
                            style: DrimType.meta,
                          ),
                        ],
                      ),
                    ),

                    // Lazy-built contacts list
                    Expanded(
                      child: contacts.isEmpty
                          ? _buildEmptyContacts(context, finish, gutter)
                          : ListView.builder(
                              padding: EdgeInsets.fromLTRB(
                                gutter,
                                0,
                                gutter,
                                96,
                              ),
                              itemCount: contacts.length,
                              itemBuilder: (context, index) {
                                final peer = contacts[index];
                                final nearby =
                                    controller.nearbyStatusFor(peer.userId);
                                return Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: DrimTokens.s8,
                                  ),
                                  child: _ContactRow(
                                    peer: peer,
                                    nearbyRssi: nearby?.rssi,
                                    finish: finish,
                                    onTap: () {
                                      Navigator.of(context).push<void>(
                                        MaterialPageRoute(
                                          builder: (_) => ChatScreen(
                                            controller: controller,
                                            peer: peer,
                                          ),
                                        ),
                                      );
                                    },
                                    onRemove: () async {
                                      final ok =
                                          await _confirmDelete(context, peer);
                                      if (ok == true) {
                                        await controller
                                            .deleteFriend(peer.userId);
                                      }
                                    },
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Row(
                  children: [
                    Expanded(
                      child: DrimTouchable(
                        haptic: true,
                        semanticLabel: 'Scan friend QR pass',
                        onTap: () => _openQrScreen(context, initialTab: 1),
                        child: Container(
                          height: 50,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: DrimColors.inkPrimary,
                            borderRadius:
                                BorderRadius.circular(DrimTokens.radiusControl),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.center_focus_weak_rounded,
                                size: 19,
                                color: DrimColors.inkOnLight,
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Scan friend pass',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: DrimColors.inkOnLight,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: DrimTokens.s12),
                    DrimTouchable(
                      haptic: true,
                      semanticLabel: 'Show my QR pass',
                      onTap: () => _openQrScreen(context, initialTab: 0),
                      child: Container(
                        height: 50,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: DrimColors.surface,
                          borderRadius:
                              BorderRadius.circular(DrimTokens.radiusControl),
                          border: Border.all(color: DrimColors.hairline),
                        ),
                        child: const Text(
                          'My pass',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                            color: DrimColors.inkPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmptyContacts(
    BuildContext context,
    DrimFinish finish,
    double gutter,
  ) {
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: gutter, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: DrimColors.surface,
                  borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
                  border: Border.all(color: DrimColors.hairline),
                ),
                child: Icon(
                  Icons.qr_code_2_rounded,
                  size: 24,
                  color: finish.accent,
                ),
              ),
              const SizedBox(height: DrimTokens.s16),
              const Text(
                'No paired contacts yet',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: DrimColors.inkPrimary,
                ),
              ),
              const SizedBox(height: DrimTokens.s8),
              const Text(
                'Exchange QR passes face-to-face on both devices once to verify keys and talk without internet.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.45,
                  color: DrimColors.inkSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<bool?> _confirmDelete(BuildContext context, PeerContact peer) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DrimColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
          side: const BorderSide(color: DrimColors.hairline),
        ),
        title: Text(
          'Remove ${peer.nickname}?',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        content: const Text(
          'Deletes their verified X25519 public key and local messages from this device.',
          style: TextStyle(fontSize: 14, color: DrimColors.inkSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: DrimColors.inkSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              'Remove',
              style: TextStyle(color: DrimColors.danger),
            ),
          ),
        ],
      ),
    );
  }

  void _showFinishAndNodeSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: DrimColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(DrimTokens.radiusPanel)),
        side: BorderSide(color: DrimColors.hairline),
      ),
      builder: (_) => ListenableBuilder(
        listenable: controller,
        builder: (ctx, _) {
          final me = controller.identity!;
          final active = controller.activeFinish;
          final keychainActive = controller.usingHardwareKeychain;

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              me.nickname,
                              style: DrimType.title,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${me.shortTag} · ID ${me.userId}',
                              style: DrimType.meta,
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: DrimColors.surfaceRaised,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: DrimColors.hairline),
                        ),
                        child: Text(
                          keychainActive ? 'Keychain' : 'Protected store',
                          style: DrimType.monoFigure,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: DrimTokens.s20),
                  const Divider(height: 1, color: DrimColors.hairline),
                  const SizedBox(height: DrimTokens.s20),
                  const Text(
                    'Pass & signal finish',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Customize your backstage pass and chat accent',
                    style: DrimType.meta,
                  ),
                  const SizedBox(height: DrimTokens.s12),
                  ...DrimFinish.values.map((f) {
                    final selected = f == active;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: DrimTouchable(
                        haptic: true,
                        semanticLabel: '${f.label}, ${f.edition}',
                        onTap: () => controller.selectFinish(f),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? DrimColors.surfaceRaised
                                : DrimColors.canvas,
                            borderRadius: BorderRadius.circular(
                              DrimTokens.radiusControl,
                            ),
                            border: Border.all(
                              color:
                                  selected ? f.accent : DrimColors.hairline,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 14,
                                height: 14,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: f.accent,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      f.label,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w500,
                                        color: DrimColors.inkPrimary,
                                      ),
                                    ),
                                    Text(
                                      f.edition,
                                      style: DrimType.meta,
                                    ),
                                  ],
                                ),
                              ),
                              if (selected)
                                Icon(
                                  Icons.check_rounded,
                                  size: 18,
                                  color: f.accent,
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ContactRow extends StatelessWidget {
  final PeerContact peer;
  final int? nearbyRssi;
  final DrimFinish finish;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  const _ContactRow({
    required this.peer,
    required this.nearbyRssi,
    required this.finish,
    required this.onTap,
    required this.onRemove,
  });

  String _formatTime(DateTime? dt) {
    if (dt == null) return '';
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final isNearby = nearbyRssi != null;
    final timeStr = _formatTime(peer.lastMessageAt);

    return DrimTouchable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: DrimColors.surface,
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
          border: Border.all(
            color: isNearby
                ? DrimColors.hairline.withAlpha(255)
                : DrimColors.hairline,
          ),
        ),
        child: Row(
          children: [
            // Structured square-rounded monogram (nested radius: 14 - 4 = 10)
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isNearby ? finish.accentMuted : DrimColors.surfaceRaised,
                borderRadius: BorderRadius.circular(DrimTokens.radiusControl),
                border: Border.all(
                  color: isNearby ? finish.bubbleBorder : DrimColors.hairline,
                ),
              ),
              child: Text(
                peer.nickname.characters.first.toUpperCase(),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: isNearby ? finish.accent : DrimColors.inkPrimary,
                ),
              ),
            ),
            const SizedBox(width: 12),

            // Name, tag, and message preview
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          peer.nickname,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            color: DrimColors.inkPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        peer.shortTag,
                        style: DrimType.meta,
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    peer.lastMessagePreview ?? 'Verified offline contact',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: peer.unreadCount > 0
                          ? DrimColors.inkPrimary
                          : DrimColors.inkSecondary,
                      fontWeight: peer.unreadCount > 0
                          ? FontWeight.w500
                          : FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),

            // Right aligned column: Signal meter + tabular timestamp / unread count
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (timeStr.isNotEmpty) ...[
                      Text(timeStr, style: DrimType.meta),
                      const SizedBox(width: 8),
                    ],
                    DrimSignalMeter(
                      rssi: nearbyRssi,
                      activeColor: finish.accent,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (peer.unreadCount > 0)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: finish.accent,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '${peer.unreadCount}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: DrimColors.inkOnLight,
                        fontFeatures: DrimType.tabular,
                      ),
                    ),
                  )
                else
                  Text(
                    isNearby ? '$nearbyRssi dBm' : 'Offline',
                    style: DrimType.meta,
                  ),
              ],
            ),
            const SizedBox(width: 2),
            // Non-swipe accessible more button (WCAG / ui-ux-pro-max §114)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Contact options for ${peer.nickname}',
              icon: const Icon(
                Icons.more_vert_rounded,
                size: 18,
                color: DrimColors.inkMuted,
              ),
              onPressed: onRemove,
            ),
          ],
        ),
      ),
    );
  }
}
