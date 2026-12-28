import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';

/// Curated matte OLED cosmetic finishes (Drim Spark Shop unlocks).
/// IDs ('volt', 'titanium', 'infrared', 'amber', 'violet', 'emerald') are preserved for SQLite migration.
enum DrimFinish {
  voltField(
    id: 'volt',
    label: 'Mono Volt',
    edition: 'Standard',
    sparkCost: 0,
    accent: Color(0xFFC8FF2E),
    accentInk: Color(0xFF0A0A0D),
    accentMuted: Color(0xFF1F2612),
    bubbleFill: Color(0xFFF5F5F7),
    bubbleInk: Color(0xFF0A0A0D),
    bubbleBorder: null,
  ),
  titaniumIce(
    id: 'titanium',
    label: 'Cobalt Air',
    edition: 'Night pack',
    sparkCost: 10,
    accent: Color(0xFF0A84FF),
    accentInk: Color(0xFFFFFFFF),
    accentMuted: Color(0xFF102033),
    bubbleFill: Color(0xFF0A84FF),
    bubbleInk: Color(0xFFFFFFFF),
    bubbleBorder: null,
  ),
  infraredPulse(
    id: 'infrared',
    label: 'Coral Stage',
    edition: 'Backstage',
    sparkCost: 15,
    accent: Color(0xFFFF5A47),
    accentInk: Color(0xFFFFFFFF),
    accentMuted: Color(0xFF2B1614),
    bubbleFill: Color(0xFFFF5A47),
    bubbleInk: Color(0xFFFFFFFF),
    bubbleBorder: null,
  ),
  amberFlare(
    id: 'amber',
    label: 'Amber Gold',
    edition: 'Festival',
    sparkCost: 15,
    accent: Color(0xFFF59E0B),
    accentInk: Color(0xFF0A0A0D),
    accentMuted: Color(0xFF2A1F0C),
    bubbleFill: Color(0xFFF59E0B),
    bubbleInk: Color(0xFF0A0A0D),
    bubbleBorder: null,
  ),
  cyberViolet(
    id: 'violet',
    label: 'Cyber Violet',
    edition: 'Spark edition',
    sparkCost: 20,
    accent: Color(0xFFA855F7),
    accentInk: Color(0xFFFFFFFF),
    accentMuted: Color(0xFF231433),
    bubbleFill: Color(0xFF8B5CF6),
    bubbleInk: Color(0xFFFFFFFF),
    bubbleBorder: null,
  ),
  emeraldMesh(
    id: 'emerald',
    label: 'Emerald Mesh',
    edition: 'Relay legend',
    sparkCost: 25,
    accent: Color(0xFF10B981),
    accentInk: Color(0xFF051A13),
    accentMuted: Color(0xFF0E2920),
    bubbleFill: Color(0xFF10B981),
    bubbleInk: Color(0xFF051A13),
    bubbleBorder: null,
  );

  final String id;
  final String label;
  final String edition;
  final int sparkCost;
  final Color accent;
  final Color accentInk;
  final Color accentMuted;
  final Color bubbleFill;
  final Color bubbleInk;
  final Color? bubbleBorder;

  String get shopKey => 'finish:$id';

  const DrimFinish({
    required this.id,
    required this.label,
    required this.edition,
    required this.sparkCost,
    required this.accent,
    required this.accentInk,
    required this.accentMuted,
    required this.bubbleFill,
    required this.bubbleInk,
    this.bubbleBorder,
  });

  static DrimFinish fromId(String? raw) {
    for (final f in DrimFinish.values) {
      if (f.id == raw) return f;
    }
    return DrimFinish.voltField;
  }
}

/// Premium QR Pass card styles unlocked in the Drim Spark Shop.
enum DrimQrStyle {
  obsidian(
    id: 'obsidian',
    label: 'Obsidian Matte',
    sparkCost: 0,
    assetPath: null,
    borderColor: Color(0x18FFFFFF),
    badgeTint: Color(0xFF9A9AA3),
  ),
  voltCircuit(
    id: 'volt_circuit',
    label: 'Volt Circuit',
    sparkCost: 10,
    assetPath: 'assets/shop/qr_volt_circuit.png',
    borderColor: Color(0x66C8FF2E),
    badgeTint: Color(0xFFC8FF2E),
  ),
  auroraPrism(
    id: 'aurora_prism',
    label: 'Aurora Prism',
    sparkCost: 15,
    assetPath: 'assets/shop/qr_aurora_prism.png',
    borderColor: Color(0x660A84FF),
    badgeTint: Color(0xFF38BDF8),
  ),
  crimsonCarbon(
    id: 'crimson_carbon',
    label: 'Crimson Carbon',
    sparkCost: 20,
    assetPath: 'assets/shop/qr_crimson_carbon.png',
    borderColor: Color(0x66FF5A47),
    badgeTint: Color(0xFFFF5A47),
  ),
  goldDeco(
    id: 'gold_deco',
    label: 'Gold Edition',
    sparkCost: 25,
    assetPath: null,
    borderColor: Color(0x88F59E0B),
    badgeTint: Color(0xFFFDE047),
  ),
  holoMatrix(
    id: 'holo_matrix',
    label: 'Holo Prism',
    sparkCost: 30,
    assetPath: 'assets/shop/qr_aurora_prism.png',
    borderColor: Color(0x88C8FF2E),
    badgeTint: Color(0xFFC8FF2E),
  );

  final String id;
  final String label;
  final int sparkCost;
  final String? assetPath;
  final Color borderColor;
  final Color badgeTint;

  String get shopKey => 'qr:$id';

  const DrimQrStyle({
    required this.id,
    required this.label,
    required this.sparkCost,
    required this.assetPath,
    required this.borderColor,
    required this.badgeTint,
  });

  static DrimQrStyle fromId(String? raw) {
    for (final s in DrimQrStyle.values) {
      if (s.id == raw) return s;
    }
    return DrimQrStyle.obsidian;
  }
}

/// Avatar frames & out-of-frame animated decorations (Discord Nitro / TikTok Live inspired).
enum DrimAvatarFrame {
  none(
    id: 'none',
    label: 'Clean',
    sparkCost: 0,
    isAnimated: false,
    colors: [],
  ),
  voltHalo(
    id: 'volt_halo',
    label: 'Volt Halo',
    sparkCost: 10,
    isAnimated: true,
    colors: [Color(0xFFC8FF2E), Color(0xFF34D399)],
  ),
  cobaltPulse(
    id: 'cobalt_pulse',
    label: 'Cobalt Pulse',
    sparkCost: 12,
    isAnimated: false,
    colors: [Color(0xFF38BDF8), Color(0xFF0A84FF)],
  ),
  infraredRing(
    id: 'infrared_ring',
    label: 'Infrared Ring',
    sparkCost: 15,
    isAnimated: false,
    colors: [Color(0xFFFF5A47), Color(0xFFF59E0B)],
  ),
  goldCrown(
    id: 'gold_crown',
    label: 'Gold Crown',
    sparkCost: 20,
    isAnimated: true,
    colors: [Color(0xFFFDE047), Color(0xFFF59E0B), Color(0xFFEA580C)],
  ),
  prismEdge(
    id: 'prism_edge',
    label: 'Prism Edge',
    sparkCost: 22,
    isAnimated: true,
    colors: [
      Color(0xFFC8FF2E),
      Color(0xFF0A84FF),
      Color(0xFFA855F7),
      Color(0xFFFF5A47),
    ],
  ),
  cyberHorns(
    id: 'cyber_horns',
    label: 'Cyber Horns',
    sparkCost: 25,
    isAnimated: true,
    colors: [Color(0xFFEC4899), Color(0xFFA855F7), Color(0xFF6366F1)],
  ),
  catEarsNeon(
    id: 'cat_ears_neon',
    label: 'Neon Ears',
    sparkCost: 25,
    isAnimated: true,
    colors: [Color(0xFF22D3EE), Color(0xFFC8FF2E)],
  ),
  angelHalo(
    id: 'angel_halo',
    label: 'Angel Halo',
    sparkCost: 30,
    isAnimated: true,
    colors: [Color(0xFFFEF08A), Color(0xFFFFFFFF), Color(0xFF93C5FD)],
  ),
  flameAura(
    id: 'flame_aura',
    label: 'Flame Aura',
    sparkCost: 30,
    isAnimated: true,
    colors: [Color(0xFFFF3B30), Color(0xFFFF9500), Color(0xFFFDE047)],
  ),
  orbitStars(
    id: 'orbit_stars',
    label: 'Star Orbit',
    sparkCost: 35,
    isAnimated: true,
    colors: [Color(0xFF818CF8), Color(0xFF38BDF8), Color(0xFFC084FC)],
  ),
  sakuraDrift(
    id: 'sakura_drift',
    label: 'Sakura Drift',
    sparkCost: 35,
    isAnimated: true,
    colors: [Color(0xFFF9A8D4), Color(0xFFF472B6), Color(0xFFFDE68A)],
  );

  final String id;
  final String label;
  final int sparkCost;
  final bool isAnimated;
  final List<Color> colors;

  String get shopKey => 'frame:$id';

  const DrimAvatarFrame({
    required this.id,
    required this.label,
    required this.sparkCost,
    required this.isAnimated,
    required this.colors,
  });

  static DrimAvatarFrame fromId(String? raw) {
    for (final f in DrimAvatarFrame.values) {
      if (f.id == raw) return f;
    }
    return DrimAvatarFrame.none;
  }
}

/// Decorative chat message bubble frames with patterns, animated shimmer, and
/// out-of-frame ornaments (TikTok / Discord style).
enum DrimBubbleStyle {
  matteClassic(
    id: 'classic',
    label: 'Matte Classic',
    sparkCost: 0,
    isAnimated: false,
    previewTint: Color(0xFFF5F5F7),
  ),
  neonOutline(
    id: 'neon_outline',
    label: 'Neon Outline',
    sparkCost: 10,
    isAnimated: false,
    previewTint: Color(0xFFC8FF2E),
  ),
  cyberCircuit(
    id: 'cyber_circuit',
    label: 'Cyber Circuit',
    sparkCost: 15,
    isAnimated: false,
    previewTint: Color(0xFF38BDF8),
  ),
  holoShimmer(
    id: 'holo_shimmer',
    label: 'Holo Shimmer',
    sparkCost: 18,
    isAnimated: true,
    previewTint: Color(0xFFA855F7),
  ),
  ribbonHeart(
    id: 'ribbon_heart',
    label: 'Ribbon Pop',
    sparkCost: 20,
    isAnimated: true,
    previewTint: Color(0xFFF472B6),
  ),
  catEarFrame(
    id: 'cat_ear_frame',
    label: 'Neko Bubble',
    sparkCost: 22,
    isAnimated: false,
    previewTint: Color(0xFF22D3EE),
  ),
  crownVip(
    id: 'crown_vip',
    label: 'Crown VIP',
    sparkCost: 25,
    isAnimated: true,
    previewTint: Color(0xFFFDE047),
  ),
  starlightCosmic(
    id: 'starlight_cosmic',
    label: 'Starlight',
    sparkCost: 30,
    isAnimated: true,
    previewTint: Color(0xFF818CF8),
  );

  final String id;
  final String label;
  final int sparkCost;
  final bool isAnimated;
  final Color previewTint;

  String get shopKey => 'bubble:$id';

  const DrimBubbleStyle({
    required this.id,
    required this.label,
    required this.sparkCost,
    required this.isAnimated,
    required this.previewTint,
  });

  static DrimBubbleStyle fromId(String? raw) {
    for (final s in DrimBubbleStyle.values) {
      if (s.id == raw) return s;
    }
    return DrimBubbleStyle.matteClassic;
  }
}

/// Matte OLED & Animated Chat Wallpapers unlocked in the Drim Spark Shop.
enum DrimChatWallpaper {
  pureOled(
    id: 'pure_oled',
    label: 'Pure OLED',
    sparkCost: 0,
    isAnimated: false,
    swatch: Color(0xFF0A0A0D),
  ),
  topoMesh(
    id: 'topo_mesh',
    label: 'Topo Contour',
    sparkCost: 10,
    isAnimated: false,
    swatch: Color(0xFF1F2B1A),
  ),
  starfieldDrift(
    id: 'starfield',
    label: 'Starfield',
    sparkCost: 15,
    isAnimated: true,
    swatch: Color(0xFF14182C),
  ),
  cyberGrid(
    id: 'cyber_grid',
    label: 'Cyber Grid',
    sparkCost: 15,
    isAnimated: false,
    swatch: Color(0xFF102230),
  ),
  auroraNight(
    id: 'aurora_night',
    label: 'Aurora Night',
    sparkCost: 20,
    isAnimated: true,
    swatch: Color(0xFF1A1433),
  ),
  neonRain(
    id: 'neon_rain',
    label: 'Neon Rain',
    sparkCost: 20,
    isAnimated: true,
    swatch: Color(0xFF0F2129),
  ),
  sakuraNight(
    id: 'sakura_night',
    label: 'Sakura Night',
    sparkCost: 25,
    isAnimated: true,
    swatch: Color(0xFF281320),
  ),
  hexMatrix(
    id: 'hex_matrix',
    label: 'Hex Matrix',
    sparkCost: 25,
    isAnimated: false,
    swatch: Color(0xFF142420),
  );

  final String id;
  final String label;
  final int sparkCost;
  final bool isAnimated;
  final Color swatch;

  String get shopKey => 'wall:$id';

  const DrimChatWallpaper({
    required this.id,
    required this.label,
    required this.sparkCost,
    required this.isAnimated,
    required this.swatch,
  });

  static DrimChatWallpaper fromId(String? raw) {
    for (final w in DrimChatWallpaper.values) {
      if (w.id == raw) return w;
    }
    return DrimChatWallpaper.pureOled;
  }
}

/// Clean Matte OLED neutral ramp + semantic colors. Zero ambient washes or glass glare.
class DrimColors {
  static const Color canvas = Color(0xFF000000);
  static const Color surface = Color(0xFF121216);
  static const Color surfaceRaised = Color(0xFF1A1A20);
  static const Color surfaceHover = Color(0xFF25252D);
  static const Color surfaceActive = Color(0xFF25252D);
  static const Color hairline = Color(0x12FFFFFF);
  static const Color hairlineSoft = Color(0x0AFFFFFF);

  static const Color inkPrimary = Color(0xFFF5F5F7);
  static const Color inkSecondary = Color(0xFF9A9AA3);
  static const Color inkMuted = Color(0xFF63636B);
  static const Color inkOnLight = Color(0xFF0A0A0D);

  static const Color signalLive = Color(0xFF34D399);
  static const Color warning = Color(0xFFF59E0B);
  static const Color danger = Color(0xFFFF453A);

  // Flat circular attachment badge colors (v3 Liquid Glass popover)
  static const Color badgePhoto = Color(0xFF0284C7);
  static const Color badgeCamera = Color(0xFF525566);
  static const Color badgeMeetup = Color(0xFF059669);
  static const Color badgeSos = Color(0xFFDC2626);
  static const Color sosLabel = Color(0xFFFF5A52);
}

/// Shared layout & motion tokens.
class DrimTokens {
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s20 = 20;
  static const double s24 = 24;
  static const double s32 = 32;

  static const double radiusControl = 14;
  static const double radiusCard = 20;
  static const double radiusPanel = 26;
  static const double radiusPill = 999;

  static const Curve curveOut = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Curve curveSpring = Cubic(0.20, 1.18, 0.34, 1.0);
  static const Duration microFast = Duration(milliseconds: 130);
  static const Duration stateTransition = Duration(milliseconds: 220);
  static const Duration radarSweep = Duration(milliseconds: 680);

  /// Adaptive horizontal gutter for iPhone vs iPad portrait/landscape.
  static double pageGutter(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    if (w >= 840) return 40;
    if (w >= 600) return 28;
    return 18;
  }
}

class DrimType {
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static const TextStyle display = TextStyle(
    fontSize: 31,
    height: 1.14,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.7,
    color: DrimColors.inkPrimary,
  );

  static const TextStyle largeTitle = TextStyle(
    fontSize: 28,
    height: 1.18,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
    color: DrimColors.inkPrimary,
  );

  static const TextStyle title = TextStyle(
    fontSize: 18,
    height: 1.25,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.3,
    color: DrimColors.inkPrimary,
  );

  static const TextStyle section = TextStyle(
    fontSize: 13,
    height: 1.35,
    fontWeight: FontWeight.w600,
    color: DrimColors.inkSecondary,
  );

  static const TextStyle body = TextStyle(
    fontSize: 15,
    height: 1.42,
    fontWeight: FontWeight.w400,
    color: DrimColors.inkPrimary,
  );

  static const TextStyle meta = TextStyle(
    fontSize: 12.5,
    height: 1.35,
    fontWeight: FontWeight.w400,
    color: DrimColors.inkMuted,
    fontFeatures: tabular,
  );

  static const TextStyle monoFigure = TextStyle(
    fontSize: 12,
    height: 1.3,
    fontWeight: FontWeight.w600,
    color: DrimColors.inkSecondary,
    fontFeatures: tabular,
  );
}

class DrimTheme {
  static ThemeData build(DrimFinish finish) {
    final scheme = ColorScheme.dark(
      primary: DrimColors.inkPrimary,
      onPrimary: DrimColors.inkOnLight,
      secondary: finish.accent,
      onSecondary: finish.accentInk,
      surface: DrimColors.surface,
      onSurface: DrimColors.inkPrimary,
      error: DrimColors.danger,
      onError: Colors.white,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: DrimColors.canvas,
      dividerColor: DrimColors.hairline,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      appBarTheme: const AppBarTheme(
        backgroundColor: DrimColors.canvas,
        foregroundColor: DrimColors.inkPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: DrimColors.surfaceRaised,
        contentTextStyle: const TextStyle(
          color: DrimColors.inkPrimary,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        behavior: SnackBarBehavior.floating,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => Colors.white,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? DrimColors.signalLive
              : DrimColors.surfaceHover,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: DrimColors.surface,
        hintStyle: const TextStyle(
          color: DrimColors.inkMuted,
          fontWeight: FontWeight.w400,
        ),
        errorStyle: const TextStyle(
          color: DrimColors.danger,
          fontSize: 12.5,
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
          borderSide: const BorderSide(color: Color(0x33FFFFFF), width: 1),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
          borderSide: const BorderSide(color: DrimColors.danger, width: 1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
          borderSide: const BorderSide(color: DrimColors.danger, width: 1.2),
        ),
      ),
    );
  }
}
