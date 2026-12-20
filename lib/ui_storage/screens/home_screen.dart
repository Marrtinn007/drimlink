import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/drim_controller.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';
import '../widgets/avatar_crop_screen.dart';
import '../widgets/custom_photo_picker_sheet.dart';
import '../widgets/drim_primitives.dart';
import 'chat_screen.dart';
import 'crowd_sim_screen.dart';
import 'qr_pair_screen.dart';

/// Ultra-clean Home Inbox inspired by Instagram Direct & iOS Messages.
/// - Quiet single-line nearby bar
/// - Unified flat conversation list (Groups + Friends sorted by recency)
/// - No hex tags, dBm noise, card clutter, or heavy bottom chrome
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
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) =>
              ChatScreen(controller: controller, peer: outcome.peer!),
        ),
      );
    } else if (outcome.group != null) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) =>
              ChatScreen(controller: controller, group: outcome.group!),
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
          'New group',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          maxLength: 32,
          textInputAction: TextInputAction.done,
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
          decoration: const InputDecoration(
            hintText: 'Group name',
            counterText: '',
          ),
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

        // Build unified sorted conversation list (most recent activity first)
        final entries = <_InboxEntry>[
          ...groups.map(
            (g) => _InboxEntry.group(
              group: g,
              sortAt: g.lastMessageAt ?? g.createdAt,
              isOnline: nearbyAll.isNotEmpty,
            ),
          ),
          ...contacts.map(
            (p) => _InboxEntry.peer(
              peer: p,
              sortAt: p.lastMessageAt ?? p.addedAt,
              isOnline: controller.nearbyStatusFor(p.userId) != null,
            ),
          ),
        ]..sort((a, b) => b.sortAt.compareTo(a.sortAt));

        return Scaffold(
          appBar: AppBar(
            titleSpacing: gutter,
            title: Row(
              children: [
                DrimBrandMark(size: 28, accent: finish.accent),
                const SizedBox(width: 10),
                const Text(
                  'DrimLink',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.4,
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'New group',
                icon: const Icon(
                  Icons.edit_square,
                  size: 20,
                  color: DrimColors.inkPrimary,
                ),
                onPressed: () => _createNewGroupDialog(context),
              ),
              IconButton(
                tooltip: 'QR code',
                icon: const Icon(
                  Icons.qr_code_scanner_rounded,
                  size: 21,
                  color: DrimColors.inkPrimary,
                ),
                onPressed: () => _openQrScreen(context, initialTab: 0),
              ),
              Padding(
                padding: EdgeInsets.only(
                  left: 4,
                  right: gutter,
                ),
                child: Center(
                  child: GestureDetector(
                    onTap: () => _showProfileSheet(context),
                    child: DrimAvatar(
                      label: me.nickname,
                      avatarBytes: controller.localAvatarBytes,
                      size: 30,
                      highlighted: true,
                      finish: finish,
                    ),
                  ),
                ),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Column(
                  children: [
                    // Whisper-quiet 1-line Bluetooth proximity status bar
                    Padding(
                      padding: EdgeInsets.fromLTRB(gutter, 2, gutter, 8),
                      child: Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: !controller.bleReceiveEnabled
                                  ? DrimColors.inkMuted
                                  : (ble.isReady
                                      ? DrimColors.signalLive
                                      : DrimColors.warning),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            !controller.bleReceiveEnabled
                                ? 'ปิดรับข้อความ'
                                : (ble.isReady
                                    ? (nearbyAll.isEmpty
                                        ? 'Scanning nearby'
                                        : '${nearbyAll.length} nearby')
                                    : 'Bluetooth off'),
                            style: const TextStyle(
                              fontSize: 13,
                              color: DrimColors.inkMuted,
                              fontFeatures: DrimType.tabular,
                            ),
                          ),
                          const Spacer(),
                          GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              controller.refreshBleRadar();
                            },
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 4,
                              ),
                              child: Text(
                                'Refresh',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: DrimColors.inkSecondary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1, color: DrimColors.hairline),

                    // Clean flat conversation inbox
                    Expanded(
                      child: entries.isEmpty
                          ? _buildEmptyInbox(context, finish, gutter)
                          : ListView.builder(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              itemCount: entries.length,
                              itemBuilder: (context, index) {
                                final item = entries[index];
                                return _CleanInboxTile(
                                  entry: item,
                                  finish: finish,
                                  gutter: gutter,
                                  onTap: () {
                                    Navigator.of(context).push<void>(
                                      MaterialPageRoute(
                                        builder: (_) => item.group != null
                                            ? ChatScreen(
                                                controller: controller,
                                                group: item.group,
                                              )
                                            : ChatScreen(
                                                controller: controller,
                                                peer: item.peer,
                                              ),
                                      ),
                                    );
                                  },
                                  onLongPress: () =>
                                      _showRemoveSheet(context, item),
                                );
                              },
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

  Widget _buildEmptyInbox(
    BuildContext context,
    DrimFinish finish,
    double gutter,
  ) {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: gutter + 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'No conversations yet',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: DrimColors.inkPrimary,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Scan a friend’s QR code to chat offline',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: DrimColors.inkMuted,
              ),
            ),
            const SizedBox(height: 20),
            DrimTouchable(
              haptic: true,
              onTap: () => _openQrScreen(context, initialTab: 1),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: DrimColors.inkPrimary,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'Scan QR code',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: DrimColors.inkOnLight,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showRemoveSheet(BuildContext context, _InboxEntry item) {
    HapticFeedback.mediumImpact();
    final name = item.group?.name ?? item.peer!.nickname;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: DrimColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(DrimTokens.radiusPanel)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
          child: ListTile(
            leading: const Icon(
              Icons.delete_outline_rounded,
              color: DrimColors.danger,
            ),
            title: Text(
              'Delete $name',
              style: const TextStyle(
                color: DrimColors.danger,
                fontWeight: FontWeight.w500,
              ),
            ),
            onTap: () async {
              Navigator.of(ctx).pop();
              if (item.group != null) {
                await controller.deleteGroup(item.group!.groupId);
              } else {
                await controller.deleteFriend(item.peer!.userId);
              }
            },
          ),
        ),
      ),
    );
  }

  Future<void> _changeProfilePhoto(BuildContext sheetCtx, DrimFinish active) async {
    final raw = await CustomPhotoPickerSheet.pickSingle(
      sheetCtx,
      platform: controller.nativePlatform,
      finish: active,
      title: 'เลือกรูปโปรไฟล์',
      maxDimension: 1200,
      quality: 90,
    );
    if (raw == null || !sheetCtx.mounted) return;
    final cropped = await AvatarCropScreen.open(
      sheetCtx,
      sourceBytes: raw,
      finish: active,
      platform: controller.nativePlatform,
    );
    if (cropped != null && cropped.isNotEmpty) {
      await controller.updateProfileAvatar(cropped);
    }
  }

  void _showProfileSheet(BuildContext context) {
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
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 18),
                      decoration: BoxDecoration(
                        color: DrimColors.hairline,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      GestureDetector(
                        onTap: () => _changeProfilePhoto(ctx, active),
                        child: DrimAvatar(
                          label: me.nickname,
                          avatarBytes: controller.localAvatarBytes,
                          size: 58,
                          highlighted: true,
                          finish: active,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(me.nickname, style: DrimType.title),
                            const SizedBox(height: 6),
                            OutlinedButton.icon(
                              onPressed: () => _changeProfilePhoto(ctx, active),
                              icon: const Icon(Icons.photo_camera_outlined, size: 15),
                              label: const Text(
                                'เปลี่ยนรูปโปรไฟล์',
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
                              ),
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                minimumSize: Size.zero,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                foregroundColor: DrimColors.inkPrimary,
                                side: const BorderSide(color: DrimColors.hairline),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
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
                          color: active.accentMuted,
                          borderRadius: BorderRadius.circular(8),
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
                  const SizedBox(height: 20),

                  // Theme color dots row (clean minimal picker)
                  const Text(
                    'Accent theme',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: DrimColors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: DrimFinish.values.map((f) {
                      final sel = f == active;
                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              controller.selectFinish(f);
                            },
                            child: Container(
                              height: 40,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: DrimColors.canvas,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: sel ? f.accent : DrimColors.hairline,
                                  width: sel ? 1.4 : 1.0,
                                ),
                              ),
                              child: Container(
                                width: 14,
                                height: 14,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: f.accent,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 18),

                  // Toggle 1: Offline Mesh Receive (BLE & Background Notifications)
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'รับข้อความออฟไลน์',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w500,
                                color: DrimColors.inkPrimary,
                              ),
                            ),
                            Text(
                              controller.bleReceiveEnabled
                                  ? 'ทำงานเบื้องหลังและแจ้งเตือนบนหน้าจอล็อก'
                                  : 'ปิดบลูทูธและการแจ้งเตือนชั่วคราว',
                              style: DrimType.meta,
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: controller.bleReceiveEnabled,
                        activeColor: active.accent,
                        onChanged: controller.setBleReceiveEnabled,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Toggle 2: Data Mule & Multi-Hop Relay Bridge
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'ช่วยฝาก-ส่งต่อข้อความ',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w500,
                                color: DrimColors.inkPrimary,
                              ),
                            ),
                            Text(
                              'ช่วยฝาก ${controller.custodyCount} · ส่งต่อ ${controller.relayedCount}',
                              style: DrimType.meta,
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: controller.multiHopEnabled,
                        activeColor: active.accent,
                        onChanged: controller.bleReceiveEnabled
                            ? controller.setMultiHopEnabled
                            : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Crowd Simulator Lab Link
                  DrimTouchable(
                    onTap: () {
                      Navigator.of(ctx).pop();
                      Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => CrowdSimScreen(finish: active),
                        ),
                      );
                    },
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: DrimColors.canvas,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: DrimColors.hairline),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.hub_outlined,
                            size: 18,
                            color: DrimColors.inkSecondary,
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Crowd mesh simulator',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: DrimColors.inkPrimary,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: DrimColors.inkMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _InboxEntry {
  final PeerContact? peer;
  final GroupRoom? group;
  final DateTime sortAt;
  final bool isOnline;

  const _InboxEntry.peer({
    required this.peer,
    required this.sortAt,
    required this.isOnline,
  }) : group = null;

  const _InboxEntry.group({
    required this.group,
    required this.sortAt,
    required this.isOnline,
  }) : peer = null;

  bool get isGroup => group != null;
  String get title => isGroup ? group!.name : peer!.nickname;
  Uint8List? get avatarBytes => isGroup ? null : peer!.avatarBytes;
  int get unreadCount => isGroup ? group!.unreadCount : peer!.unreadCount;
  String get subtitle =>
      (isGroup ? group!.lastMessagePreview : peer!.lastMessagePreview) ??
      (isGroup ? 'Group chat' : 'Tap to chat');
  DateTime? get lastMessageAt =>
      isGroup ? group!.lastMessageAt : peer!.lastMessageAt;
}

class _CleanInboxTile extends StatelessWidget {
  final _InboxEntry entry;
  final DrimFinish finish;
  final double gutter;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _CleanInboxTile({
    required this.entry,
    required this.finish,
    required this.gutter,
    required this.onTap,
    required this.onLongPress,
  });

  String _formatCompactTime(DateTime? dt) {
    if (dt == null) return '';
    final now = DateTime.now();
    final sameDay =
        dt.year == now.year && dt.month == now.month && dt.day == now.day;
    if (sameDay) {
      final h = dt.hour.toString().padLeft(2, '0');
      final m = dt.minute.toString().padLeft(2, '0');
      return '$h:$m';
    }
    final diffDays = now.difference(dt).inDays;
    if (diffDays < 7) {
      const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      return days[dt.weekday - 1];
    }
    return '${dt.day}/${dt.month}';
  }

  @override
  Widget build(BuildContext context) {
    final unread = entry.unreadCount > 0;
    final timeStr = _formatCompactTime(entry.lastMessageAt);

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: gutter, vertical: 10),
        child: Row(
          children: [
            Stack(
              children: [
                DrimAvatar(
                  label: entry.title,
                  avatarBytes: entry.avatarBytes,
                  size: 50,
                  highlighted: entry.isOnline,
                  finish: finish,
                  isGroup: entry.isGroup,
                ),
                if (entry.isOnline)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: 13,
                      height: 13,
                      decoration: BoxDecoration(
                        color: DrimColors.signalLive,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: DrimColors.canvas,
                          width: 2.2,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: unread ? FontWeight.w600 : FontWeight.w500,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    entry.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      color: unread
                          ? DrimColors.inkPrimary
                          : DrimColors.inkMuted,
                      fontWeight: unread ? FontWeight.w500 : FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (timeStr.isNotEmpty)
                  Text(
                    timeStr,
                    style: TextStyle(
                      fontSize: 12,
                      color: unread ? finish.accent : DrimColors.inkMuted,
                      fontFeatures: DrimType.tabular,
                    ),
                  ),
                if (unread) ...[
                  const SizedBox(height: 6),
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: finish.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
