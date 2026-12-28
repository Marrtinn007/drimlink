import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/drim_controller.dart';
import '../l10n/drim_l10n.dart';
import '../theme/drim_theme.dart';
import '../widgets/drim_primitives.dart';

/// Matte OLED Drim Spark Shop where users spend earned offline relay Spark to
/// unlock and equip Chat Themes, Luxury QR Pass Card Designs, and Avatar Frames.
class SparkShopScreen extends StatefulWidget {
  final DrimController controller;
  final int initialCategory; // 0 = QR Cards, 1 = Frames, 2 = Themes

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
    _category = widget.initialCategory.clamp(0, 2);
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _tapFinish(DrimFinish item, DrimL10n l10n) async {
    final wasUnlocked =
        item.sparkCost == 0 || controller.isShopItemUnlocked(item.shopKey);
    final ok = await controller.unlockOrEquipFinish(item);
    if (!ok) {
      HapticFeedback.vibrate();
      _showToast(l10n.sparkInsufficientToast);
      return;
    }
    HapticFeedback.mediumImpact();
    if (!wasUnlocked) {
      _showToast(l10n.sparkUnlockedToast(item.label));
    }
  }

  Future<void> _tapQrStyle(DrimQrStyle item, DrimL10n l10n) async {
    final wasUnlocked =
        item.sparkCost == 0 || controller.isShopItemUnlocked(item.shopKey);
    final ok = await controller.unlockOrEquipQrStyle(item);
    if (!ok) {
      HapticFeedback.vibrate();
      _showToast(l10n.sparkInsufficientToast);
      return;
    }
    HapticFeedback.mediumImpact();
    if (!wasUnlocked) {
      _showToast(l10n.sparkUnlockedToast(item.label));
    }
  }

  Future<void> _tapAvatarFrame(DrimAvatarFrame item, DrimL10n l10n) async {
    final wasUnlocked =
        item.sparkCost == 0 || controller.isShopItemUnlocked(item.shopKey);
    final ok = await controller.unlockOrEquipAvatarFrame(item);
    if (!ok) {
      HapticFeedback.vibrate();
      _showToast(l10n.sparkInsufficientToast);
      return;
    }
    HapticFeedback.mediumImpact();
    if (!wasUnlocked) {
      _showToast(l10n.sparkUnlockedToast(item.label));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final l10n = DrimL10n.of(context);
        final finish = controller.activeFinish;
        final gutter = DrimTokens.pageGutter(context);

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
                      color: DrimColors.surfaceRaised,
                      borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
                      border: Border.all(color: finish.accent.withAlpha(70)),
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
                            fontSize: 13.5,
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
          body: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(gutter, 6, gutter, 16),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: DrimColors.surface,
                          borderRadius:
                              BorderRadius.circular(DrimTokens.radiusPill),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: _ShopTabPill(
                                label: l10n.sparkShopTabQr,
                                active: _category == 0,
                                onTap: () => setState(() => _category = 0),
                              ),
                            ),
                            Expanded(
                              child: _ShopTabPill(
                                label: l10n.sparkShopTabFrames,
                                active: _category == 1,
                                onTap: () => setState(() => _category = 1),
                              ),
                            ),
                            Expanded(
                              child: _ShopTabPill(
                                label: l10n.sparkShopTabThemes,
                                active: _category == 2,
                                onTap: () => setState(() => _category = 2),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 12),
                      child: Row(
                        children: [
                          Icon(
                            Icons.auto_awesome_rounded,
                            size: 14,
                            color: finish.accent,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              l10n.sparkSubtitle,
                              style: const TextStyle(
                                fontSize: 12,
                                color: DrimColors.inkMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 32),
                        child: switch (_category) {
                          0 => _buildQrGrid(l10n, finish),
                          1 => _buildFramesGrid(l10n, finish),
                          _ => _buildThemesGrid(l10n, finish),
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
            equipped: controller.activeQrStyle == style,
            unlocked: style.sparkCost == 0 ||
                controller.isShopItemUnlocked(style.shopKey),
            l10n: l10n,
            accent: activeFinish.accent,
            onTap: () => _tapQrStyle(style, l10n),
          ),
      ],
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
      childAspectRatio: 0.90,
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
            onTap: () => _tapAvatarFrame(frame, l10n),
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
      childAspectRatio: 1.18,
      children: [
        for (final theme in DrimFinish.values)
          _ThemeShopCard(
            finish: theme,
            equipped: activeFinish == theme,
            unlocked: theme.sparkCost == 0 ||
                controller.isShopItemUnlocked(theme.shopKey),
            l10n: l10n,
            onTap: () => _tapFinish(theme, l10n),
          ),
      ],
    );
  }
}

class _ShopTabPill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _ShopTabPill({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: DrimTokens.microFast,
        curve: DrimTokens.curveOut,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? DrimColors.surfaceHover : Colors.transparent,
          borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            color: active ? DrimColors.inkPrimary : DrimColors.inkSecondary,
          ),
        ),
      ),
    );
  }
}

class _QrStyleCard extends StatelessWidget {
  final DrimQrStyle style;
  final bool equipped;
  final bool unlocked;
  final DrimL10n l10n;
  final Color accent;
  final VoidCallback onTap;

  const _QrStyleCard({
    required this.style,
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
          color: DrimColors.surface,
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
                      const ColoredBox(color: Color(0xFF131318)),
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
                fontSize: 13.5,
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
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: DrimTokens.microFast,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: DrimColors.surface,
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
          border: Border.all(
            color: equipped ? activeFinish.accent : DrimColors.hairline,
            width: equipped ? 1.6 : 0.8,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            DrimAvatar(
              label: meName,
              avatarBytes: avatarBytes,
              size: 62,
              onlineDotCutout: DrimColors.surface,
              finish: activeFinish,
              frame: frame,
            ),
            const SizedBox(height: 12),
            Text(
              frame.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13.5,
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

class _ThemeShopCard extends StatelessWidget {
  final DrimFinish finish;
  final bool equipped;
  final bool unlocked;
  final DrimL10n l10n;
  final VoidCallback onTap;

  const _ThemeShopCard({
    required this.finish,
    required this.equipped,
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
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: DrimColors.surface,
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
          border: Border.all(
            color: equipped ? finish.accent : DrimColors.hairline,
            width: equipped ? 1.6 : 0.8,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: DrimColors.surfaceRaised,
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
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
            Text(
              finish.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: DrimColors.inkPrimary,
              ),
            ),
            const SizedBox(height: 6),
            _ShopStatusChip(
              equipped: equipped,
              unlocked: unlocked,
              cost: finish.sparkCost,
              accent: finish.accent,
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
  final int cost;
  final Color accent;
  final DrimL10n l10n;

  const _ShopStatusChip({
    required this.equipped,
    required this.unlocked,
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
      label = cost == 0 ? l10n.sparkFree : l10n.sparkOwned;
      bg = DrimColors.surfaceRaised;
      fg = DrimColors.inkSecondary;
    } else {
      label = l10n.sparkUnlockFor(cost);
      bg = DrimColors.inkPrimary;
      fg = DrimColors.inkOnLight;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: fg,
          fontFeatures: DrimType.tabular,
        ),
      ),
    );
  }
}
