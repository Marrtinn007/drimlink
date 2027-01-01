import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/drim_controller.dart';
import '../l10n/drim_l10n.dart';
import '../theme/drim_theme.dart';
import '../widgets/drim_chat_cosmetics.dart';
import '../widgets/drim_primitives.dart';
import '../widgets/drim_theme_atmosphere.dart';
import '../widgets/spark_confirm_dialog.dart';

/// Unified Matte OLED Drim Spark Shop organized into 2 crystal-clear zones:
///
/// **Your Style (worn by you everywhere):**
/// 0 = Avatar Frames (12) — friends see your frame everywhere
/// 1 = Chat Bubbles (9) — stamped on your new outgoing messages in every chat
/// 2 = QR Pass Cards (6) — shown on your QR card when pairing/sharing
///
/// **Chat Rooms (unlocked once, applied per chat & shared with that room):**
/// 3 = Chat Themes (10) — room accent, atmosphere & default bubble colors
/// 4 = Chat Wallpapers (8) — room backdrop (blur/dim/album adjusted inside chat)
class SparkShopScreen extends StatefulWidget {
  final DrimController controller;
  final int initialCategory;

  const SparkShopScreen({
    super.key,
    required this.controller,
    this.initialCategory = 0,
  });

  @override
  State<SparkShopScreen> createState() => _SparkShopScreenState();
}

class _SparkShopScreenState extends State<SparkShopScreen> {
  late int _category;

  DrimController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _category = widget.initialCategory.clamp(0, 4);
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _tapPersonalItem({
    required bool alreadyUnlocked,
    required int cost,
    required Future<bool> Function() action,
    required String label,
    required DrimFinish finish,
    required DrimL10n l10n,
  }) async {
    if (!alreadyUnlocked && cost > 0) {
      if (controller.sparkBalance < cost) {
        HapticFeedback.vibrate();
        _showToast(l10n.sparkInsufficientToast);
        return;
      }
      final confirmed = await showSparkUnlockConfirmDialog(
        context,
        itemLabel: label,
        cost: cost,
        currentBalance: controller.sparkBalance,
        finish: finish,
        l10n: l10n,
      );
      if (!confirmed || !mounted) return;
    }
    final ok = await action();
    if (!ok) {
      HapticFeedback.vibrate();
      _showToast(l10n.sparkInsufficientToast);
      return;
    }
    HapticFeedback.mediumImpact();
    if (!alreadyUnlocked) {
      _showToast(l10n.sparkUnlockedToast(label));
    }
  }

  Future<void> _tapRoomItem({
    required bool alreadyUnlocked,
    required String shopKey,
    required int cost,
    required String label,
    required DrimFinish finish,
    required DrimL10n l10n,
    required bool Function(String convId, bool isGroup) isCurrentlyApplied,
    required Future<void> Function(String convId, bool isGroup) applyToChat,
  }) async {
    if (!alreadyUnlocked && cost > 0) {
      if (controller.sparkBalance < cost) {
        HapticFeedback.vibrate();
        _showToast(l10n.sparkInsufficientToast);
        return;
      }
      final confirmed = await showSparkUnlockConfirmDialog(
        context,
        itemLabel: label,
        cost: cost,
        currentBalance: controller.sparkBalance,
        finish: finish,
        l10n: l10n,
      );
      if (!confirmed || !mounted) return;
      final ok = await controller.unlockShopItem(shopKey: shopKey, cost: cost);
      if (!ok) {
        HapticFeedback.vibrate();
        _showToast(l10n.sparkInsufficientToast);
        return;
      }
      HapticFeedback.mediumImpact();
      _showToast(l10n.sparkUnlockedToast(label));
    }

    if (!mounted) return;
    await _showApplyToChatSheet(
      label: label,
      finish: finish,
      l10n: l10n,
      isCurrentlyApplied: isCurrentlyApplied,
      applyToChat: applyToChat,
    );
  }

  Future<void> _showApplyToChatSheet({
    required String label,
    required DrimFinish finish,
    required DrimL10n l10n,
    required bool Function(String convId, bool isGroup) isCurrentlyApplied,
    required Future<void> Function(String convId, bool isGroup) applyToChat,
  }) async {
    final peers = controller.contacts;
    final groups = controller.groups;
    final hasAnyChat = peers.isNotEmpty || groups.isNotEmpty;

    if (!hasAnyChat) {
      _showToast(l10n.sparkApplyNoChats);
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: DrimColors.surfaceRaised,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(DrimTokens.radiusPanel)),
      ),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.62,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(45),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Text(
                  l10n.sparkApplySheetTitle(label),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: DrimColors.inkPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  l10n.sparkApplySheetSub,
                  style: const TextStyle(
                    fontSize: 12,
                    color: DrimColors.inkMuted,
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final peer in peers)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: DrimAvatar(
                            label: peer.nickname,
                            avatarBytes: peer.avatarBytes,
                            size: 40,
                            finish: finish,
                            frame: DrimAvatarFrame.fromId(peer.avatarFrameId),
                            fitFrame: true,
                          ),
                          title: Text(
                            peer.nickname,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: DrimColors.inkPrimary,
                            ),
                          ),
                          trailing: isCurrentlyApplied(peer.userId, false)
                              ? Icon(
                                  Icons.check_circle_rounded,
                                  color: finish.accent,
                                  size: 20,
                                )
                              : const Icon(
                                  Icons.chevron_right_rounded,
                                  color: DrimColors.inkMuted,
                                  size: 20,
                                ),
                          onTap: () async {
                            Navigator.of(ctx).pop();
                            HapticFeedback.mediumImpact();
                            await applyToChat(peer.userId, false);
                            _showToast(
                              l10n.sparkAppliedToChatToast(label, peer.nickname),
                            );
                          },
                        ),
                      for (final grp in groups)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: DrimGroupAvatar(
                            groupName: grp.name,
                            members: controller
                                .membersForGroup(grp.groupId)
                                .take(2)
                                .map((m) => (
                                      nickname: m.nickname,
                                      avatarBytes: m.avatarBytes,
                                    ))
                                .toList(),
                            size: 40,
                            finish: finish,
                          ),
                          title: Text(
                            grp.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: DrimColors.inkPrimary,
                            ),
                          ),
                          trailing: isCurrentlyApplied(grp.groupId, true)
                              ? Icon(
                                  Icons.check_circle_rounded,
                                  color: finish.accent,
                                  size: 20,
                                )
                              : const Icon(
                                  Icons.chevron_right_rounded,
                                  color: DrimColors.inkMuted,
                                  size: 20,
                                ),
                          onTap: () async {
                            Navigator.of(ctx).pop();
                            HapticFeedback.mediumImpact();
                            await applyToChat(grp.groupId, true);
                            _showToast(
                              l10n.sparkAppliedToChatToast(label, grp.name),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  ({String badge, String hint, bool isChatZone}) _zoneInfo(DrimL10n l10n) {
    return switch (_category) {
      0 => (
          badge: l10n.sparkZoneMeBadge,
          hint: l10n.sparkHintFrames,
          isChatZone: false,
        ),
      1 => (
          badge: l10n.sparkZoneMeBadge,
          hint: l10n.sparkHintBubbles,
          isChatZone: false,
        ),
      2 => (
          badge: l10n.sparkZoneMeBadge,
          hint: l10n.sparkHintQr,
          isChatZone: false,
        ),
      3 => (
          badge: l10n.sparkZoneChatBadge,
          hint: l10n.sparkHintThemes,
          isChatZone: true,
        ),
      _ => (
          badge: l10n.sparkZoneChatBadge,
          hint: l10n.sparkHintWallpapers,
          isChatZone: true,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final l10n = DrimL10n.of(context);
        const finish = DrimFinish.voltField;
        final gutter = DrimTokens.pageGutter(context);

        final tabs = [
          l10n.sparkShopTabFrames,
          l10n.sparkShopTabBubbles,
          l10n.sparkShopTabQr,
          l10n.sparkShopTabThemes,
          l10n.sparkShopTabWallpapers,
        ];
        final zone = _zoneInfo(l10n);

        return Scaffold(
          backgroundColor: DrimColors.canvas,
          appBar: AppBar(
            backgroundColor: DrimColors.canvas,
            title: Text(
              l10n.sparkShopTitle,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.3,
              ),
            ),
            actions: [
              Padding(
                padding: EdgeInsets.only(right: gutter),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: finish.surfaceRaisedColor,
                      borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
                      border: Border.all(color: finish.accent.withAlpha(80)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.bolt_rounded,
                          size: 15,
                          color: finish.accent,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${controller.sparkBalance}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: DrimColors.inkPrimary,
                            fontFeatures: DrimType.tabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          extendBodyBehindAppBar: false,
          body: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 660),
                child: Column(
                  children: [
                    SizedBox(
                      height: 44,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.symmetric(horizontal: gutter),
                        itemCount: tabs.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (context, idx) {
                          final active = _category == idx;
                          return GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _category = idx);
                            },
                            child: AnimatedContainer(
                              duration: DrimTokens.microFast,
                              curve: DrimTokens.curveOut,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 15,
                                vertical: 9,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: active
                                    ? DrimColors.inkPrimary
                                    : DrimColors.surface,
                                borderRadius: BorderRadius.circular(
                                  DrimTokens.radiusPill,
                                ),
                                border: Border.all(
                                  color: active
                                      ? DrimColors.inkPrimary
                                      : Colors.white.withAlpha(16),
                                  width: 0.7,
                                ),
                              ),
                              child: Text(
                                tabs[idx],
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: active
                                      ? DrimColors.inkOnLight
                                      : DrimColors.inkSecondary,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    Padding(
                      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: DrimColors.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.white.withAlpha(12),
                            width: 0.7,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: zone.isChatZone
                                    ? const Color(0x2856CCF2)
                                    : finish.accent.withAlpha(32),
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: Text(
                                zone.badge,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: zone.isChatZone
                                      ? const Color(0xFF7DD3FC)
                                      : finish.accent,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                zone.hint,
                                style: const TextStyle(
                                  fontSize: 12,
                                  height: 1.3,
                                  color: DrimColors.inkSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 32),
                        child: switch (_category) {
                          0 => _buildFramesGrid(l10n, finish),
                          1 => _buildBubblesSection(l10n, finish),
                          2 => _buildQrGrid(l10n, finish),
                          3 => _buildThemesGrid(l10n, finish),
                          _ => _buildWallpapersGrid(l10n, finish),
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

  Widget _buildFramesGrid(DrimL10n l10n, DrimFinish activeFinish) {
    final meName = controller.identity?.nickname ?? 'DrimLink';
    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 2,
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 0.80,
      children: [
        for (final frame in DrimAvatarFrame.values)
          _AvatarFrameCard(
            frame: frame,
            meName: meName,
            avatarBytes: controller.localAvatarBytes,
            activeFinish: activeFinish,
            equipped: controller.activeAvatarFrame == frame,
            unlocked: frame.sparkCost == 0 ||
                controller.isShopItemUnlocked(frame.shopKey),
            l10n: l10n,
            onTap: () => _tapPersonalItem(
              alreadyUnlocked: frame.sparkCost == 0 ||
                  controller.isShopItemUnlocked(frame.shopKey),
              cost: frame.sparkCost,
              action: () => controller.unlockOrEquipAvatarFrame(frame),
              label: frame.label,
              finish: activeFinish,
              l10n: l10n,
            ),
          ),
      ],
    );
  }

  Widget _buildBubblesSection(DrimL10n l10n, DrimFinish activeFinish) {
    final activeBubble = controller.activeBubbleStyle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(
            color: activeFinish.surfaceColor.withAlpha(225),
            borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
            border: Border.all(
              color: activeFinish.accent.withAlpha(56),
              width: 0.9,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    activeBubble.label,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    l10n.isThai ? 'พรีวิวขนาดจริง' : 'Live preview',
                    style: const TextStyle(
                      fontSize: 12,
                      color: DrimColors.inkMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: DrimBubbleDecorator(
                  style: activeBubble,
                  finish: activeFinish,
                  borderRadius: BorderRadius.circular(20),
                  maxWidth: 270,
                  reduceMotion: controller.reduceMotion,
                  builder: (txtColor) => Text(
                    l10n.isThai
                        ? 'ข้อความใหม่ทุกห้องจะเป็นกรอบนี้ แม้เปลี่ยนธีมแชท ✨'
                        : 'Your outgoing messages wear this on any chat theme ✨',
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                      color: txtColor,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.92,
          children: [
            for (final style in DrimBubbleStyle.values)
              _BubbleStyleCard(
                style: style,
                activeFinish: activeFinish,
                equipped: activeBubble == style,
                unlocked: style.sparkCost == 0 ||
                    controller.isShopItemUnlocked(style.shopKey),
                reduceMotion: controller.reduceMotion,
                l10n: l10n,
                onTap: () => _tapPersonalItem(
                  alreadyUnlocked: style.sparkCost == 0 ||
                      controller.isShopItemUnlocked(style.shopKey),
                  cost: style.sparkCost,
                  action: () => controller.unlockOrEquipBubbleStyle(style),
                  label: style.label,
                  finish: activeFinish,
                  l10n: l10n,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildQrGrid(DrimL10n l10n, DrimFinish activeFinish) {
    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 2,
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 0.78,
      children: [
        for (final style in DrimQrStyle.values)
          _QrStyleCard(
            style: style,
            surfaceColor: activeFinish.surfaceColor,
            equipped: controller.activeQrStyle == style,
            unlocked: style.sparkCost == 0 ||
                controller.isShopItemUnlocked(style.shopKey),
            l10n: l10n,
            accent: activeFinish.accent,
            onTap: () => _tapPersonalItem(
              alreadyUnlocked: style.sparkCost == 0 ||
                  controller.isShopItemUnlocked(style.shopKey),
              cost: style.sparkCost,
              action: () => controller.unlockOrEquipQrStyle(style),
              label: style.label,
              finish: activeFinish,
              l10n: l10n,
            ),
          ),
      ],
    );
  }

  Widget _buildThemesGrid(DrimL10n l10n, DrimFinish activeFinish) {
    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 2,
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 0.80,
      children: [
        for (final theme in DrimFinish.values)
          _ChatThemeCard(
            theme: theme,
            activeFinish: activeFinish,
            unlocked: theme.sparkCost == 0 ||
                controller.isShopItemUnlocked(theme.shopKey),
            reduceMotion: controller.reduceMotion,
            l10n: l10n,
            onTap: () => _tapRoomItem(
              alreadyUnlocked: theme.sparkCost == 0 ||
                  controller.isShopItemUnlocked(theme.shopKey),
              shopKey: theme.shopKey,
              cost: theme.sparkCost,
              label: theme.label,
              finish: activeFinish,
              l10n: l10n,
              isCurrentlyApplied: (convId, isGroup) =>
                  controller
                      .appearanceForChat(convId, isGroup: isGroup)
                      .finish ==
                  theme,
              applyToChat: (convId, isGroup) async {
                await controller.unlockOrEquipChatFinish(
                  conversationId: convId,
                  isGroup: isGroup,
                  finish: theme,
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildWallpapersGrid(DrimL10n l10n, DrimFinish activeFinish) {
    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 2,
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 0.78,
      children: [
        for (final wall in DrimChatWallpaper.values)
          _WallpaperCard(
            wallpaper: wall,
            activeFinish: activeFinish,
            unlocked: wall.sparkCost == 0 ||
                controller.isShopItemUnlocked(wall.shopKey),
            reduceMotion: controller.reduceMotion,
            l10n: l10n,
            onTap: () => _tapRoomItem(
              alreadyUnlocked: wall.sparkCost == 0 ||
                  controller.isShopItemUnlocked(wall.shopKey),
              shopKey: wall.shopKey,
              cost: wall.sparkCost,
              label: wall.label,
              finish: activeFinish,
              l10n: l10n,
              isCurrentlyApplied: (convId, isGroup) {
                final app =
                    controller.appearanceForChat(convId, isGroup: isGroup);
                final hasCustom = app.customWallpaperPath != null &&
                    app.customWallpaperPath!.isNotEmpty;
                return !hasCustom && app.wallpaper == wall;
              },
              applyToChat: (convId, isGroup) async {
                await controller.unlockOrEquipChatWallpaper(
                  conversationId: convId,
                  isGroup: isGroup,
                  wall: wall,
                );
              },
            ),
          ),
      ],
    );
  }
}

class _AnimatedBadge extends StatelessWidget {
  final String label;
  final Color accent;

  const _AnimatedBadge({required this.label, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: accent.withAlpha(32),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: accent,
        ),
      ),
    );
  }
}

class _AvatarFrameCard extends StatelessWidget {
  final DrimAvatarFrame frame;
  final String meName;
  final Uint8List? avatarBytes;
  final DrimFinish activeFinish;
  final bool equipped;
  final bool unlocked;
  final DrimL10n l10n;
  final VoidCallback onTap;

  const _AvatarFrameCard({
    required this.frame,
    required this.meName,
    required this.avatarBytes,
    required this.activeFinish,
    required this.equipped,
    required this.unlocked,
    required this.l10n,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final avatarDiameter = frame.artScale > 2.0 ? 52.0 : 58.0;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: DrimTokens.microFast,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: activeFinish.surfaceColor.withAlpha(228),
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
          border: Border.all(
            color: equipped ? activeFinish.accent : DrimColors.hairline,
            width: equipped ? 1.6 : 0.8,
          ),
        ),
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: frame.isAnimated
                  ? _AnimatedBadge(
                      label: l10n.sparkAnimatedTag,
                      accent: activeFinish.accent,
                    )
                  : const SizedBox(height: 16),
            ),
            const Spacer(),
            DrimAvatar(
              label: meName,
              avatarBytes: avatarBytes,
              size: avatarDiameter,
              onlineDotCutout: activeFinish.surfaceColor,
              finish: activeFinish,
              frame: frame,
            ),
            const Spacer(),
            Text(
              frame.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: DrimColors.inkPrimary,
              ),
            ),
            const SizedBox(height: 8),
            _ShopStatusChip(
              equipped: equipped,
              unlocked: unlocked,
              cost: frame.sparkCost,
              accent: activeFinish.accent,
              l10n: l10n,
            ),
          ],
        ),
      ),
    );
  }
}

class _BubbleStyleCard extends StatelessWidget {
  final DrimBubbleStyle style;
  final DrimFinish activeFinish;
  final bool equipped;
  final bool unlocked;
  final bool reduceMotion;
  final DrimL10n l10n;
  final VoidCallback onTap;

  const _BubbleStyleCard({
    required this.style,
    required this.activeFinish,
    required this.equipped,
    required this.unlocked,
    required this.reduceMotion,
    required this.l10n,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: DrimTokens.microFast,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: activeFinish.surfaceColor.withAlpha(228),
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
          border: Border.all(
            color: equipped ? activeFinish.accent : DrimColors.hairline,
            width: equipped ? 1.6 : 0.8,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Spacer(),
            Center(
              child: DrimBubbleDecorator(
                style: style,
                finish: activeFinish,
                borderRadius: BorderRadius.circular(18),
                maxWidth: 146,
                reduceMotion: reduceMotion,
                builder: (txtColor) => Text(
                  l10n.finishPreviewOutgoing,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: txtColor,
                  ),
                ),
              ),
            ),
            const Spacer(),
            Text(
              style.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: DrimColors.inkPrimary,
              ),
            ),
            const SizedBox(height: 7),
            _ShopStatusChip(
              equipped: equipped,
              unlocked: unlocked,
              cost: style.sparkCost,
              accent: activeFinish.accent,
              l10n: l10n,
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatThemeCard extends StatelessWidget {
  final DrimFinish theme;
  final DrimFinish activeFinish;
  final bool unlocked;
  final bool reduceMotion;
  final DrimL10n l10n;
  final VoidCallback onTap;

  const _ChatThemeCard({
    required this.theme,
    required this.activeFinish,
    required this.unlocked,
    required this.reduceMotion,
    required this.l10n,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: DrimTokens.microFast,
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: activeFinish.surfaceColor.withAlpha(228),
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
          border: Border.all(
            color: DrimColors.hairline,
            width: 0.8,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    DrimThemeAtmosphere(
                      finish: theme,
                      reduceMotion: reduceMotion,
                      compact: true,
                    ),
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              width: 54,
                              height: 12,
                              decoration: BoxDecoration(
                                color: theme.surfaceRaisedColor.withAlpha(235),
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Container(
                              width: 68,
                              height: 12,
                              decoration: BoxDecoration(
                                color: theme.bubbleFill,
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (theme.isAnimated)
                      Positioned(
                        top: 7,
                        right: 7,
                        child: _AnimatedBadge(
                          label: l10n.sparkAnimatedTag,
                          accent: theme.accent,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 9),
            Text(
              theme.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: DrimColors.inkPrimary,
              ),
            ),
            const SizedBox(height: 6),
            _ShopStatusChip(
              equipped: false,
              unlocked: unlocked,
              isRoomItem: true,
              cost: theme.sparkCost,
              accent: activeFinish.accent,
              l10n: l10n,
            ),
          ],
        ),
      ),
    );
  }
}

class _WallpaperCard extends StatelessWidget {
  final DrimChatWallpaper wallpaper;
  final DrimFinish activeFinish;
  final bool unlocked;
  final bool reduceMotion;
  final DrimL10n l10n;
  final VoidCallback onTap;

  const _WallpaperCard({
    required this.wallpaper,
    required this.activeFinish,
    required this.unlocked,
    required this.reduceMotion,
    required this.l10n,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: DrimTokens.microFast,
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: activeFinish.surfaceColor.withAlpha(228),
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
          border: Border.all(
            color: DrimColors.hairline,
            width: 0.8,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    DrimChatWallpaperBackdrop(
                      wallpaper: wallpaper,
                      accent: activeFinish.accent,
                      reduceMotion: reduceMotion,
                      compact: true,
                    ),
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              width: 58,
                              height: 12,
                              decoration: BoxDecoration(
                                color: DrimColors.surfaceHover.withAlpha(225),
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Container(
                              width: 68,
                              height: 12,
                              decoration: BoxDecoration(
                                color: activeFinish.bubbleFill,
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (wallpaper.isAnimated)
                      Positioned(
                        top: 7,
                        right: 7,
                        child: _AnimatedBadge(
                          label: l10n.sparkAnimatedTag,
                          accent: activeFinish.accent,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 9),
            Text(
              wallpaper.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: DrimColors.inkPrimary,
              ),
            ),
            const SizedBox(height: 6),
            _ShopStatusChip(
              equipped: false,
              unlocked: unlocked,
              isRoomItem: true,
              cost: wallpaper.sparkCost,
              accent: activeFinish.accent,
              l10n: l10n,
            ),
          ],
        ),
      ),
    );
  }
}

class _QrStyleCard extends StatelessWidget {
  final DrimQrStyle style;
  final Color surfaceColor;
  final bool equipped;
  final bool unlocked;
  final DrimL10n l10n;
  final Color accent;
  final VoidCallback onTap;

  const _QrStyleCard({
    required this.style,
    required this.surfaceColor,
    required this.equipped,
    required this.unlocked,
    required this.l10n,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: DrimTokens.microFast,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: surfaceColor.withAlpha(228),
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
          border: Border.all(
            color: equipped ? accent : DrimColors.hairline,
            width: equipped ? 1.6 : 0.8,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (style.assetPath != null)
                      Image.asset(
                        style.assetPath!,
                        fit: BoxFit.cover,
                      )
                    else
                      Container(
                        decoration: BoxDecoration(
                          color: DrimColors.surface,
                          border: Border.all(
                            color: style.borderColor,
                            width: 1.5,
                          ),
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    Center(
                      child: Container(
                        width: 58,
                        height: 58,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.qr_code_2_rounded,
                          size: 40,
                          color: Color(0xFF0A0A0D),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              style.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: DrimColors.inkPrimary,
              ),
            ),
            const SizedBox(height: 6),
            _ShopStatusChip(
              equipped: equipped,
              unlocked: unlocked,
              cost: style.sparkCost,
              accent: accent,
              l10n: l10n,
            ),
          ],
        ),
      ),
    );
  }
}

class _ShopStatusChip extends StatelessWidget {
  final bool equipped;
  final bool unlocked;
  final bool isRoomItem;
  final int cost;
  final Color accent;
  final DrimL10n l10n;

  const _ShopStatusChip({
    required this.equipped,
    required this.unlocked,
    this.isRoomItem = false,
    required this.cost,
    required this.accent,
    required this.l10n,
  });

  @override
  Widget build(BuildContext context) {
    final String label;
    final Color bg;
    final Color fg;

    if (equipped) {
      label = l10n.sparkEquipped;
      bg = accent.withAlpha(32);
      fg = accent;
    } else if (unlocked) {
      if (isRoomItem) {
        label = l10n.sparkUseInChat;
        bg = const Color(0x2256CCF2);
        fg = const Color(0xFF7DD3FC);
      } else {
        label = cost == 0 ? l10n.sparkFree : l10n.sparkOwned;
        bg = DrimColors.surfaceRaised;
        fg = DrimColors.inkSecondary;
      }
    } else {
      label = l10n.sparkUnlockFor(cost);
      bg = DrimColors.surfaceHover;
      fg = DrimColors.inkPrimary;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}
