import 'package:flutter/material.dart';

import '../controller/drim_controller.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';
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
          content: Text('Paired with ${added.nickname} (${added.shortTag})!'),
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
        final contacts = controller.contacts;
        final nearbyAll = controller.nearbyPeers;
        final ble = controller.bleState;

        return Scaffold(
          appBar: AppBar(
            title: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [
                        DrimColors.violetPrimary,
                        DrimColors.cyanAccent,
                      ],
                    ),
                  ),
                  child: const Icon(
                    Icons.hub_rounded,
                    size: 19,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'DrimLink',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                      ),
                    ),
                    Text(
                      '${me.nickname} • ${me.shortTag}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: DrimColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'My QR Pass',
                icon: const Icon(Icons.qr_code_2_rounded),
                onPressed: () => _openQrScreen(context, initialTab: 0),
              ),
              IconButton(
                tooltip: 'Node Profile',
                icon: const Icon(Icons.info_outline_rounded),
                onPressed: () => _showNodeInfoSheet(context),
              ),
            ],
          ),
          body: Column(
            children: [
              // Live BLE Radar Status Banner
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: controller.refreshBleRadar,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 13,
                    ),
                    decoration: BoxDecoration(
                      color: DrimColors.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: ble.isReady
                            ? DrimColors.cyanAccent.withAlpha(85)
                            : DrimColors.amberWarning.withAlpha(110),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          ble.isReady
                              ? Icons.radar_rounded
                              : Icons.bluetooth_disabled_rounded,
                          color: ble.isReady
                              ? DrimColors.cyanAccent
                              : DrimColors.amberWarning,
                          size: 24,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                ble.isReady
                                    ? 'BLE Radar Active • ${nearbyAll.length} DrimLink device${nearbyAll.length == 1 ? '' : 's'} nearby'
                                    : 'Bluetooth State: ${ble.centralState} / ${ble.peripheralState}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                  color: DrimColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                ble.isReady
                                    ? 'Advertising & scanning offline (tap to refresh)'
                                    : 'Turn ON Bluetooth & allow permission in iOS Settings',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: DrimColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.refresh_rounded,
                          size: 18,
                          color: DrimColors.textMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Paired Contacts List
              Expanded(
                child: contacts.isEmpty
                    ? _buildEmptyState(context)
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
                        itemCount: contacts.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final peer = contacts[index];
                          final nearby = controller.nearbyStatusFor(peer.userId);

                          return Dismissible(
                            key: ValueKey(peer.userId),
                            direction: DismissDirection.endToStart,
                            background: Container(
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.only(right: 20),
                              decoration: BoxDecoration(
                                color: DrimColors.coralError.withAlpha(60),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: const Icon(
                                Icons.delete_outline_rounded,
                                color: DrimColors.coralError,
                              ),
                            ),
                            confirmDismiss: (_) => _confirmDelete(context, peer),
                            onDismissed: (_) =>
                                controller.deleteFriend(peer.userId),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(18),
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
                              child: Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: DrimColors.surface,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: nearby != null
                                        ? DrimColors.emeraldOnline.withAlpha(90)
                                        : DrimColors.border,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Stack(
                                      children: [
                                        CircleAvatar(
                                          radius: 24,
                                          backgroundColor: DrimColors
                                              .violetPrimary
                                              .withAlpha(55),
                                          child: Text(
                                            peer.nickname.characters.first
                                                .toUpperCase(),
                                            style: const TextStyle(
                                              fontSize: 19,
                                              fontWeight: FontWeight.w800,
                                              color: DrimColors.cyanAccent,
                                            ),
                                          ),
                                        ),
                                        Positioned(
                                          right: 0,
                                          bottom: 0,
                                          child: Container(
                                            width: 13,
                                            height: 13,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: nearby != null
                                                  ? DrimColors.emeraldOnline
                                                  : DrimColors.textMuted,
                                              border: Border.all(
                                                color: DrimColors.surface,
                                                width: 2,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  peer.nickname,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.w700,
                                                    color:
                                                        DrimColors.textPrimary,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Text(
                                                peer.shortTag,
                                                style: const TextStyle(
                                                  fontSize: 11.5,
                                                  color: DrimColors.textMuted,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            peer.lastMessagePreview ??
                                                'Tap to start encrypted offline chat',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: peer.unreadCount > 0
                                                  ? DrimColors.textPrimary
                                                  : DrimColors.textSecondary,
                                              fontWeight: peer.unreadCount > 0
                                                  ? FontWeight.w600
                                                  : FontWeight.w400,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        if (nearby != null)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: DrimColors.emeraldOnline
                                                  .withAlpha(32),
                                              borderRadius:
                                                  BorderRadius.circular(99),
                                            ),
                                            child: Text(
                                              'NEARBY',
                                              style: const TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w800,
                                                color: DrimColors.emeraldOnline,
                                              ),
                                            ),
                                          ),
                                        if (peer.unreadCount > 0) ...[
                                          const SizedBox(height: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: DrimColors.cyanAccent,
                                              borderRadius:
                                                  BorderRadius.circular(99),
                                            ),
                                            child: Text(
                                              '${peer.unreadCount}',
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w800,
                                                color: Color(0xFF041016),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _openQrScreen(context, initialTab: 1),
            backgroundColor: DrimColors.cyanAccent,
            foregroundColor: const Color(0xFF05131A),
            icon: const Icon(Icons.qr_code_scanner_rounded),
            label: const Text(
              'Add Friend via QR',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: DrimColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: const Icon(
                  Icons.qr_code_2_rounded,
                  size: 38,
                  color: DrimColors.cyanAccent,
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Pair Your First Friend Offline',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: DrimColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Open DrimLink on both your iPhone and iPad, scan each other’s QR Pass once to exchange X25519 keys, and chat with zero internet.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.45,
                  color: DrimColors.textSecondary,
                ),
              ),
              const SizedBox(height: 22),
              OutlinedButton.icon(
                onPressed: () => _openQrScreen(context, initialTab: 0),
                style: OutlinedButton.styleFrom(
                  foregroundColor: DrimColors.cyanAccent,
                  side: const BorderSide(color: DrimColors.cyanAccent),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                ),
                icon: const Icon(Icons.qr_code_rounded),
                label: const Text('Show My QR Pass'),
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
        title: Text('Remove ${peer.nickname}?'),
        content: const Text(
          'This deletes their X25519 key and local message history from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              'Remove',
              style: TextStyle(color: DrimColors.coralError),
            ),
          ),
        ],
      ),
    );
  }

  void _showNodeInfoSheet(BuildContext context) {
    final me = controller.identity!;
    final keychainActive = controller.usingHardwareKeychain;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: DrimColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${me.nickname} (${me.shortTag})',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Node ID: ${me.userId}\n'
              'Key Store: ${keychainActive ? "iOS Hardware Keychain" : "Protected App Sandbox Container"}\n'
              'Protocol: DrimLink Phase 1 (Direct BLE E2EE, TTL=1)',
              style: const TextStyle(
                fontSize: 13,
                height: 1.55,
                color: DrimColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
