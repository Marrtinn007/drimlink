import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/drim_controller.dart';
import '../l10n/drim_l10n.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';
import '../widgets/drim_chat_route.dart';
import '../widgets/drim_primitives.dart';
import 'chat_screen.dart';
import 'qr_pair_screen.dart';

/// Clean Matte OLED Friends Directory distinguishing Mutual QR-verified friends
/// from one-way paired peers, with live BLE online status, Block, and Delete actions.
class FriendsScreen extends StatefulWidget {
  final DrimController controller;

  const FriendsScreen({super.key, required this.controller});

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

enum _FriendsFilter { mutual, all }

class _FriendsScreenState extends State<FriendsScreen> {
  _FriendsFilter _filter = _FriendsFilter.mutual;

  DrimController get controller => widget.controller;

  Future<void> _confirmBlock(BuildContext context, PeerContact peer) async {
    final l10n = DrimL10n.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DrimColors.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
        ),
        title: Text(
          l10n.blockConfirmTitle(peer.nickname),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        content: Text(l10n.blockConfirmBody, style: DrimType.meta),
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
              l10n.blockUser,
              style: const TextStyle(
                color: DrimColors.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    if (ok == true) {
      HapticFeedback.mediumImpact();
      await controller.blockPeer(peer.userId);
    }
  }

  void _showPeerMenu(BuildContext context, PeerContact peer) {
    final l10n = DrimL10n.of(context);
    HapticFeedback.selectionClick();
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
                onTap: () {
                  Navigator.of(ctx).pop();
                  _confirmBlock(context, peer);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline_rounded,
                  color: DrimColors.danger,
                ),
                title: Text(
                  l10n.deleteFriendAction,
                  style: const TextStyle(
                    color: DrimColors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await controller.deleteFriend(peer.userId);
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
        final l10n = DrimL10n.of(context);
        final finish = controller.activeFinish;
        final all = controller.contacts;
        final mutual = controller.mutualFriends;
        final shown = _filter == _FriendsFilter.mutual ? mutual : all;
        final gutter = DrimTokens.pageGutter(context);

        return Scaffold(
          backgroundColor: DrimColors.canvas,
          appBar: AppBar(
            backgroundColor: DrimColors.canvas,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            title: Text(
              l10n.friendsTitle,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: DrimColors.inkPrimary,
              ),
            ),
            actions: [
              IconButton(
                tooltip: l10n.nearbyScanButton,
                icon: const Icon(
                  Icons.qr_code_scanner_rounded,
                  color: DrimColors.inkPrimary,
                ),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => QrPairScreen(
                        controller: controller,
                        initialTab: 1,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 12),
                      child: Row(
                        children: [
                          _FriendsPill(
                            label: '${l10n.friendsMutualTab} (${mutual.length})',
                            active: _filter == _FriendsFilter.mutual,
                            onTap: () =>
                                setState(() => _filter = _FriendsFilter.mutual),
                          ),
                          const SizedBox(width: 8),
                          _FriendsPill(
                            label: '${l10n.friendsAllTab} (${all.length})',
                            active: _filter == _FriendsFilter.all,
                            onTap: () =>
                                setState(() => _filter = _FriendsFilter.all),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: shown.isEmpty
                          ? Center(
                              child: Padding(
                                padding: EdgeInsets.all(gutter + 20),
                                child: Text(
                                  _filter == _FriendsFilter.mutual
                                      ? l10n.friendsEmptyMutual
                                      : l10n.friendsEmptyAll,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    color: DrimColors.inkMuted,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                            )
                          : ListView.separated(
                              padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 32),
                              itemCount: shown.length,
                              separatorBuilder: (_, __) =>
                                  const DrimDivider(indent: 66),
                              itemBuilder: (context, idx) {
                                final peer = shown[idx];
                                final online =
                                    controller.nearbyStatusFor(peer.userId) !=
                                        null;
                                return InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    Navigator.of(context).push<void>(
                                      DrimChatPageRoute(
                                        builder: (_) => ChatScreen(
                                          controller: controller,
                                          peer: peer,
                                        ),
                                      ),
                                    );
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 11,
                                    ),
                                    child: Row(
                                      children: [
                                        DrimAvatar(
                                          label: peer.nickname,
                                          avatarBytes: peer.avatarBytes,
                                          size: 46,
                                          showOnlineDot: online,
                                          onlineDotCutout: DrimColors.canvas,
                                          finish: finish,
                                          frame: DrimAvatarFrame.fromId(
                                            peer.avatarFrameId,
                                          ),
                                          fitFrame: true,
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
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontSize: 16,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: DrimColors
                                                            .inkPrimary,
                                                      ),
                                                    ),
                                                  ),
                                                  if (peer.isMutual) ...[
                                                    const SizedBox(width: 6),
                                                    Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 6,
                                                        vertical: 2,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: DrimColors
                                                            .signalLive
                                                            .withAlpha(32),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(6),
                                                      ),
                                                      child: Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          const Icon(
                                                            Icons
                                                                .verified_rounded,
                                                            size: 11,
                                                            color: DrimColors
                                                                .signalLive,
                                                          ),
                                                          const SizedBox(
                                                              width: 3),
                                                          Text(
                                                            l10n.mutualBadgeShort,
                                                            style:
                                                                const TextStyle(
                                                              fontSize: 11,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                              color: DrimColors
                                                                  .signalLive,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                peer.isMutual
                                                    ? (online
                                                        ? l10n.online
                                                        : l10n.mutualVerified)
                                                    : l10n.waitingTheirScan,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  color: online && peer.isMutual
                                                      ? DrimColors.signalLive
                                                      : DrimColors.inkMuted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        IconButton(
                                          icon: const Icon(
                                            Icons.more_horiz_rounded,
                                            color: DrimColors.inkSecondary,
                                          ),
                                          onPressed: () =>
                                              _showPeerMenu(context, peer),
                                        ),
                                      ],
                                    ),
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
        );
      },
    );
  }
}

class _FriendsPill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _FriendsPill({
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
