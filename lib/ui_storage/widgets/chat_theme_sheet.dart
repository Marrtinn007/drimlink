import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/drim_controller.dart';
import '../l10n/drim_l10n.dart';
import '../theme/drim_theme.dart';
import 'custom_photo_picker_sheet.dart';
import 'drim_chat_cosmetics.dart';
import 'drim_theme_atmosphere.dart';
import 'spark_confirm_dialog.dart';

/// Opens the per-chat customization bottom sheet (triggered by long-pressing
/// empty space inside any DM or Group chat).
Future<void> showChatThemeSheet(
  BuildContext context, {
  required DrimController controller,
  required String conversationId,
  required bool isGroup,
  required String chatTitle,
  int initialTab = 0,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => _ChatThemeSheetBody(
      controller: controller,
      conversationId: conversationId,
      isGroup: isGroup,
      chatTitle: chatTitle,
      initialTab: initialTab,
    ),
  );
}

class _ChatThemeSheetBody extends StatefulWidget {
  final DrimController controller;
  final String conversationId;
  final bool isGroup;
  final String chatTitle;
  final int initialTab;

  const _ChatThemeSheetBody({
    required this.controller,
    required this.conversationId,
    required this.isGroup,
    required this.chatTitle,
    this.initialTab = 0,
  });

  @override
  State<_ChatThemeSheetBody> createState() => _ChatThemeSheetBodyState();
}

class _ChatThemeSheetBodyState extends State<_ChatThemeSheetBody> {
  late int _tab;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 2);
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _applyItem({
    required bool alreadyUnlocked,
    required int cost,
    required Future<bool> Function() action,
    required String label,
    required DrimFinish finish,
    required DrimL10n l10n,
  }) async {
    if (!alreadyUnlocked && cost > 0) {
      if (widget.controller.sparkBalance < cost) {
        HapticFeedback.vibrate();
        _toast(l10n.sparkInsufficientToast);
        return;
      }
      final confirmed = await showSparkUnlockConfirmDialog(
        context,
        itemLabel: label,
        cost: cost,
        currentBalance: widget.controller.sparkBalance,
        finish: finish,
        l10n: l10n,
      );
      if (!confirmed || !mounted) return;
    }
    final ok = await action();
    if (!ok) {
      HapticFeedback.vibrate();
      _toast(l10n.sparkInsufficientToast);
      return;
    }
    HapticFeedback.mediumImpact();
    if (!alreadyUnlocked) {
      _toast(l10n.sparkUnlockedToast(label));
    }
  }

  Future<void> _pickAlbumWallpaper(DrimL10n l10n, DrimFinish finish) async {
    final bytes = await CustomPhotoPickerSheet.pickSingle(
      context,
      platform: widget.controller.nativePlatform,
      finish: finish,
      title: l10n.isThai ? 'เลือกรูปพื้นหลังแชทนี้' : 'Pick photo for this chat',
      maxDimension: 1080,
      quality: 70,
    );
    if (bytes == null || bytes.isEmpty) return;
    HapticFeedback.mediumImpact();
    await widget.controller.setChatCustomWallpaperBytes(
      conversationId: widget.conversationId,
      isGroup: widget.isGroup,
      bytes: bytes,
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height * 0.74;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final l10n = DrimL10n.of(context);
        final appearance = widget.controller.appearanceForChat(
          widget.conversationId,
          isGroup: widget.isGroup,
        );
        final chatFinish = appearance.finish;

        final tabs = [
          l10n.isThai ? 'ธีมแชท' : 'Theme',
          l10n.isThai ? 'พื้นหลัง' : 'Wallpaper',
          l10n.isThai ? 'กรอบข้อความ' : 'Bubble',
        ];

        return Container(
          constraints: BoxConstraints(maxHeight: maxH),
          decoration: BoxDecoration(
            color: const Color(0xFF101014),
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(28),
            ),
            border: Border(
              top: BorderSide(color: Colors.white.withAlpha(22), width: 0.8),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(42),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.isThai ? 'ตกแต่งห้องแชทนี้' : 'Customize this chat',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                              color: DrimColors.inkPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _tab == 2
                                ? (l10n.isThai
                                    ? 'กรอบข้อความของคุณ คนอื่นใช้ของตัวเอง'
                                    : 'Your bubble. Others keep their own')
                                : (l10n.isThai
                                    ? 'ทุกคนในห้องนี้เห็นเหมือนกัน'
                                    : 'Everyone in this chat sees this'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: DrimColors.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: DrimColors.surfaceRaised,
                        borderRadius:
                            BorderRadius.circular(DrimTokens.radiusPill),
                        border:
                            Border.all(color: chatFinish.accent.withAlpha(72)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.bolt_rounded,
                            size: 14,
                            color: chatFinish.accent,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '${widget.controller.sparkBalance}',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: DrimColors.inkPrimary,
                              fontFeatures: DrimType.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: DrimColors.surface,
                    borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
                    border: Border.all(
                      color: Colors.white.withAlpha(14),
                      width: 0.7,
                    ),
                  ),
                  child: Row(
                    children: [
                      for (var i = 0; i < tabs.length; i++)
                        Expanded(
                          child: GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _tab = i);
                            },
                            child: AnimatedContainer(
                              duration: DrimTokens.microFast,
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _tab == i
                                    ? DrimColors.inkPrimary
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(
                                  DrimTokens.radiusPill,
                                ),
                              ),
                              child: Text(
                                tabs[i],
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: _tab == i
                                      ? DrimColors.inkOnLight
                                      : DrimColors.inkSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(18, 0, 18, bottomPad + 20),
                  child: switch (_tab) {
                    0 => _buildThemesGrid(appearance, l10n),
                    1 => _buildWallpapersTab(appearance, l10n),
                    _ => _buildBubblesTab(appearance, l10n),
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildThemesGrid(ChatAppearance appearance, DrimL10n l10n) {
    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 2,
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 0.94,
      children: [
        for (final theme in DrimFinish.values)
          _SheetThemeTile(
            finish: theme,
            equipped: appearance.finish == theme,
            unlocked: theme.sparkCost == 0 ||
                widget.controller.isShopItemUnlocked(theme.shopKey),
            reduceMotion: widget.controller.reduceMotion,
            l10n: l10n,
            onTap: () => _applyItem(
              alreadyUnlocked: theme.sparkCost == 0 ||
                  widget.controller.isShopItemUnlocked(theme.shopKey),
              cost: theme.sparkCost,
              action: () => widget.controller.unlockOrEquipChatFinish(
                conversationId: widget.conversationId,
                isGroup: widget.isGroup,
                finish: theme,
              ),
              label: theme.label,
              finish: appearance.finish,
              l10n: l10n,
            ),
          ),
      ],
    );
  }

  Widget _buildWallpapersTab(ChatAppearance appearance, DrimL10n l10n) {
    final hasCustom = appearance.customWallpaperPath != null &&
        appearance.customWallpaperPath!.isNotEmpty;
    final accent = appearance.finish.accent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Compact Blur + Album + Brightness controls for THIS chat
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: DrimColors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withAlpha(14), width: 0.8),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      widget.controller.setChatWallpaperBlur(
                        conversationId: widget.conversationId,
                        isGroup: widget.isGroup,
                        enabled: !appearance.wallpaperBlur,
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: appearance.wallpaperBlur
                            ? accent.withAlpha(34)
                            : DrimColors.surfaceRaised,
                        borderRadius:
                            BorderRadius.circular(DrimTokens.radiusPill),
                        border: Border.all(
                          color: appearance.wallpaperBlur
                              ? accent
                              : DrimColors.hairline,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.blur_on_rounded,
                            size: 14,
                            color: appearance.wallpaperBlur
                                ? accent
                                : DrimColors.inkSecondary,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            l10n.isThai ? 'เบลอ' : 'Blur',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: appearance.wallpaperBlur
                                  ? accent
                                  : DrimColors.inkPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () => _pickAlbumWallpaper(l10n, appearance.finish),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: hasCustom
                            ? accent.withAlpha(34)
                            : DrimColors.surfaceRaised,
                        borderRadius:
                            BorderRadius.circular(DrimTokens.radiusPill),
                        border: Border.all(
                          color: hasCustom ? accent : DrimColors.hairline,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.photo_library_outlined,
                            size: 14,
                            color: hasCustom ? accent : DrimColors.inkSecondary,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            l10n.isThai ? 'รูปจากเครื่อง' : 'Album',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: hasCustom
                                  ? accent
                                  : DrimColors.inkPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${((1.0 - appearance.wallpaperDim) * 100).round()}%',
                    style: const TextStyle(
                      fontSize: 12,
                      color: DrimColors.inkSecondary,
                      fontFeatures: DrimType.tabular,
                    ),
                  ),
                ],
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 7),
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 14),
                  activeTrackColor: accent,
                  inactiveTrackColor: Colors.white.withAlpha(24),
                  thumbColor: DrimColors.inkPrimary,
                ),
                child: Slider(
                  value: (1.0 - appearance.wallpaperDim).clamp(0.3, 1.0),
                  min: 0.3,
                  max: 1.0,
                  onChanged: (v) {
                    widget.controller.setChatWallpaperDim(
                      conversationId: widget.conversationId,
                      isGroup: widget.isGroup,
                      dim: 1.0 - v,
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 2,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 0.84,
          children: [
            for (final wall in DrimChatWallpaper.values)
              _SheetWallpaperTile(
                wallpaper: wall,
                finish: appearance.finish,
                equipped: !hasCustom && appearance.wallpaper == wall,
                unlocked: wall.sparkCost == 0 ||
                    widget.controller.isShopItemUnlocked(wall.shopKey),
                reduceMotion: widget.controller.reduceMotion,
                l10n: l10n,
                onTap: () => _applyItem(
                  alreadyUnlocked: wall.sparkCost == 0 ||
                      widget.controller.isShopItemUnlocked(wall.shopKey),
                  cost: wall.sparkCost,
                  action: () => widget.controller.unlockOrEquipChatWallpaper(
                    conversationId: widget.conversationId,
                    isGroup: widget.isGroup,
                    wall: wall,
                  ),
                  label: wall.label,
                  finish: appearance.finish,
                  l10n: l10n,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildBubblesTab(ChatAppearance appearance, DrimL10n l10n) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10, left: 2),
          child: Text(
            l10n.isThai
                ? 'มีผลเฉพาะข้อความใหม่ที่ส่งหลังจากนี้ ข้อความเก่าจะคงลายเดิมไว้ (ส่งแค่รหัสลาย ~14 ไบต์ ไม่ส่งภาพ)'
                : 'Applies to new messages only — earlier bubbles stay as sent (~14B ID, zero image data)',
            style: const TextStyle(
              fontSize: 12,
              color: DrimColors.inkMuted,
            ),
          ),
        ),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 2,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 0.96,
          children: [
            for (final style in DrimBubbleStyle.values)
              _SheetBubbleTile(
                style: style,
                finish: appearance.finish,
                equipped: appearance.bubbleStyle == style,
                unlocked: style.sparkCost == 0 ||
                    widget.controller.isShopItemUnlocked(style.shopKey),
                reduceMotion: widget.controller.reduceMotion,
                l10n: l10n,
                onTap: () => _applyItem(
                  alreadyUnlocked: style.sparkCost == 0 ||
                      widget.controller.isShopItemUnlocked(style.shopKey),
                  cost: style.sparkCost,
                  action: () => widget.controller.unlockOrEquipChatBubble(
                    conversationId: widget.conversationId,
                    isGroup: widget.isGroup,
                    style: style,
                  ),
                  label: style.label,
                  finish: appearance.finish,
                  l10n: l10n,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _SheetThemeTile extends StatelessWidget {
  final DrimFinish finish;
  final bool equipped;
  final bool unlocked;
  final bool reduceMotion;
  final DrimL10n l10n;
  final VoidCallback onTap;

  const _SheetThemeTile({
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
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: finish.surfaceColor,
          borderRadius: BorderRadius.circular(18),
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
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    DrimThemeAtmosphere(
                      finish: finish,
                      reduceMotion: reduceMotion,
                      compact: true,
                      intensity: 1.15,
                    ),
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              width: 54,
                              height: 12,
                              decoration: BoxDecoration(
                                color: finish.surfaceRaisedColor.withAlpha(235),
                                borderRadius: BorderRadius.circular(7),
                              ),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Container(
                              width: 66,
                              height: 12,
                              decoration: BoxDecoration(
                                color: finish.bubbleFill,
                                borderRadius: BorderRadius.circular(7),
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
            const SizedBox(height: 8),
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
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    finish.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                ),
                if (equipped)
                  Icon(Icons.check_circle_rounded, size: 15, color: finish.accent)
                else if (!unlocked)
                  Text(
                    '${finish.sparkCost}⚡',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: DrimColors.inkSecondary,
                      fontFeatures: DrimType.tabular,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetWallpaperTile extends StatelessWidget {
  final DrimChatWallpaper wallpaper;
  final DrimFinish finish;
  final bool equipped;
  final bool unlocked;
  final bool reduceMotion;
  final DrimL10n l10n;
  final VoidCallback onTap;

  const _SheetWallpaperTile({
    required this.wallpaper,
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
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: DrimColors.surface,
          borderRadius: BorderRadius.circular(18),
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
                borderRadius: BorderRadius.circular(12),
                child: DrimChatWallpaperBackdrop(
                  wallpaper: wallpaper,
                  accent: finish.accent,
                  reduceMotion: reduceMotion,
                  compact: true,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    wallpaper.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                ),
                if (equipped)
                  Icon(Icons.check_circle_rounded, size: 15, color: finish.accent)
                else if (!unlocked)
                  Text(
                    '${wallpaper.sparkCost}⚡',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: DrimColors.inkSecondary,
                      fontFeatures: DrimType.tabular,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetBubbleTile extends StatelessWidget {
  final DrimBubbleStyle style;
  final DrimFinish finish;
  final bool equipped;
  final bool unlocked;
  final bool reduceMotion;
  final DrimL10n l10n;
  final VoidCallback onTap;

  const _SheetBubbleTile({
    required this.style,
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
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: DrimColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: equipped ? finish.accent : DrimColors.hairline,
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
                finish: finish,
                borderRadius: BorderRadius.circular(18),
                maxWidth: 140,
                reduceMotion: reduceMotion,
                builder: (c) => Text(
                  l10n.finishPreviewOutgoing,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: c,
                  ),
                ),
              ),
            ),
            const Spacer(),
            Row(
              children: [
                Expanded(
                  child: Text(
                    style.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                ),
                if (equipped)
                  Icon(Icons.check_circle_rounded, size: 15, color: finish.accent)
                else if (!unlocked)
                  Text(
                    '${style.sparkCost}⚡',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: DrimColors.inkSecondary,
                      fontFeatures: DrimType.tabular,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
