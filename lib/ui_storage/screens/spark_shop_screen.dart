import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/drim_controller.dart';
import '../l10n/drim_l10n.dart';
import '../theme/drim_theme.dart';
import '../widgets/custom_photo_picker_sheet.dart';
import '../widgets/drim_chat_cosmetics.dart';
import '../widgets/drim_primitives.dart';
import '../widgets/drim_theme_atmosphere.dart';

/// Matte OLED Drim Spark Shop where users spend earned offline relay Spark to
/// unlock and equip:
/// 0 = 3D Artisan Avatar Frames (12)
/// 1 = Original Unified One-Piece 9-Slice Chat Bubbles (9) + Live Preview Stage
/// 2 = Illustrated OLED & Animated Chat Wallpapers (8) + Blur/Dim/Album Photo Stage
/// 3 = Luxury QR Pass Cards (6)
/// 4 = 10 Full Living App Themes (incl. Winter Snow & New Year Eve)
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

  Future<void> _tapItem({
    required bool alreadyUnlocked,
    required Future<bool> Function() action,
    required String label,
    required DrimL10n l10n,
  }) async {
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

  Future<void> _pickAlbumWallpaper(DrimL10n l10n, DrimFinish finish) async {
    final bytes = await CustomPhotoPickerSheet.pickSingle(
      context,
      platform: controller.nativePlatform,
      finish: finish,
      title: l10n.isThai ? 'เลือกรูปพื้นหลังแชท' : 'Choose chat wallpaper',
      maxDimension: 1440,
      quality: 86,
    );
    if (bytes == null || bytes.isEmpty) return;
    HapticFeedback.mediumImpact();
    await controller.setCustomWallpaperBytes(bytes);
    if (mounted) {
      _showToast(
        l10n.isThai
            ? 'ตั้งรูปพื้นหลังแชทจากอัลบั้มแล้ว'
            : 'Album wallpaper applied',
      );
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

        final tabs = [
          l10n.sparkShopTabFrames,
          l10n.sparkShopTabBubbles,
          l10n.sparkShopTabWallpapers,
          l10n.sparkShopTabQr,
          l10n.sparkShopTabThemes,
        ];

        return Scaffold(
          backgroundColor: finish.canvasColor,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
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
          extendBodyBehindAppBar: false,
          body: Stack(
            children: [
              Positioned.fill(
                child: DrimThemeAtmosphere(
                  finish: finish,
                  reduceMotion: controller.reduceMotion,
                  intensity: 0.85,
                ),
              ),
              SafeArea(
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
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: 8),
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
                                    horizontal: 16,
                                    vertical: 9,
                                  ),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: active
                                        ? DrimColors.inkPrimary
                                        : finish.surfaceColor.withAlpha(220),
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
                          padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 10),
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
                              0 => _buildFramesGrid(l10n, finish),
                              1 => _buildBubblesSection(l10n, finish),
                              2 => _buildWallpapersSection(l10n, finish),
                              3 => _buildQrGrid(l10n, finish),
                              _ => _buildThemesGrid(l10n, finish),
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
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
            onTap: () => _tapItem(
              alreadyUnlocked: frame.sparkCost == 0 ||
                  controller.isShopItemUnlocked(frame.shopKey),
              action: () => controller.unlockOrEquipAvatarFrame(frame),
              label: frame.label,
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
        // Live unified one-piece bubble preview stage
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
                      fontSize: 11.5,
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
                        ? 'เปลี่ยนกรอบข้อความเป็นชิ้นเดียวเนียนๆ แบบนี้เลย ✨'
                        : 'One-piece sculpted bubble that stretches cleanly!',
                    style: TextStyle(
                      fontSize: 13.5,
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
                onTap: () => _tapItem(
                  alreadyUnlocked: style.sparkCost == 0 ||
                      controller.isShopItemUnlocked(style.shopKey),
                  action: () => controller.unlockOrEquipBubbleStyle(style),
                  label: style.label,
                  l10n: l10n,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildWallpapersSection(DrimL10n l10n, DrimFinish activeFinish) {
    final activeWall = controller.activeWallpaper;
    final hasCustom = controller.customWallpaperPath != null &&
        controller.customWallpaperPath!.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Live Wallpaper Preview Stage with Blur + Dimmer + Album Photo (offline)
        Container(
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(
            color: activeFinish.surfaceColor.withAlpha(230),
            borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
            border: Border.all(
              color: activeFinish.accent.withAlpha(60),
              width: 0.9,
            ),
          ),
          child: Column(
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(DrimTokens.radiusCard - 1),
                ),
                child: SizedBox(
                  height: 174,
                  width: double.infinity,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      DrimChatWallpaperBackdrop(
                        wallpaper: activeWall,
                        accent: activeFinish.accent,
                        reduceMotion: controller.reduceMotion,
                        compact: true,
                        blurEnabled: controller.wallpaperBlur,
                        dimLevel: controller.wallpaperDim,
                        customImagePath: controller.customWallpaperPath,
                      ),
                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF1F1F26).withAlpha(235),
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Text(
                                  l10n.isThai
                                      ? 'พื้นหลังใหม่สวยมาก!'
                                      : 'Love this chat backdrop!',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: DrimColors.inkPrimary,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerRight,
                              child: DrimBubbleDecorator(
                                style: controller.activeBubbleStyle,
                                finish: activeFinish,
                                borderRadius: BorderRadius.circular(18),
                                maxWidth: 220,
                                reduceMotion: controller.reduceMotion,
                                builder: (c) => Text(
                                  l10n.isThai
                                      ? 'ปรับเบลอหรือเลือกรูปเองก็ได้'
                                      : 'Blur, dim, or pick Album photo',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: c,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Column(
                  children: [
                    Row(
                      children: [
                        // Blur toggle pill
                        GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            controller
                                .setWallpaperBlur(!controller.wallpaperBlur);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: controller.wallpaperBlur
                                  ? activeFinish.accent.withAlpha(36)
                                  : activeFinish.surfaceRaisedColor,
                              borderRadius: BorderRadius.circular(
                                DrimTokens.radiusPill,
                              ),
                              border: Border.all(
                                color: controller.wallpaperBlur
                                    ? activeFinish.accent
                                    : DrimColors.hairline,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.blur_on_rounded,
                                  size: 15,
                                  color: controller.wallpaperBlur
                                      ? activeFinish.accent
                                      : DrimColors.inkSecondary,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  l10n.isThai ? 'เบลอ' : 'Blur',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: controller.wallpaperBlur
                                        ? activeFinish.accent
                                        : DrimColors.inkPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        // Album custom wallpaper button
                        GestureDetector(
                          onTap: () => _pickAlbumWallpaper(l10n, activeFinish),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: hasCustom
                                  ? activeFinish.accent.withAlpha(36)
                                  : activeFinish.surfaceRaisedColor,
                              borderRadius: BorderRadius.circular(
                                DrimTokens.radiusPill,
                              ),
                              border: Border.all(
                                color: hasCustom
                                    ? activeFinish.accent
                                    : DrimColors.hairline,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.photo_library_outlined,
                                  size: 14,
                                  color: hasCustom
                                      ? activeFinish.accent
                                      : DrimColors.inkSecondary,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  l10n.isThai ? 'รูปจากเครื่อง' : 'Album',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: hasCustom
                                        ? activeFinish.accent
                                        : DrimColors.inkPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Spacer(),
                        Icon(
                          Icons.brightness_6_outlined,
                          size: 15,
                          color: DrimColors.inkMuted,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${((1.0 - controller.wallpaperDim) * 100).round()}%',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: DrimColors.inkSecondary,
                            fontFeatures: DrimType.tabular,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 7,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 14,
                        ),
                        activeTrackColor: activeFinish.accent,
                        inactiveTrackColor: Colors.white.withAlpha(24),
                        thumbColor: DrimColors.inkPrimary,
                      ),
                      child: Slider(
                        value: (1.0 - controller.wallpaperDim).clamp(0.3, 1.0),
                        min: 0.3,
                        max: 1.0,
                        onChanged: (brightness) {
                          controller.setWallpaperDim(1.0 - brightness);
                        },
                      ),
                    ),
                  ],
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
          childAspectRatio: 0.78,
          children: [
            for (final wall in DrimChatWallpaper.values)
              _WallpaperCard(
                wallpaper: wall,
                activeFinish: activeFinish,
                equipped: !hasCustom && activeWall == wall,
                unlocked: wall.sparkCost == 0 ||
                    controller.isShopItemUnlocked(wall.shopKey),
                reduceMotion: controller.reduceMotion,
                l10n: l10n,
                onTap: () => _tapItem(
                  alreadyUnlocked: wall.sparkCost == 0 ||
                      controller.isShopItemUnlocked(wall.shopKey),
                  action: () => controller.unlockOrEquipWallpaper(wall),
                  label: wall.label,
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
            onTap: () => _tapItem(
              alreadyUnlocked: style.sparkCost == 0 ||
                  controller.isShopItemUnlocked(style.shopKey),
              action: () => controller.unlockOrEquipQrStyle(style),
              label: style.label,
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
      childAspectRatio: 0.86,
      children: [
        for (final theme in DrimFinish.values)
          _ThemeShopCard(
            finish: theme,
            equipped: activeFinish == theme,
            unlocked: theme.sparkCost == 0 ||
                controller.isShopItemUnlocked(theme.shopKey),
            reduceMotion: controller.reduceMotion,
            l10n: l10n,
            onTap: () => _tapItem(
              alreadyUnlocked: theme.sparkCost == 0 ||
                  controller.isShopItemUnlocked(theme.shopKey),
              action: () => controller.unlockOrEquipFinish(theme),
              label: theme.label,
              l10n: l10n,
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
          fontSize: 9.5,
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
                    fontSize: 11.5,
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
                fontSize: 13.5,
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

class _WallpaperCard extends StatelessWidget {
  final DrimChatWallpaper wallpaper;
  final DrimFinish activeFinish;
  final bool equipped;
  final bool unlocked;
  final bool reduceMotion;
  final DrimL10n l10n;
  final VoidCallback onTap;

  const _WallpaperCard({
    required this.wallpaper,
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
        padding: const EdgeInsets.all(11),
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
                                color: const Color(0xFF23232C).withAlpha(225),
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
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: DrimColors.inkPrimary,
              ),
            ),
            const SizedBox(height: 6),
            _ShopStatusChip(
              equipped: equipped,
              unlocked: unlocked,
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
                          color: const Color(0xFF131318),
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

class _ThemeShopCard extends StatelessWidget {
  final DrimFinish finish;
  final bool equipped;
  final bool unlocked;
  final bool reduceMotion;
  final DrimL10n l10n;
  final VoidCallback onTap;

  const _ThemeShopCard({
    required this.finish,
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
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: finish.surfaceColor.withAlpha(235),
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
          border: Border.all(
            color: equipped ? finish.accent : DrimColors.hairline,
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
                    // Live mini theme atmosphere (Snowfall, Fireworks, Sakura, Aurora, etc.)
                    DrimThemeAtmosphere(
                      finish: finish,
                      reduceMotion: reduceMotion,
                      compact: true,
                      intensity: 1.15,
                    ),
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: finish.accent,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  finish.edition,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: finish.accent.withAlpha(220),
                                  ),
                                ),
                              ),
                              if (finish.isAnimated)
                                _AnimatedBadge(
                                  label: l10n.sparkAnimatedTag,
                                  accent: finish.accent,
                                ),
                            ],
                          ),
                          const Spacer(),
                          Container(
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
                                fontSize: 9.5,
                                color: DrimColors.inkPrimary,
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
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w600,
                                  color: finish.bubbleInk,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 9),
            Text(
              finish.label,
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
