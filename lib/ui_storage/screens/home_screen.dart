import 'dart:async';
import 'dart:math' as math;
import 'package:drimlink_ble/drimlink_ble.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ble_transport/ble_transport_service.dart';
import '../controller/drim_controller.dart';
import '../l10n/drim_l10n.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';
import '../widgets/avatar_crop_screen.dart';
import '../widgets/custom_photo_picker_sheet.dart';
import '../widgets/drim_primitives.dart';
import '../widgets/drim_theme_atmosphere.dart';
import 'chat_screen.dart';
import 'blocked_users_screen.dart';
import 'crowd_sim_screen.dart';
import 'friends_screen.dart';
import 'guide_info_screen.dart';
import 'public_mesh_screen.dart';
import 'qr_pair_screen.dart';
import 'spark_shop_screen.dart';
import 'storage_screen.dart';

/// DrimLink v3 Clean Matte OLED 3-tab shell:
/// - Tab 0: Chats (borderless inbox, NO Notes row, NO hex IDs/dBm)
/// - Tab 1: Nearby (spatial Bluetooth proximity radar with human distance labels)
/// - Tab 2: Profile (avatar, Drim Spark card, 2x2 live bubble finish cards, inset-grouped settings)
/// - Floating icon-only iOS 26 Liquid Glass tab bar with elastic edge stretch & strict lens containment
class HomeScreen extends StatefulWidget {
  final DrimController controller;
  final int initialTab;

  const HomeScreen({
    super.key,
    required this.controller,
    this.initialTab = 0,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

enum _InboxFilter { all, unread, groups }

class _HomeScreenState extends State<HomeScreen> {
  int _tabIndex = 0;
  int _profileSegment = 0; // 0 = Settings, 1 = Info / Guide
  _InboxFilter _filter = _InboxFilter.all;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  StreamSubscription<DrimNotificationTappedEvent>? _notifTapSub;
  StreamSubscription<String>? _nudgeSub;

  DrimController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab.clamp(0, 2);
    _notifTapSub = controller.notificationTapStream.listen(_handleNotificationTap);
    _nudgeSub = controller.incomingNudgeStream.listen(_handleIncomingNudge);
  }

  Future<void> _handleIncomingNudge(String senderName) async {
    if (!mounted) return;
    HapticFeedback.heavyImpact();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    HapticFeedback.mediumImpact();
    if (!mounted) return;
    final l10n = DrimL10n.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(l10n.nudgeReceivedBanner(senderName))),
      );
  }

  void _handleNotificationTap(DrimNotificationTappedEvent tap) {
    if (!mounted) return;
    if (tap.isGroup) {
      GroupRoom? target;
      for (final g in controller.groups) {
        if (g.groupId.toLowerCase() == tap.conversationId) {
          target = g;
          break;
        }
      }
      final matchedGroup = target;
      if (matchedGroup != null) {
        Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) =>
                ChatScreen(controller: controller, group: matchedGroup),
          ),
        );
      }
    } else {
      final peer = controller.findContact(tap.conversationId);
      if (peer != null) {
        Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => ChatScreen(controller: controller, peer: peer),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _notifTapSub?.cancel();
    _nudgeSub?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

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
    final l10n = DrimL10n.of(context);
    final nameCtrl = TextEditingController();
    final createdName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DrimColors.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
        ),
        title: Text(
          l10n.newGroupTitle,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: DrimColors.inkPrimary,
          ),
        ),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          maxLength: 32,
          textInputAction: TextInputAction.done,
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
          decoration: InputDecoration(
            hintText: l10n.newGroupHint,
            filled: true,
            fillColor: DrimColors.surface,
            counterText: '',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              l10n.cancel,
              style: const TextStyle(color: DrimColors.inkSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(nameCtrl.text.trim()),
            child: Text(
              l10n.newGroupCta,
              style: const TextStyle(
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

  Future<void> _changeProfilePhoto(
    BuildContext context,
    DrimFinish active,
  ) async {
    final l10n = DrimL10n.of(context);
    final raw = await CustomPhotoPickerSheet.pickSingle(
      context,
      platform: controller.nativePlatform,
      finish: active,
      title: l10n.pickerSingleTitle,
      maxDimension: 1200,
      quality: 90,
    );
    if (raw == null || !context.mounted) return;
    final cropped = await AvatarCropScreen.open(
      context,
      sourceBytes: raw,
      finish: active,
      platform: controller.nativePlatform,
    );
    if (cropped != null && cropped.isNotEmpty) {
      await controller.updateProfileAvatar(cropped);
    }
  }

  Future<void> _editNicknameDialog(BuildContext context) async {
    final l10n = DrimL10n.of(context);
    final ctrl = TextEditingController(text: controller.identity?.nickname ?? '');
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DrimColors.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
        ),
        title: Text(
          l10n.editNameTitle,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: DrimColors.inkPrimary,
          ),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 24,
          textInputAction: TextInputAction.done,
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
          decoration: InputDecoration(
            hintText: l10n.onboardingNameHint,
            filled: true,
            fillColor: DrimColors.surface,
            counterText: '',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              l10n.cancel,
              style: const TextStyle(color: DrimColors.inkSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: Text(
              l10n.save,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: DrimColors.inkPrimary,
              ),
            ),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (updated != null && updated.length >= 2) {
      HapticFeedback.selectionClick();
      await controller.updateDisplayHandle(updated);
    }
  }

  Future<void> _editStatusDialog(BuildContext context) async {
    final l10n = DrimL10n.of(context);
    final ctrl = TextEditingController(text: controller.localStatusText);
    final next = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DrimColors.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
        ),
        title: Text(
          l10n.signalStatusDialogTitle,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: DrimColors.inkPrimary,
          ),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 36,
          textInputAction: TextInputAction.done,
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
          decoration: InputDecoration(
            hintText: l10n.signalStatusDialogHint,
            filled: true,
            fillColor: DrimColors.surface,
            counterText: '',
          ),
        ),
        actions: [
          if (controller.localStatusText.isNotEmpty)
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(''),
              child: Text(
                l10n.signalStatusClear,
                style: const TextStyle(color: DrimColors.danger),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              l10n.cancel,
              style: const TextStyle(color: DrimColors.inkSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: Text(
              l10n.save,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: DrimColors.inkPrimary,
              ),
            ),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (next != null) {
      HapticFeedback.selectionClick();
      await controller.updateLocalStatus(next);
    }
  }

  void _showRemoveSheet(BuildContext context, _InboxEntry item) {
    final l10n = DrimL10n.of(context);
    HapticFeedback.mediumImpact();
    final name = item.group?.name ?? item.peer!.nickname;
    final pinned = item.isPinned;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: DrimColors.surfaceRaised,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(DrimTokens.radiusPanel)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(
                  pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
                  color: DrimColors.inkPrimary,
                ),
                title: Text(
                  pinned ? l10n.unpinChat : l10n.pinChat,
                  style: const TextStyle(
                    color: DrimColors.inkPrimary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  HapticFeedback.selectionClick();
                  if (item.group != null) {
                    await controller.togglePinGroup(item.group!.groupId);
                  } else {
                    await controller.togglePinPeer(item.peer!.userId);
                  }
                },
              ),
              if (item.peer != null)
                ListTile(
                  leading: const Icon(
                    Icons.block_rounded,
                    color: DrimColors.danger,
                  ),
                  title: Text(
                    l10n.blockUser,
                    style: const TextStyle(
                      color: DrimColors.inkPrimary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await controller.blockPeer(item.peer!.userId);
                  },
                ),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline_rounded,
                  color: DrimColors.danger,
                ),
                title: Text(
                  l10n.isThai ? 'ลบ "$name"' : 'Delete "$name"',
                  style: const TextStyle(
                    color: DrimColors.danger,
                    fontWeight: FontWeight.w600,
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
            ],
          ),
        ),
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
        final nearbyAll = controller.nearbyPeers
            .where((p) =>
                p.userId == null ||
                !controller.blockedIds.contains(p.userId!.toLowerCase()))
            .toList();
        final ble = controller.bleState;
        final gutter = DrimTokens.pageGutter(context);

        final totalUnread =
            contacts.fold<int>(0, (s, c) => s + c.unreadCount) +
                groups.fold<int>(0, (s, g) => s + g.unreadCount);

        final bottomSafe = MediaQuery.paddingOf(context).bottom;

        return Scaffold(
          backgroundColor: finish.canvasColor,
          body: Stack(
            children: [
              // Full-app Living Theme backdrop (Snowfall, New Year Fireworks, Sakura, Aurora, etc.)
              Positioned.fill(
                child: DrimThemeAtmosphere(
                  finish: finish,
                  reduceMotion: controller.reduceMotion,
                ),
              ),
              Positioned.fill(
                child: IndexedStack(
                  index: _tabIndex,
                  children: [
                    _buildChatsTab(
                      context,
                      finish: finish,
                      contacts: contacts,
                      groups: groups,
                      nearbyAll: nearbyAll,
                      ble: ble,
                      gutter: gutter,
                      bottomSafe: bottomSafe,
                    ),
                    _buildNearbyTab(
                      context,
                      finish: finish,
                      meName: me.nickname,
                      contacts: contacts,
                      nearbyAll: nearbyAll,
                      ble: ble,
                      gutter: gutter,
                      bottomSafe: bottomSafe,
                    ),
                    _buildProfileTab(
                      context,
                      finish: finish,
                      meName: me.nickname,
                      gutter: gutter,
                      bottomSafe: bottomSafe,
                    ),
                  ],
                ),
              ),

              // Floating icon-only iOS 26 Liquid Glass tab bar (ONLY glass #1)
              Positioned(
                left: 0,
                right: 0,
                bottom: math.max(12.0, bottomSafe + 6.0),
                child: Center(
                  child: DrimLiquidTabBar(
                    currentIndex: _tabIndex,
                    onChanged: (idx) => setState(() => _tabIndex = idx),
                    unreadCount: totalUnread,
                    nearbyCount: nearbyAll.length,
                    userNickname: me.nickname,
                    userAvatarBytes: controller.localAvatarBytes,
                    finish: finish,
                    reduceTransparency: controller.reduceTransparency,
                    reduceMotion: controller.reduceMotion,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ---- TAB 0: CHATS (NO NOTES ROW) ----
  Widget _buildChatsTab(
    BuildContext context, {
    required DrimFinish finish,
    required List<PeerContact> contacts,
    required List<GroupRoom> groups,
    required List<NearbyBlePeer> nearbyAll,
    required DrimBleStateEvent ble,
    required double gutter,
    required double bottomSafe,
  }) {
    final l10n = DrimL10n.of(context);
    final q = _query.trim().toLowerCase();

    var entries = <_InboxEntry>[
      ...groups.map(
        (g) => _InboxEntry.group(
          group: g,
          sortAt: g.lastMessageAt ?? g.createdAt,
          isOnline: controller.otherOnlineMemberCount(g.groupId) > 0 ||
              (controller.multiHopEnabled && nearbyAll.isNotEmpty),
        ),
      ),
      ...contacts.map(
        (p) => _InboxEntry.peer(
          peer: p,
          sortAt: p.lastMessageAt ?? p.addedAt,
          isOnline: controller.nearbyStatusFor(p.userId) != null,
        ),
      ),
    ]..sort((a, b) {
        if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
        return b.sortAt.compareTo(a.sortAt);
      });

    if (_filter == _InboxFilter.unread) {
      entries = entries.where((e) => e.unreadCount > 0).toList();
    } else if (_filter == _InboxFilter.groups) {
      entries = entries.where((e) => e.group != null).toList();
    }

    if (q.isNotEmpty) {
      entries = entries.where((e) {
        final name = (e.group?.name ?? e.peer!.nickname).toLowerCase();
        final prev = (e.rawPreview ?? '').toLowerCase();
        return name.contains(q) || prev.contains(q);
      }).toList();
    }

    final statusColor = !controller.bleReceiveEnabled
        ? DrimColors.inkMuted
        : (ble.isReady ? DrimColors.signalLive : DrimColors.warning);
    final statusText = !controller.bleReceiveEnabled
        ? l10n.settingOfflineReceive
        : (ble.isReady ? l10n.nearbyCountLabel(nearbyAll.length) : l10n.bluetoothOff);

    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(gutter, 12, gutter, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Large title header + circular matte action buttons
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    DrimBrandMark(
                                      size: 26,
                                      accent: finish.accent,
                                    ),
                                    const SizedBox(width: 9),
                                    Text(
                                      l10n.tabChats,
                                      style: DrimType.largeTitle,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                GestureDetector(
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(() => _tabIndex = 1);
                                  },
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 7,
                                        height: 7,
                                        decoration: BoxDecoration(
                                          color: statusColor,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        statusText,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                          color: DrimColors.inkSecondary,
                                          fontFeatures: DrimType.tabular,
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      const Icon(
                                        Icons.chevron_right_rounded,
                                        size: 15,
                                        color: DrimColors.inkMuted,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          _HeaderCircleButton(
                            icon: Icons.edit_square,
                            tooltip: l10n.newGroupTitle,
                            onTap: () => _createNewGroupDialog(context),
                          ),
                          const SizedBox(width: 10),
                          _HeaderCircleButton(
                            icon: Icons.qr_code_scanner_rounded,
                            tooltip: l10n.myQr,
                            onTap: () => _openQrScreen(context, initialTab: 0),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Borderless matte pill search bar with crisp micro hairline
                      Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF141419),
                          borderRadius:
                              BorderRadius.circular(DrimTokens.radiusPill),
                          border: Border.all(
                            color: Colors.white.withAlpha(14),
                            width: 0.7,
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.search_rounded,
                              size: 19,
                              color: DrimColors.inkMuted,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: _searchCtrl,
                                onChanged: (v) => setState(() => _query = v),
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  color: DrimColors.inkPrimary,
                                ),
                                decoration: InputDecoration(
                                  hintText: l10n.searchHint,
                                  hintStyle: const TextStyle(
                                    fontSize: 14.5,
                                    color: DrimColors.inkMuted,
                                  ),
                                  filled: false,
                                  isDense: true,
                                  contentPadding: EdgeInsets.zero,
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                ),
                              ),
                            ),
                            if (_query.isNotEmpty)
                              GestureDetector(
                                onTap: () {
                                  _searchCtrl.clear();
                                  setState(() => _query = '');
                                },
                                child: const Icon(
                                  Icons.close_rounded,
                                  size: 18,
                                  color: DrimColors.inkMuted,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Minimalist filter pills (All / Unread / Groups)
                      Row(
                        children: [
                          _FilterPill(
                            label: l10n.filterAll,
                            active: _filter == _InboxFilter.all,
                            onTap: () =>
                                setState(() => _filter = _InboxFilter.all),
                          ),
                          const SizedBox(width: 8),
                          _FilterPill(
                            label: l10n.filterUnread,
                            active: _filter == _InboxFilter.unread,
                            onTap: () =>
                                setState(() => _filter = _InboxFilter.unread),
                          ),
                          const SizedBox(width: 8),
                          _FilterPill(
                            label: l10n.filterGroups,
                            active: _filter == _InboxFilter.groups,
                            onTap: () =>
                                setState(() => _filter = _InboxFilter.groups),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                    ],
                  ),
                ),
              ),
              if (entries.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _buildEmptyInbox(context, finish, gutter, l10n),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.only(bottom: bottomSafe + 108),
                  sliver: SliverList.builder(
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final item = entries[index];
                      final groupMembers = item.group != null
                          ? controller
                              .membersForGroup(item.group!.groupId)
                              .take(2)
                              .map((m) => (
                                    nickname: m.nickname,
                                    avatarBytes: m.avatarBytes,
                                  ))
                              .toList()
                          : const <({String nickname, Uint8List? avatarBytes})>[];
                      return _CleanInboxTile(
                        entry: item,
                        groupMembers: groupMembers,
                        finish: finish,
                        gutter: gutter,
                        l10n: l10n,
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
                        onLongPress: () => _showRemoveSheet(context, item),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyInbox(
    BuildContext context,
    DrimFinish finish,
    double gutter,
    DrimL10n l10n,
  ) {
    final isFiltered = _query.trim().isNotEmpty || _filter != _InboxFilter.all;
    final body = _query.trim().isNotEmpty
        ? l10n.emptySearchBody
        : (_filter == _InboxFilter.unread
            ? l10n.emptyUnreadBody
            : (_filter == _InboxFilter.groups
                ? l10n.emptyGroupsBody
                : l10n.emptyChatsBody));

    return Center(
      child: Padding(
        padding: EdgeInsets.fromLTRB(gutter + 18, 24, gutter + 18, 110),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isFiltered) ...[
              Text(
                l10n.emptyChatsTitle,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: DrimColors.inkPrimary,
                ),
              ),
              const SizedBox(height: 6),
            ],
            Text(
              body,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14,
                color: DrimColors.inkMuted,
              ),
            ),
            if (!isFiltered) ...[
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
                    borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
                  ),
                  child: Text(
                    l10n.addFriendQr,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: DrimColors.inkOnLight,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ---- TAB 1: NEARBY RADAR ----
  Widget _buildNearbyTab(
    BuildContext context, {
    required DrimFinish finish,
    required String meName,
    required List<PeerContact> contacts,
    required List<NearbyBlePeer> nearbyAll,
    required DrimBleStateEvent ble,
    required double gutter,
    required double bottomSafe,
  }) {
    final l10n = DrimL10n.of(context);
    final contactById = {for (final c in contacts) c.userId.toLowerCase(): c};

    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(gutter, 12, gutter, bottomSafe + 112),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l10n.nearbyTitle, style: DrimType.largeTitle),
                          const SizedBox(height: 3),
                          Text(
                            ble.isReady
                                ? l10n.nearbySubtitleScanning
                                : l10n.bluetoothOff,
                            style: const TextStyle(
                              fontSize: 13,
                              color: DrimColors.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _HeaderCircleButton(
                      icon: Icons.people_outline_rounded,
                      tooltip: l10n.friendsTitle,
                      onTap: () {
                        Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => FriendsScreen(controller: controller),
                          ),
                        );
                      },
                    ),
                    const SizedBox(width: 10),
                    _HeaderCircleButton(
                      icon: Icons.refresh_rounded,
                      tooltip: l10n.nearbyRefresh,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        controller.refreshBleRadar();
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 22),

                // Spatial concentric Bluetooth radar (clean matte OLED, zero raw dBm)
                Center(
                  child: SizedBox(
                    width: 288,
                    height: 288,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        DrimRadarBreathingRipple(
                          size: 288,
                          accent: finish.accent,
                          active: controller.bleReceiveEnabled && ble.isReady,
                          reduceMotion: controller.reduceMotion,
                        ),
                        CustomPaint(
                          size: const Size(288, 288),
                          painter: _RadarRingsPainter(),
                        ),
                        // User center avatar
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: DrimColors.canvas,
                            border: Border.all(
                              color: DrimColors.inkPrimary.withAlpha(45),
                              width: 1.5,
                            ),
                          ),
                          child: DrimAvatar(
                            label: meName,
                            avatarBytes: controller.localAvatarBytes,
                            size: 54,
                            finish: finish,
                            frame: controller.activeAvatarFrame,
                          ),
                        ),
                        // Nearby peers plotted cleanly on concentric rings
                        for (var i = 0; i < nearbyAll.length && i < 6; i++)
                          _buildRadarNode(
                            context,
                            peer: nearbyAll[i],
                            index: i,
                            total: math.min(nearbyAll.length, 6),
                            matchedContact: nearbyAll[i].userId != null
                                ? contactById[nearbyAll[i].userId!.toLowerCase()]
                                : null,
                            finish: finish,
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Action pills: Scan QR / My QR
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    DrimTouchable(
                      haptic: true,
                      onTap: () => _openQrScreen(context, initialTab: 1),
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: DrimColors.inkPrimary,
                          borderRadius:
                              BorderRadius.circular(DrimTokens.radiusPill),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.qr_code_scanner_rounded,
                              size: 18,
                              color: DrimColors.inkOnLight,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              l10n.nearbyScanButton,
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: DrimColors.inkOnLight,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    DrimTouchable(
                      haptic: true,
                      onTap: () => _openQrScreen(context, initialTab: 0),
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: DrimColors.surfaceRaised,
                          borderRadius:
                              BorderRadius.circular(DrimTokens.radiusPill),
                        ),
                        child: Text(
                          l10n.nearbyMyQrButton,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: DrimColors.inkPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),

                // Public Nearby #mesh Broadcast Room entry card
                DrimTouchable(
                  haptic: true,
                  onTap: () {
                    Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) =>
                            PublicMeshScreen(controller: controller),
                      ),
                    );
                  },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 13,
                    ),
                    decoration: BoxDecoration(
                      color: DrimColors.surface,
                      borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: finish.accentMuted,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(
                            Icons.tag_rounded,
                            size: 20,
                            color: finish.accent,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.publicMeshTitle,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: DrimColors.inkPrimary,
                                ),
                              ),
                              Text(
                                l10n.publicMeshCardSub(nearbyAll.length),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: DrimColors.inkSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: DrimColors.inkMuted,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                if (nearbyAll.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 22,
                    ),
                    decoration: BoxDecoration(
                      color: DrimColors.surface,
                      borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
                    ),
                    child: Column(
                      children: [
                        Text(
                          l10n.nearbyEmptyTitle,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            color: DrimColors.inkPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          l10n.nearbyEmptyBody,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13.5,
                            color: DrimColors.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8, left: 4),
                    child: Text(
                      l10n.nearbyRadarHint,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: DrimColors.inkMuted,
                      ),
                    ),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      color: DrimColors.surface,
                      borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
                    ),
                    child: Column(
                      children: [
                        for (var i = 0; i < nearbyAll.length; i++) ...[
                          if (i > 0) const DrimDivider(indent: 66),
                          _buildNearbyListRow(
                            context,
                            peer: nearbyAll[i],
                            matchedContact: nearbyAll[i].userId != null
                                ? contactById[nearbyAll[i].userId!.toLowerCase()]
                                : null,
                            finish: finish,
                            l10n: l10n,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRadarNode(
    BuildContext context, {
    required NearbyBlePeer peer,
    required int index,
    required int total,
    required PeerContact? matchedContact,
    required DrimFinish finish,
  }) {
    final angle = (-math.pi / 2) + (index * (2 * math.pi / math.max(1, total)));
    final radius = peer.rssi >= -62 ? 84.0 : (peer.rssi >= -76 ? 112.0 : 128.0);
    final dx = math.cos(angle) * radius;
    final dy = math.sin(angle) * radius;
    final name = matchedContact?.nickname ??
        (peer.advName.trim().isNotEmpty ? peer.advName.trim() : 'DrimLink');

    return Transform.translate(
      offset: Offset(dx, dy),
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          if (matchedContact != null) {
            Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) =>
                    ChatScreen(controller: controller, peer: matchedContact),
              ),
            );
          } else {
            _openQrScreen(context, initialTab: 1);
          }
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DrimAvatar(
              label: name,
              avatarBytes: matchedContact?.avatarBytes,
              size: 42,
              showOnlineDot: true,
              onlineDotCutout: DrimColors.canvas,
              finish: finish,
              frame: DrimAvatarFrame.fromId(matchedContact?.avatarFrameId),
            ),
            const SizedBox(height: 4),
            Container(
              constraints: const BoxConstraints(maxWidth: 74),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xDD141419),
                borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
                border: Border.all(
                  color: Colors.white.withAlpha(18),
                  width: 0.6,
                ),
              ),
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: DrimColors.inkPrimary,
                  height: 1.15,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNearbyListRow(
    BuildContext context, {
    required NearbyBlePeer peer,
    required PeerContact? matchedContact,
    required DrimFinish finish,
    required DrimL10n l10n,
  }) {
    final name = matchedContact?.nickname ??
        (peer.advName.trim().isNotEmpty ? peer.advName.trim() : 'DrimLink');
    final proximityLabel = peer.rssi >= -62
        ? l10n.veryClose
        : (peer.rssi >= -78 ? l10n.inRange : l10n.meshRange);
    final peerStatus = matchedContact != null
        ? controller.statusForPeer(matchedContact.userId)
        : null;
    final subLine = peerStatus != null
        ? '$peerStatus · $proximityLabel'
        : proximityLabel;

    return InkWell(
      borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
      onTap: () {
        HapticFeedback.selectionClick();
        if (matchedContact != null) {
          Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) =>
                  ChatScreen(controller: controller, peer: matchedContact),
            ),
          );
        } else {
          _openQrScreen(context, initialTab: 1);
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            DrimAvatar(
              label: name,
              avatarBytes: matchedContact?.avatarBytes,
              size: 42,
              showOnlineDot: true,
              onlineDotCutout: DrimColors.surface,
              finish: finish,
              frame: DrimAvatarFrame.fromId(matchedContact?.avatarFrameId),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                  Text(
                    subLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: DrimColors.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (matchedContact != null) ...[
              GestureDetector(
                onTap: () async {
                  HapticFeedback.mediumImpact();
                  await controller.sendNudge(matchedContact);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content:
                            Text(l10n.nudgeSentToast(matchedContact.nickname)),
                      ),
                    );
                  }
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: finish.accentMuted,
                    borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.bolt_rounded,
                        size: 13,
                        color: finish.accent,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        l10n.nudgeAction,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: finish.accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ] else
              Text(
                l10n.nearbyUnpaired,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: DrimColors.inkSecondary,
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _showLanguagePicker(BuildContext context) {
    final l10n = DrimL10n.of(context);
    final current = controller.appLanguage;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: DrimColors.surfaceRaised,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(DrimTokens.radiusPanel)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final opt in [
                (code: 'system', label: l10n.langSystem),
                (code: 'en', label: l10n.langEnglish),
                (code: 'th', label: l10n.langThai),
              ])
                ListTile(
                  title: Text(
                    opt.label,
                    style: const TextStyle(
                      fontWeight: FontWeight.w500,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                  trailing: current == opt.code
                      ? Icon(
                          Icons.check_rounded,
                          color: controller.activeFinish.accent,
                        )
                      : null,
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    HapticFeedback.selectionClick();
                    await controller.setAppLanguage(opt.code);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmPanicWipe(BuildContext context) async {
    final l10n = DrimL10n.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DrimColors.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
        ),
        title: Text(
          l10n.panicWipeConfirmTitle,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: DrimColors.danger,
          ),
        ),
        content: Text(l10n.panicWipeConfirmBody, style: DrimType.meta),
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
              l10n.panicWipeConfirmCta,
              style: const TextStyle(
                color: DrimColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
    if (ok == true) {
      HapticFeedback.heavyImpact();
      await controller.panicWipe();
    }
  }

  Future<void> _toggleBiometricLock(BuildContext context, bool value) async {
    final l10n = DrimL10n.of(context);
    if (!value) {
      await controller.setBiometricLockEnabled(false);
      return;
    }
    final available = await controller.nativePlatform.canAuthenticateBiometrics();
    if (!available) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.biometricUnavailableToast)),
        );
      }
      return;
    }
    final ok = await controller.nativePlatform.authenticateBiometrics(
      reason: l10n.biometricUnlockReason,
    );
    if (ok) {
      HapticFeedback.mediumImpact();
      await controller.setBiometricLockEnabled(true);
    }
  }

  void _openBackupSheet(BuildContext context, DrimFinish finish) {
    final l10n = DrimL10n.of(context);
    int mode = 0; // 0 = Export, 1 = Restore
    final passCtrl = TextEditingController();
    final restoreCtrl = TextEditingController();
    String? generatedBackup;
    String? errorMsg;
    bool busy = false;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: DrimColors.surfaceRaised,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(DrimTokens.radiusPanel)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            16,
            20,
            MediaQuery.viewInsetsOf(ctx).bottom +
                MediaQuery.paddingOf(ctx).bottom +
                20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: DrimColors.hairline,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Text(
                  l10n.settingBackupTitle,
                  style: DrimType.title,
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: DrimColors.surface,
                    borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _ProfileSegmentBtn(
                          label: l10n.backupExportTab,
                          active: mode == 0,
                          onTap: () => setModal(() {
                            mode = 0;
                            errorMsg = null;
                          }),
                        ),
                      ),
                      Expanded(
                        child: _ProfileSegmentBtn(
                          label: l10n.backupRestoreTab,
                          active: mode == 1,
                          onTap: () => setModal(() {
                            mode = 1;
                            errorMsg = null;
                          }),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (mode == 0) ...[
                  Text(l10n.backupExportNote, style: DrimType.meta),
                  const SizedBox(height: 12),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: InputDecoration(
                      hintText: l10n.backupPassphraseHint,
                      filled: true,
                      fillColor: DrimColors.surface,
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: busy
                        ? null
                        : () async {
                            if (passCtrl.text.trim().length < 4) {
                              setModal(
                                () => errorMsg = l10n.backupPassphraseHint,
                              );
                              return;
                            }
                            setModal(() {
                              busy = true;
                              errorMsg = null;
                            });
                            try {
                              final out = await controller
                                  .exportEncryptedBackup(passCtrl.text);
                              setModal(() {
                                generatedBackup = out;
                                busy = false;
                              });
                              HapticFeedback.mediumImpact();
                            } catch (e) {
                              setModal(() {
                                errorMsg = e.toString();
                                busy = false;
                              });
                            }
                          },
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                      backgroundColor: finish.accent,
                      foregroundColor: finish.accentInk,
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(DrimTokens.radiusPill),
                      ),
                    ),
                    child: Text(
                      l10n.backupGenerateCta,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (generatedBackup != null) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () async {
                              await controller.nativePlatform.shareTextFile(
                                content: generatedBackup!,
                                fileName: 'drimlink_backup.drim',
                              );
                            },
                            icon: const Icon(Icons.ios_share_rounded, size: 17),
                            label: Text(l10n.backupShareFile),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(44),
                              backgroundColor: DrimColors.inkPrimary,
                              foregroundColor: DrimColors.inkOnLight,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  DrimTokens.radiusPill,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(text: generatedBackup!),
                              );
                              HapticFeedback.lightImpact();
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(l10n.backupCopiedToast)),
                                );
                              }
                            },
                            icon: const Icon(Icons.copy_rounded, size: 17),
                            label: Text(l10n.backupCopyCode),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(44),
                              backgroundColor: DrimColors.surface,
                              foregroundColor: DrimColors.inkPrimary,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  DrimTokens.radiusPill,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ] else ...[
                  TextField(
                    controller: restoreCtrl,
                    minLines: 2,
                    maxLines: 4,
                    decoration: InputDecoration(
                      hintText: l10n.backupPasteHint,
                      filled: true,
                      fillColor: DrimColors.surface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: InputDecoration(
                      hintText: l10n.backupPassphraseHint,
                      filled: true,
                      fillColor: DrimColors.surface,
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: busy
                        ? null
                        : () async {
                            setModal(() {
                              busy = true;
                              errorMsg = null;
                            });
                            try {
                              final stats =
                                  await controller.restoreEncryptedBackup(
                                backupString: restoreCtrl.text,
                                passphrase: passCtrl.text,
                              );
                              HapticFeedback.mediumImpact();
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      l10n.backupRestoredToast(
                                        stats.peers,
                                        stats.groups,
                                      ),
                                    ),
                                  ),
                                );
                              }
                            } catch (_) {
                              setModal(() {
                                errorMsg = l10n.backupInvalidToast;
                                busy = false;
                              });
                            }
                          },
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                      backgroundColor: DrimColors.inkPrimary,
                      foregroundColor: DrimColors.inkOnLight,
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(DrimTokens.radiusPill),
                      ),
                    ),
                    child: Text(
                      l10n.backupRestoreCta,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
                if (errorMsg != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    errorMsg!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: DrimColors.danger,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() {
      passCtrl.dispose();
      restoreCtrl.dispose();
    });
  }

  String _currentLanguageLabel(DrimL10n l10n) {
    switch (controller.appLanguage) {
      case 'en':
        return l10n.langEnglish;
      case 'th':
        return l10n.langThai;
      default:
        return l10n.langSystem;
    }
  }

  // ---- TAB 2: PROFILE (SETTINGS | INFO SEGMENTED SWITCH) ----
  Widget _buildProfileTab(
    BuildContext context, {
    required DrimFinish finish,
    required String meName,
    required double gutter,
    required double bottomSafe,
  }) {
    final l10n = DrimL10n.of(context);
    final mutualCount = controller.mutualFriends.length;
    final totalFriends = controller.contacts.length;
    final blockedCount = controller.blockedContacts.length;

    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(gutter, 14, gutter, bottomSafe + 114),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Settings | Info segmented pill (inspired by bitchat mesh)
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: DrimColors.surface,
                      borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _ProfileSegmentBtn(
                          label: l10n.segmentSettings,
                          active: _profileSegment == 0,
                          onTap: () => setState(() => _profileSegment = 0),
                        ),
                        _ProfileSegmentBtn(
                          label: l10n.segmentInfo,
                          active: _profileSegment == 1,
                          onTap: () => setState(() => _profileSegment = 1),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 22),

                if (_profileSegment == 1)
                  DrimGuideInfoBody(finish: finish)
                else ...[
                // Centered profile hero
                Center(
                  child: Column(
                    children: [
                      DrimTouchable(
                        haptic: true,
                        onTap: () => _changeProfilePhoto(context, finish),
                        child: SizedBox(
                          width: 88,
                          height: 88,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              DrimAvatar(
                                label: meName,
                                avatarBytes: controller.localAvatarBytes,
                                size: 88,
                                finish: finish,
                                frame: controller.activeAvatarFrame,
                              ),
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: Container(
                                  width: 28,
                                  height: 28,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: DrimColors.surfaceHover,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: DrimColors.canvas,
                                      width: 2.2,
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.camera_alt_rounded,
                                    size: 14,
                                    color: DrimColors.inkPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        meName,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          color: DrimColors.inkPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      GestureDetector(
                        onTap: () => _editStatusDialog(context),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: DrimColors.surface,
                            borderRadius:
                                BorderRadius.circular(DrimTokens.radiusPill),
                            border: Border.all(
                              color: controller.localStatusText.isNotEmpty
                                  ? finish.accent.withAlpha(65)
                                  : DrimColors.hairline,
                              width: 0.7,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: controller.localStatusText.isNotEmpty
                                      ? finish.accent
                                      : DrimColors.inkMuted,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                controller.localStatusText.isNotEmpty
                                    ? controller.localStatusText
                                    : l10n.signalStatusPlaceholder,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: controller.localStatusText.isNotEmpty
                                      ? DrimColors.inkPrimary
                                      : DrimColors.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          DrimTouchable(
                            haptic: true,
                            onTap: () => _openQrScreen(context, initialTab: 0),
                            child: Container(
                              height: 38,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 18),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: DrimColors.inkPrimary,
                                borderRadius: BorderRadius.circular(
                                  DrimTokens.radiusPill,
                                ),
                              ),
                              child: Text(
                                l10n.myQr,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: DrimColors.inkOnLight,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          DrimTouchable(
                            haptic: true,
                            onTap: () => _editNicknameDialog(context),
                            child: Container(
                              height: 38,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 18),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: DrimColors.surfaceRaised,
                                borderRadius: BorderRadius.circular(
                                  DrimTokens.radiusPill,
                                ),
                              ),
                              child: Text(
                                l10n.editName,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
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
                const SizedBox(height: 28),

                // Matte Luxury Drim Spark Card with Spark Shop CTA
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: DrimColors.surface,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        finish.accent.withAlpha(24),
                        DrimColors.surface,
                        DrimColors.surface,
                      ],
                      stops: const [0.0, 0.45, 1.0],
                    ),
                    borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
                    border: Border.all(
                      color: finish.accent.withAlpha(42),
                      width: 0.9,
                    ),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.sparkTitle,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: DrimColors.inkSecondary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: [
                                    Text(
                                      '${controller.sparkBalance}',
                                      style: const TextStyle(
                                        fontSize: 28,
                                        fontWeight: FontWeight.w700,
                                        color: DrimColors.inkPrimary,
                                        fontFeatures: DrimType.tabular,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Spark',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: finish.accent,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  l10n.sparkSubtitle,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: DrimColors.inkMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              _MiniStatChip(
                                label: l10n.sparkCustodyLabel,
                                value: '${controller.custodyCount}',
                              ),
                              const SizedBox(height: 8),
                              _MiniStatChip(
                                label: l10n.sparkRelayedLabel,
                                value: '${controller.relayedCount}',
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      DrimTouchable(
                        haptic: true,
                        onTap: () {
                          Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) =>
                                  SparkShopScreen(controller: controller),
                            ),
                          );
                        },
                        child: Container(
                          width: double.infinity,
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: DrimColors.surfaceRaised,
                            borderRadius:
                                BorderRadius.circular(DrimTokens.radiusPill),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.storefront_rounded,
                                size: 17,
                                color: finish.accent,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                l10n.sparkShopTitle,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: DrimColors.inkPrimary,
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.chevron_right_rounded,
                                size: 17,
                                color: DrimColors.inkMuted,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // Live Bubble Preview Finish Cards (tapping locked items unlocks via Spark)
                DrimSectionHeader(
                  title: l10n.finishesTitle,
                  trailing: GestureDetector(
                    onTap: () {
                      Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => SparkShopScreen(
                            controller: controller,
                            initialCategory: 4,
                          ),
                        ),
                      );
                    },
                    child: Text(
                      l10n.sparkShopCta,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: finish.accent,
                      ),
                    ),
                  ),
                ),
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.48,
                  children: [
                    for (final f in DrimFinish.values)
                      _FinishPreviewCard(
                        finish: f,
                        selected: f == finish,
                        unlocked: f.sparkCost == 0 ||
                            controller.isShopItemUnlocked(f.shopKey),
                        l10n: l10n,
                        onTap: () async {
                          final ok = await controller.unlockOrEquipFinish(f);
                          if (!ok && context.mounted) {
                            HapticFeedback.vibrate();
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(l10n.sparkInsufficientToast),
                              ),
                            );
                          } else {
                            HapticFeedback.selectionClick();
                          }
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 24),

                // People & Language
                DrimSectionHeader(title: l10n.sectionPeople),
                Container(
                  decoration: BoxDecoration(
                    color: DrimColors.surface,
                    borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
                  ),
                  child: Column(
                    children: [
                      _SettingNavRow(
                        icon: Icons.people_outline_rounded,
                        title: l10n.friendsTitle,
                        trailingText:
                            l10n.friendsCountLabel(mutualCount, totalFriends),
                        onTap: () {
                          Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) =>
                                  FriendsScreen(controller: controller),
                            ),
                          );
                        },
                      ),
                      const DrimDivider(indent: 52),
                      _SettingNavRow(
                        icon: Icons.block_rounded,
                        title: l10n.blockedUsersTitle,
                        trailingText: l10n.blockedCountLabel(blockedCount),
                        onTap: () {
                          Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) =>
                                  BlockedUsersScreen(controller: controller),
                            ),
                          );
                        },
                      ),
                      const DrimDivider(indent: 52),
                      _SettingNavRow(
                        icon: Icons.language_rounded,
                        title: l10n.settingLanguage,
                        trailingText: _currentLanguageLabel(l10n),
                        onTap: () => _showLanguagePicker(context),
                      ),
                      const DrimDivider(indent: 52),
                      _SettingNavRow(
                        icon: Icons.storage_rounded,
                        title: l10n.settingStorage,
                        trailingText:
                            '${DrimStorageStats.formatBytes(controller.storageStats.dbFileBytes)} · ${l10n.retentionShort(controller.retentionDays)}',
                        onTap: () {
                          Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) =>
                                  StorageScreen(controller: controller),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                // Radio & Transport
                DrimSectionHeader(title: l10n.sectionRadio),
                Container(
                  decoration: BoxDecoration(
                    color: DrimColors.surface,
                    borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
                  ),
                  child: Column(
                    children: [
                      _SettingToggleRow(
                        icon: Icons.bluetooth_rounded,
                        title: l10n.settingOfflineReceive,
                        subtitle: l10n.settingOfflineReceiveSub,
                        value: controller.bleReceiveEnabled,
                        onChanged: controller.setBleReceiveEnabled,
                      ),
                      const DrimDivider(indent: 52),
                      _SettingToggleRow(
                        icon: Icons.hub_outlined,
                        title: l10n.settingRelay,
                        subtitle: l10n.settingRelaySub,
                        value: controller.multiHopEnabled,
                        onChanged: controller.setMultiHopEnabled,
                      ),
                      const DrimDivider(indent: 52),
                      _SettingToggleRow(
                        icon: Icons.wifi_tethering_rounded,
                        title: l10n.settingWifiBurst,
                        subtitle: l10n.settingWifiBurstSub(
                          controller.connectedWifiPeerCount,
                          controller.wifiBurstCount,
                        ),
                        value: controller.wifiBurstEnabled,
                        onChanged: controller.setWifiBurstEnabled,
                      ),
                      const DrimDivider(indent: 52),
                      _SettingNavRow(
                        icon: Icons.grain_rounded,
                        title: l10n.settingCrowdSim,
                        subtitle: l10n.settingCrowdSimSub,
                        onTap: () {
                          Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => CrowdSimScreen(finish: finish),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                // Privacy & Security (with integrated Panic Wipe row)
                DrimSectionHeader(title: l10n.sectionPrivacy),
                Container(
                  decoration: BoxDecoration(
                    color: DrimColors.surface,
                    borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
                  ),
                  child: Column(
                    children: [
                      _SettingToggleRow(
                        icon: Icons.done_all_rounded,
                        title: l10n.settingReadReceipts,
                        subtitle: l10n.settingReadReceiptsSub,
                        value: controller.sendReadReceiptsEnabled,
                        onChanged: controller.setSendReadReceiptsEnabled,
                      ),
                      const DrimDivider(indent: 52),
                      _SettingToggleRow(
                        icon: Icons.notifications_off_outlined,
                        title: l10n.settingHidePreviews,
                        subtitle: l10n.settingHidePreviewsSub,
                        value: controller.hideNotificationPreviews,
                        onChanged: controller.setHideNotificationPreviews,
                      ),
                      const DrimDivider(indent: 52),
                      _SettingToggleRow(
                        icon: Icons.visibility_off_outlined,
                        title: l10n.settingHideSwitcher,
                        subtitle: l10n.settingHideSwitcherSub,
                        value: controller.hideScreenInAppSwitcher,
                        onChanged: controller.setHideScreenInAppSwitcher,
                      ),
                      const DrimDivider(indent: 52),
                      _SettingToggleRow(
                        icon: Icons.fingerprint_rounded,
                        title: l10n.settingBiometricLock,
                        subtitle: l10n.settingBiometricLockSub,
                        value: controller.biometricLockEnabled,
                        onChanged: (v) => _toggleBiometricLock(context, v),
                      ),
                      const DrimDivider(indent: 52),
                      _SettingNavRow(
                        icon: Icons.key_rounded,
                        title: l10n.settingBackupTitle,
                        subtitle: l10n.settingBackupSub,
                        onTap: () => _openBackupSheet(context, finish),
                      ),
                      const DrimDivider(indent: 52),
                      InkWell(
                        borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(DrimTokens.radiusCard),
                        ),
                        onTap: () => _confirmPanicWipe(context),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 14,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 30,
                                height: 30,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: DrimColors.danger.withAlpha(32),
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: const Icon(
                                  Icons.delete_forever_rounded,
                                  size: 17,
                                  color: DrimColors.danger,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      l10n.panicWipeTitle,
                                      style: const TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w600,
                                        color: DrimColors.danger,
                                      ),
                                    ),
                                    Text(
                                      l10n.panicWipeSub,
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
                    ],
                  ),
                ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileSegmentBtn extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _ProfileSegmentBtn({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: DrimTokens.microFast,
        curve: DrimTokens.curveOut,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
        decoration: BoxDecoration(
          color: active ? DrimColors.surfaceHover : Colors.transparent,
          borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: active ? DrimColors.inkPrimary : DrimColors.inkSecondary,
          ),
        ),
      ),
    );
  }
}

class _SettingNavRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? trailingText;
  final VoidCallback onTap;

  const _SettingNavRow({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailingText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: DrimColors.surfaceRaised,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icon, size: 17, color: DrimColors.inkPrimary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: DrimColors.inkMuted,
                      ),
                    ),
                ],
              ),
            ),
            if (trailingText != null) ...[
              Flexible(
                child: Text(
                  trailingText!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    color: DrimColors.inkSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 4),
            ],
            const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: DrimColors.inkMuted,
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderCircleButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _HeaderCircleButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: DrimColors.surfaceRaised,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 19, color: DrimColors.inkPrimary),
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _FilterPill({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: DrimTokens.microFast,
        curve: DrimTokens.curveOut,
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7),
        decoration: BoxDecoration(
          color: active ? DrimColors.inkPrimary : DrimColors.surface,
          borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: active ? DrimColors.inkOnLight : DrimColors.inkSecondary,
          ),
        ),
      ),
    );
  }
}

class _InboxEntry {
  final PeerContact? peer;
  final GroupRoom? group;
  final DateTime sortAt;
  final bool isOnline;

  const _InboxEntry._({
    this.peer,
    this.group,
    required this.sortAt,
    required this.isOnline,
  });

  factory _InboxEntry.peer({
    required PeerContact peer,
    required DateTime sortAt,
    required bool isOnline,
  }) =>
      _InboxEntry._(peer: peer, sortAt: sortAt, isOnline: isOnline);

  factory _InboxEntry.group({
    required GroupRoom group,
    required DateTime sortAt,
    required bool isOnline,
  }) =>
      _InboxEntry._(group: group, sortAt: sortAt, isOnline: isOnline);

  int get unreadCount => group?.unreadCount ?? peer?.unreadCount ?? 0;
  bool get isPinned => group?.isPinned ?? peer?.isPinned ?? false;
  String? get rawPreview => group?.lastMessagePreview ?? peer?.lastMessagePreview;
}

class _CleanInboxTile extends StatelessWidget {
  final _InboxEntry entry;
  final List<({String nickname, Uint8List? avatarBytes})> groupMembers;
  final DrimFinish finish;
  final double gutter;
  final DrimL10n l10n;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _CleanInboxTile({
    required this.entry,
    required this.groupMembers,
    required this.finish,
    required this.gutter,
    required this.l10n,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final isGroup = entry.group != null;
    final title = isGroup ? entry.group!.name : entry.peer!.nickname;
    final unread = entry.unreadCount > 0;
    final rawPrev = entry.rawPreview;
    final preview = (rawPrev != null && rawPrev.isNotEmpty)
        ? _formatPreview(rawPrev, l10n)
        : (isGroup ? l10n.previewGroupCreated : l10n.previewEmptyChat);
    final lastAt =
        isGroup ? entry.group!.lastMessageAt : entry.peer!.lastMessageAt;

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: gutter, vertical: 10),
        child: SizedBox(
          height: 54,
          child: Row(
            children: [
              isGroup
                  ? DrimGroupAvatar(
                      groupName: title,
                      members: groupMembers,
                      size: 54,
                      showOnlineDot: entry.isOnline,
                      finish: finish,
                    )
                  : DrimAvatar(
                      label: title,
                      avatarBytes: entry.peer!.avatarBytes,
                      size: 54,
                      showOnlineDot: entry.isOnline,
                      finish: finish,
                      frame: DrimAvatarFrame.fromId(entry.peer!.avatarFrameId),
                    ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight:
                                  unread ? FontWeight.w700 : FontWeight.w600,
                              color: DrimColors.inkPrimary,
                            ),
                          ),
                        ),
                        if (entry.isPinned) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.push_pin_rounded,
                            size: 13,
                            color: finish.accent.withAlpha(210),
                          ),
                        ],
                        if (lastAt != null) ...[
                          const SizedBox(width: 8),
                          Text(
                            _fmtInboxTime(lastAt, l10n),
                            style: TextStyle(
                              fontSize: 12,
                              color: unread
                                  ? DrimColors.inkPrimary
                                  : DrimColors.inkMuted,
                              fontFeatures: DrimType.tabular,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight:
                                  unread ? FontWeight.w500 : FontWeight.w400,
                              color: unread
                                  ? DrimColors.inkPrimary
                                  : DrimColors.inkSecondary,
                            ),
                          ),
                        ),
                        if (unread) ...[
                          const SizedBox(width: 10),
                          Container(
                            constraints: const BoxConstraints(
                              minWidth: 20,
                              minHeight: 20,
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: finish.accent,
                              borderRadius:
                                  BorderRadius.circular(DrimTokens.radiusPill),
                            ),
                            child: Text(
                              entry.unreadCount > 99
                                  ? '99+'
                                  : '${entry.unreadCount}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: finish.accentInk,
                                height: 1.0,
                                fontFeatures: DrimType.tabular,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _formatPreview(String raw, DrimL10n l10n) {
    if (raw == 'ยกเลิกข้อความแล้ว') return l10n.previewRecalled;
    if (raw.startsWith('[หมุดนัดพบ] ')) {
      return '${l10n.previewMeetup} · ${raw.substring('[หมุดนัดพบ] '.length)}';
    }
    if (raw == '[รูปภาพ]') return l10n.previewPhoto;
    if (raw.startsWith('[รูปภาพ] ')) {
      return '${l10n.previewPhoto} · ${raw.substring('[รูปภาพ] '.length)}';
    }
    if (raw.startsWith('[SOS] ')) {
      return 'SOS · ${raw.substring('[SOS] '.length)}';
    }
    return raw;
  }

  static String _fmtInboxTime(DateTime dt, DrimL10n l10n) {
    final now = DateTime.now();
    final sameDay =
        now.year == dt.year && now.month == dt.month && now.day == dt.day;
    if (sameDay) {
      final hh = dt.hour.toString().padLeft(2, '0');
      final mm = dt.minute.toString().padLeft(2, '0');
      return '$hh:$mm';
    }
    final yesterday = now.subtract(const Duration(days: 1));
    if (yesterday.year == dt.year &&
        yesterday.month == dt.month &&
        yesterday.day == dt.day) {
      return l10n.yesterday;
    }
    return '${dt.day} ${l10n.monthShort(dt.month)}';
  }
}

class _RadarRingsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = Colors.white.withAlpha(18);
    for (final r in [58.0, 96.0, 134.0]) {
      canvas.drawCircle(center, r, ringPaint);
    }
    final crossPaint = Paint()
      ..color = Colors.white.withAlpha(10)
      ..strokeWidth = 0.8;
    canvas.drawLine(
      Offset(center.dx - 134, center.dy),
      Offset(center.dx + 134, center.dy),
      crossPaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - 134),
      Offset(center.dx, center.dy + 134),
      crossPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _MiniStatChip extends StatelessWidget {
  final String label;
  final String value;

  const _MiniStatChip({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: DrimColors.surfaceRaised,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              color: DrimColors.inkMuted,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            value,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: DrimColors.inkPrimary,
              fontFeatures: DrimType.tabular,
            ),
          ),
        ],
      ),
    );
  }
}

class _FinishPreviewCard extends StatelessWidget {
  final DrimFinish finish;
  final bool selected;
  final bool unlocked;
  final DrimL10n l10n;
  final VoidCallback onTap;

  const _FinishPreviewCard({
    required this.finish,
    required this.selected,
    required this.unlocked,
    required this.l10n,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: DrimTokens.microFast,
        decoration: BoxDecoration(
          color: finish.surfaceColor,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? finish.accent : DrimColors.hairline,
            width: selected ? 1.6 : 0.8,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16.5),
          child: Stack(
            fit: StackFit.expand,
            children: [
              DrimThemeAtmosphere(
                finish: finish,
                compact: true,
                intensity: 1.0,
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: finish.surfaceRaisedColor.withAlpha(235),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          l10n.finishPreviewIncoming,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 10,
                            color: DrimColors.inkPrimary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: finish.bubbleFill,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          l10n.finishPreviewOutgoing,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: finish.bubbleInk,
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: finish.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            finish.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: DrimColors.inkPrimary,
                            ),
                          ),
                        ),
                        if (selected)
                          Icon(
                            Icons.check_circle_rounded,
                            size: 16,
                            color: finish.accent,
                          )
                        else if (!unlocked)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: finish.surfaceRaisedColor.withAlpha(235),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${finish.sparkCost}⚡',
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: DrimColors.inkSecondary,
                                fontFeatures: DrimType.tabular,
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
        ),
      ),
    );
  }
}

class _SettingToggleRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SettingToggleRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: DrimColors.surfaceRaised,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 17, color: DrimColors.inkPrimary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: DrimColors.inkPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12,
                    color: DrimColors.inkMuted,
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: value,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}
