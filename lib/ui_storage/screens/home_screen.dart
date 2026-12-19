import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../controller/drim_controller.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';
import '../widgets/drim_primitives.dart';
import 'chat_screen.dart';
import 'crowd_sim_screen.dart';
import 'qr_pair_screen.dart';

class HomeScreen extends StatelessWidget {
  final DrimController controller;

  const HomeScreen({super.key, required this.controller});

  Future<void> _openQrScreen(BuildContext context, {int initialTab = 0}) async {
    final outcome = await Navigator.of(context).push<QrScanOutcome>(
      MaterialPageRoute(
        builder: (_) => QrPairScreen(
          controller: controller,
          initialTab: initialTab,
        ),
      ),
    );
    if (outcome == null || !context.mounted) return;

    if (outcome.peer != null) {
      final added = outcome.peer!;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Paired with ${added.nickname} (${added.shortTag})'),
        ),
      );
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ChatScreen(controller: controller, peer: added),
        ),
      );
    } else if (outcome.group != null) {
      final grp = outcome.group!;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Joined group ${grp.name} (${grp.shortTag})')),
      );
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ChatScreen(controller: controller, group: grp),
        ),
      );
    }
  }

  Future<void> _createNewGroupDialog(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final createdName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DrimColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
          side: const BorderSide(color: DrimColors.hairline),
        ),
        title: const Text(
          'Create offline group',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Generates a 256-bit group key. Friends scan your group QR pass once to chat across up to 6 BLE hops.',
              style: TextStyle(fontSize: 13.5, color: DrimColors.inkSecondary),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: nameCtrl,
              autofocus: true,
              maxLength: 32,
              textInputAction: TextInputAction.done,
              onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
              decoration: const InputDecoration(
                hintText: 'Main Stage Squad, VIP Camp',
                counterText: '',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(
              'Cancel',
              style: TextStyle(color: DrimColors.inkSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(nameCtrl.text.trim()),
            child: const Text(
              'Create',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: DrimColors.inkPrimary,
              ),
            ),
          ),
        ],
      ),
    );
    nameCtrl.dispose();

    if (createdName == null || createdName.length < 2 || !context.mounted) {
      return;
    }

    HapticFeedback.mediumImpact();
    final room = await controller.createGroupRoom(createdName);
    if (!context.mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ChatScreen(controller: controller, group: room),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final me = controller.identity!;
        final finish = controller.activeFinish;
        final contacts = controller.contacts;
        final groups = controller.groups;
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
              IconButton(
                tooltip: 'Crowd mesh simulator',
                icon: const Icon(
                  Icons.hub_outlined,
                  size: 21,
                  color: DrimColors.inkSecondary,
                ),
                onPressed: () {
                  Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => CrowdSimScreen(finish: finish),
                    ),
                  );
                },
              ),
              DrimTouchable(
                haptic: true,
                semanticLabel: 'Open profile, avatar, and finish studio',
                onTap: () => _showProfileAndFinishSheet(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(6, 5, 10, 5),
                    decoration: BoxDecoration(
                      color: DrimColors.surface,
                      borderRadius:
                          BorderRadius.circular(DrimTokens.radiusControl),
                      border: Border.all(color: DrimColors.hairline),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DrimAvatar(
                          label: me.nickname,
                          avatarBytes: controller.localAvatarBytes,
                          size: 24,
                          highlighted: true,
                          finish: finish,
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
              const SizedBox(width: 4),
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
                child: CustomScrollView(
                  slivers: [
                    // Proximity Field Dial
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          gutter,
                          DrimTokens.s8,
                          gutter,
                          DrimTokens.s12,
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
                    ),

                    // Mesh Relay & Crowd Sim Quick Strip
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          gutter,
                          0,
                          gutter,
                          DrimTokens.s16,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: DrimColors.surface,
                                  borderRadius: BorderRadius.circular(
                                    DrimTokens.radiusControl,
                                  ),
                                  border:
                                      Border.all(color: DrimColors.hairline),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.alt_route_rounded,
                                      size: 16,
                                      color: controller.multiHopEnabled
                                          ? finish.accent
                                          : DrimColors.inkMuted,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        controller.multiHopEnabled
                                            ? 'Multi-hop mesh ON · ${controller.relayedCount} bridged · ${controller.sparkBalance} Spark'
                                            : 'Direct 1-hop mode only',
                                        overflow: TextOverflow.ellipsis,
                                        style: DrimType.meta,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            DrimTouchable(
                              haptic: true,
                              semanticLabel: 'Open 100-person crowd simulator',
                              onTap: () {
                                Navigator.of(context).push<void>(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        CrowdSimScreen(finish: finish),
                                  ),
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: DrimColors.surface,
                                  borderRadius: BorderRadius.circular(
                                    DrimTokens.radiusControl,
                                  ),
                                  border:
                                      Border.all(color: DrimColors.hairline),
                                ),
                                child: const Text(
                                  'Crowd Lab',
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
                      ),
                    ),

                    // Group Rooms Section
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          gutter,
                          0,
                          gutter,
                          DrimTokens.s8,
                        ),
                        child: Row(
                          children: [
                            const Text('Group rooms', style: DrimType.section),
                            const SizedBox(width: 8),
                            Text('${groups.length}', style: DrimType.meta),
                            const Spacer(),
                            DrimTouchable(
                              haptic: true,
                              semanticLabel: 'Create new offline group',
                              onTap: () => _createNewGroupDialog(context),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 4,
                                ),
                                child: Text(
                                  '+ New group',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: finish.accent,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    if (groups.isNotEmpty)
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 12),
                        sliver: SliverList.builder(
                          itemCount: groups.length,
                          itemBuilder: (context, i) {
                            final grp = groups[i];
                            return Padding(
                              padding:
                                  const EdgeInsets.only(bottom: DrimTokens.s8),
                              child: _GroupRow(
                                group: grp,
                                meshActive: nearbyAll.isNotEmpty,
                                finish: finish,
                                onTap: () {
                                  Navigator.of(context).push<void>(
                                    MaterialPageRoute(
                                      builder: (_) => ChatScreen(
                                        controller: controller,
                                        group: grp,
                                      ),
                                    ),
                                  );
                                },
                                onRemove: () async {
                                  final ok = await _confirmDelete(
                                    context,
                                    title: 'Leave ${grp.name}?',
                                    body:
                                        'Deletes this group key and local group messages from your device.',
                                  );
                                  if (ok == true) {
                                    await controller.deleteGroup(grp.groupId);
                                  }
                                },
                              ),
                            );
                          },
                        ),
                      ),

                    // Paired Friends Section
                    SliverToBoxAdapter(
                      child: Padding(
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
                            Text('${contacts.length}', style: DrimType.meta),
                          ],
                        ),
                      ),
                    ),

                    if (contacts.isEmpty && groups.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: _buildEmptyContacts(context, finish, gutter),
                      )
                    else
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 96),
                        sliver: SliverList.builder(
                          itemCount: contacts.length,
                          itemBuilder: (context, index) {
                            final peer = contacts[index];
                            final nearby =
                                controller.nearbyStatusFor(peer.userId);
                            return Padding(
                              padding:
                                  const EdgeInsets.only(bottom: DrimTokens.s8),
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
                                  final ok = await _confirmDelete(
                                    context,
                                    title: 'Remove ${peer.nickname}?',
                                    body:
                                        'Deletes their verified X25519 key and local messages from this device.',
                                  );
                                  if (ok == true) {
                                    await controller.deleteFriend(peer.userId);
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
                        semanticLabel: 'Scan friend or group QR pass',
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
                                'Scan QR pass',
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
                    const SizedBox(width: DrimTokens.s8),
                    DrimTouchable(
                      haptic: true,
                      semanticLabel: 'Create group room',
                      onTap: () => _createNewGroupDialog(context),
                      child: Container(
                        height: 50,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: DrimColors.surface,
                          borderRadius:
                              BorderRadius.circular(DrimTokens.radiusControl),
                          border: Border.all(color: DrimColors.hairline),
                        ),
                        child: const Text(
                          'New group',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: DrimColors.inkPrimary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: DrimTokens.s8),
                    DrimTouchable(
                      haptic: true,
                      semanticLabel: 'Show my QR pass',
                      onTap: () => _openQrScreen(context, initialTab: 0),
                      child: Container(
                        height: 50,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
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
                            fontSize: 14,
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
      child: Padding(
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
                'Pair friends or start a festival group',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: DrimColors.inkPrimary,
                ),
              ),
              const SizedBox(height: DrimTokens.s8),
              const Text(
                'Scan a QR pass face-to-face or create an encrypted group room to share photos, stage pins, and messages offline.',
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

  Future<bool?> _confirmDelete(
    BuildContext context, {
    required String title,
    required String body,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DrimColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
          side: const BorderSide(color: DrimColors.hairline),
        ),
        title: Text(
          title,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        content: Text(
          body,
          style: const TextStyle(fontSize: 14, color: DrimColors.inkSecondary),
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

  void _showProfileAndFinishSheet(BuildContext context) {
    final picker = ImagePicker();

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

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      DrimTouchable(
                        haptic: true,
                        semanticLabel: 'Change profile picture',
                        onTap: () async {
                          final picked = await picker.pickImage(
                            source: ImageSource.gallery,
                            maxWidth: 144,
                            maxHeight: 144,
                            imageQuality: 58,
                            requestFullMetadata: false,
                          );
                          if (picked != null) {
                            await controller.updateProfileAvatar(
                              await picked.readAsBytes(),
                            );
                          }
                        },
                        child: Stack(
                          children: [
                            DrimAvatar(
                              label: me.nickname,
                              avatarBytes: controller.localAvatarBytes,
                              size: 56,
                              highlighted: true,
                              finish: active,
                            ),
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: Container(
                                width: 20,
                                height: 20,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: DrimColors.inkPrimary,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Icon(
                                  Icons.edit_outlined,
                                  size: 12,
                                  color: DrimColors.inkOnLight,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(me.nickname, style: DrimType.title),
                            const SizedBox(height: 2),
                            Text(
                              '${me.shortTag} · Tap photo to change avatar',
                              style: DrimType.meta,
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: active.accentMuted,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: active.bubbleBorder),
                        ),
                        child: Text(
                          '${controller.sparkBalance} Spark',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: active.accent,
                            fontFeatures: DrimType.tabular,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Phase 2 Multi-Hop Bridge Toggle
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: DrimColors.canvas,
                      borderRadius:
                          BorderRadius.circular(DrimTokens.radiusControl),
                      border: Border.all(color: DrimColors.hairline),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Multi-hop mesh bridge (up to 6 hops)',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: DrimColors.inkPrimary,
                                ),
                              ),
                              Text(
                                'Relays encrypted packets & earns +1 Spark (${controller.relayedCount} bridged)',
                                style: DrimType.meta,
                              ),
                            ],
                          ),
                        ),
                        Switch.adaptive(
                          value: controller.multiHopEnabled,
                          activeColor: active.accent,
                          onChanged: controller.setMultiHopEnabled,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  const Text(
                    'Pass & signal finish',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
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
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? DrimColors.surfaceRaised
                                : DrimColors.canvas,
                            borderRadius: BorderRadius.circular(
                              DrimTokens.radiusControl,
                            ),
                            border: Border.all(
                              color: selected ? f.accent : DrimColors.hairline,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 13,
                                height: 13,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: f.accent,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  '${f.label} · ${f.edition}',
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w500,
                                    color: DrimColors.inkPrimary,
                                  ),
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

class _GroupRow extends StatelessWidget {
  final GroupRoom group;
  final bool meshActive;
  final DrimFinish finish;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  const _GroupRow({
    required this.group,
    required this.meshActive,
    required this.finish,
    required this.onTap,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return DrimTouchable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: DrimColors.surface,
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
          border: Border.all(color: DrimColors.hairline),
        ),
        child: Row(
          children: [
            DrimAvatar(
              label: group.name,
              size: 44,
              highlighted: meshActive,
              finish: finish,
              isGroup: true,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          group.name,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            color: DrimColors.inkPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(group.shortTag, style: DrimType.meta),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    group.lastMessagePreview ??
                        '256-bit E2EE group · Tap to chat or invite',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: group.unreadCount > 0
                          ? DrimColors.inkPrimary
                          : DrimColors.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (group.unreadCount > 0)
              Container(
                margin: const EdgeInsets.only(left: 8),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: finish.accent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${group.unreadCount}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: DrimColors.inkOnLight,
                    fontFeatures: DrimType.tabular,
                  ),
                ),
              ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Group options for ${group.name}',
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
          border: Border.all(color: DrimColors.hairline),
        ),
        child: Row(
          children: [
            DrimAvatar(
              label: peer.nickname,
              avatarBytes: peer.avatarBytes,
              size: 44,
              highlighted: isNearby,
              finish: finish,
            ),
            const SizedBox(width: 12),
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
                      Text(peer.shortTag, style: DrimType.meta),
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
                    isNearby ? '$nearbyRssi dBm' : 'Mesh / Queue',
                    style: DrimType.meta,
                  ),
              ],
            ),
            const SizedBox(width: 2),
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
