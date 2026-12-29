import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';

/// Ambient animated atmosphere & UI corner decoration style driven by each Living App Theme.
enum DrimAtmosphereKind {
  horizonGlow,
  starlight,
  snowfall,
  newYearFireworks,
  sakuraPetals,
  auroraWaves,
  risingEmbers,
  cyberRain,
  goldDust,
  forestFireflies,
}

/// 10 Full Living App Themes unlocked in the Drim Spark Shop.
/// Each theme transforms the entire app's canvas tint, surface cards, primary/secondary accents,
/// chat bubbles, corner ornaments, and subtle animated background atmosphere.
/// Legacy IDs ('volt', 'titanium', 'infrared', 'amber', 'violet', 'emerald') are preserved for SQLite compatibility.
enum DrimFinish {
  voltField(
    id: 'volt',
    label: 'Mono Volt',
    edition: 'Signature',
    sparkCost: 0,
    isAnimated: false,
    accent: Color(0xFFC8FF2E),
    secondaryAccent: Color(0xFF34D399),
    accentInk: Color(0xFF0A0A0D),
    accentMuted: Color(0xFF1F2612),
    canvasColor: Color(0xFF000000),
    surfaceColor: Color(0xFF121216),
    surfaceRaisedColor: Color(0xFF1A1A20),
    bubbleFill: Color(0xFFF5F5F7),
    bubbleInk: Color(0xFF0A0A0D),
    atmosphere: DrimAtmosphereKind.horizonGlow,
  ),
  titaniumIce(
    id: 'titanium',
    label: 'Cobalt Air',
    edition: 'Night sky',
    sparkCost: 0,
    isAnimated: true,
    accent: Color(0xFF38BDF8),
    secondaryAccent: Color(0xFF0A84FF),
    accentInk: Color(0xFF06131F),
    accentMuted: Color(0xFF102033),
    canvasColor: Color(0xFF02060C),
    surfaceColor: Color(0xFF0F1622),
    surfaceRaisedColor: Color(0xFF162133),
    bubbleFill: Color(0xFF0A84FF),
    bubbleInk: Color(0xFFFFFFFF),
    atmosphere: DrimAtmosphereKind.starlight,
  ),
  winterSnow(
    id: 'winter_snow',
    label: 'Winter Snow',
    edition: 'Snowfall',
    sparkCost: 15,
    isAnimated: true,
    accent: Color(0xFF93E2FF),
    secondaryAccent: Color(0xFFE0F2FE),
    accentInk: Color(0xFF061522),
    accentMuted: Color(0xFF102538),
    canvasColor: Color(0xFF030711),
    surfaceColor: Color(0xFF0D1626),
    surfaceRaisedColor: Color(0xFF152238),
    bubbleFill: Color(0xFF1D4E7A),
    bubbleInk: Color(0xFFF0F9FF),
    atmosphere: DrimAtmosphereKind.snowfall,
  ),
  newYearEve(
    id: 'new_year',
    label: 'New Year Eve',
    edition: 'Fireworks',
    sparkCost: 18,
    isAnimated: true,
    accent: Color(0xFFFCD34D),
    secondaryAccent: Color(0xFFF472B6),
    accentInk: Color(0xFF140D04),
    accentMuted: Color(0xFF2B200B),
    canvasColor: Color(0xFF07050C),
    surfaceColor: Color(0xFF161120),
    surfaceRaisedColor: Color(0xFF21192E),
    bubbleFill: Color(0xFFD97706),
    bubbleInk: Color(0xFFFFFFFF),
    atmosphere: DrimAtmosphereKind.newYearFireworks,
  ),
  sakuraMidnight(
    id: 'sakura_night',
    label: 'Sakura Moon',
    edition: 'Blossom',
    sparkCost: 18,
    isAnimated: true,
    accent: Color(0xFFF9A8D4),
    secondaryAccent: Color(0xFFFDA4AF),
    accentInk: Color(0xFF1B0A13),
    accentMuted: Color(0xFF2B1422),
    canvasColor: Color(0xFF0A050A),
    surfaceColor: Color(0xFF191019),
    surfaceRaisedColor: Color(0xFF241724),
    bubbleFill: Color(0xFFBE185D),
    bubbleInk: Color(0xFFFFF1F2),
    atmosphere: DrimAtmosphereKind.sakuraPetals,
  ),
  auroraBorealis(
    id: 'aurora_borealis',
    label: 'Aurora Sky',
    edition: 'Northern',
    sparkCost: 20,
    isAnimated: true,
    accent: Color(0xFF34D399),
    secondaryAccent: Color(0xFFA78BFA),
    accentInk: Color(0xFF041A13),
    accentMuted: Color(0xFF0E2924),
    canvasColor: Color(0xFF03090E),
    surfaceColor: Color(0xFF0D171F),
    surfaceRaisedColor: Color(0xFF152430),
    bubbleFill: Color(0xFF0D9488),
    bubbleInk: Color(0xFFFFFFFF),
    atmosphere: DrimAtmosphereKind.auroraWaves,
  ),
  infraredPulse(
    id: 'infrared',
    label: 'Crimson Eclipse',
    edition: 'Solar',
    sparkCost: 15,
    isAnimated: true,
    accent: Color(0xFFFF5A47),
    secondaryAccent: Color(0xFFF59E0B),
    accentInk: Color(0xFFFFFFFF),
    accentMuted: Color(0xFF2B1614),
    canvasColor: Color(0xFF090405),
    surfaceColor: Color(0xFF190F11),
    surfaceRaisedColor: Color(0xFF241619),
    bubbleFill: Color(0xFFDC2626),
    bubbleInk: Color(0xFFFFFFFF),
    atmosphere: DrimAtmosphereKind.risingEmbers,
  ),
  cyberViolet(
    id: 'violet',
    label: 'Cyber Tokyo',
    edition: 'Neon Rain',
    sparkCost: 20,
    isAnimated: true,
    accent: Color(0xFFC084FC),
    secondaryAccent: Color(0xFF22D3EE),
    accentInk: Color(0xFF12081F),
    accentMuted: Color(0xFF231433),
    canvasColor: Color(0xFF060510),
    surfaceColor: Color(0xFF141124),
    surfaceRaisedColor: Color(0xFF1D1833),
    bubbleFill: Color(0xFF7C3AED),
    bubbleInk: Color(0xFFFFFFFF),
    atmosphere: DrimAtmosphereKind.cyberRain,
  ),
  amberFlare(
    id: 'amber',
    label: 'Royal Obsidian',
    edition: 'Gold Dust',
    sparkCost: 15,
    isAnimated: true,
    accent: Color(0xFFF59E0B),
    secondaryAccent: Color(0xFFFDE68A),
    accentInk: Color(0xFF0A0A0D),
    accentMuted: Color(0xFF2A1F0C),
    canvasColor: Color(0xFF090704),
    surfaceColor: Color(0xFF18140D),
    surfaceRaisedColor: Color(0xFF231D13),
    bubbleFill: Color(0xFFB45309),
    bubbleInk: Color(0xFFFFFBEB),
    atmosphere: DrimAtmosphereKind.goldDust,
  ),
  emeraldMesh(
    id: 'emerald',
    label: 'Mystic Forest',
    edition: 'Fireflies',
    sparkCost: 22,
    isAnimated: true,
    accent: Color(0xFF34D399),
    secondaryAccent: Color(0xFFFDE047),
    accentInk: Color(0xFF051A13),
    accentMuted: Color(0xFF0E2920),
    canvasColor: Color(0xFF030A07),
    surfaceColor: Color(0xFF0D1A14),
    surfaceRaisedColor: Color(0xFF14261E),
    bubbleFill: Color(0xFF059669),
    bubbleInk: Color(0xFFFFFFFF),
    atmosphere: DrimAtmosphereKind.forestFireflies,
  );

  final String id;
  final String label;
  final String edition;
  final int sparkCost;
  final bool isAnimated;
  final Color accent;
  final Color secondaryAccent;
  final Color accentInk;
  final Color accentMuted;
  final Color canvasColor;
  final Color surfaceColor;
  final Color surfaceRaisedColor;
  final Color bubbleFill;
  final Color bubbleInk;
  final DrimAtmosphereKind atmosphere;

  String get shopKey => 'finish:$id';

  const DrimFinish({
    required this.id,
    required this.label,
    required this.edition,
    required this.sparkCost,
    required this.isAnimated,
    required this.accent,
    required this.secondaryAccent,
    required this.accentInk,
    required this.accentMuted,
    required this.canvasColor,
    required this.surfaceColor,
    required this.surfaceRaisedColor,
    required this.bubbleFill,
    required this.bubbleInk,
    required this.atmosphere,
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
  winterQr(
    id: 'gold_deco',
    label: 'Winter Frost',
    sparkCost: 22,
    assetPath: 'assets/shop/wallpapers/wall_winter_snow.jpg',
    borderColor: Color(0x8893E2FF),
    badgeTint: Color(0xFF93E2FF),
  ),
  newYearQr(
    id: 'holo_matrix',
    label: 'New Year Gold',
    sparkCost: 25,
    assetPath: 'assets/shop/wallpapers/wall_newyear_fireworks.jpg',
    borderColor: Color(0x88FCD34D),
    badgeTint: Color(0xFFFCD34D),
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

/// High-craft 3D Avatar Decoration Frames (real transparent PNG artworks + animated sparkle/glow VFX).
enum DrimAvatarFrame {
  none(
    id: 'none',
    label: 'Clean',
    sparkCost: 0,
    isAnimated: false,
    assetPath: null,
    artScale: 1.0,
    colors: [],
  ),
  goldCrown(
    id: 'gold_crown',
    label: 'Crown King',
    sparkCost: 20,
    isAnimated: true,
    assetPath: 'assets/shop/frames/frame_royal_crown.png',
    artScale: 1.72,
    colors: [Color(0xFFFDE047), Color(0xFFF59E0B), Color(0xFFEA580C)],
  ),
  catEarsNeon(
    id: 'cat_ears_neon',
    label: 'Kawaii Neko',
    sparkCost: 22,
    isAnimated: true,
    assetPath: 'assets/shop/frames/frame_cyber_neko.png',
    artScale: 1.72,
    colors: [Color(0xFF76E8F6), Color(0xFFFF92C2), Color(0xFF818CF8)],
  ),
  sakuraDrift(
    id: 'sakura_drift',
    label: 'Sakura Pop',
    sparkCost: 25,
    isAnimated: true,
    assetPath: 'assets/shop/frames/frame_sakura_blossom.png',
    artScale: 1.78,
    colors: [Color(0xFFF9A8D4), Color(0xFFF472B6), Color(0xFFFDE68A)],
  ),
  angelHalo(
    id: 'angel_halo',
    label: 'Cloud Angel',
    sparkCost: 26,
    isAnimated: true,
    assetPath: 'assets/shop/frames/frame_angel_wings.png',
    artScale: 2.18,
    colors: [Color(0xFFFEF08A), Color(0xFFFFFFFF), Color(0xFFF59E0B)],
  ),
  frostWings(
    id: 'frost_wings',
    label: 'Snowy Beanie',
    sparkCost: 24,
    isAnimated: true,
    assetPath: 'assets/shop/frames/frame_frost_wings.png',
    artScale: 1.85,
    colors: [Color(0xFF93E2FF), Color(0xFFE0F2FE), Color(0xFFFF5A5F)],
  ),
  newYearBlossom(
    id: 'newyear_blossom',
    label: 'Party 2027',
    sparkCost: 25,
    isAnimated: true,
    assetPath: 'assets/shop/frames/frame_newyear_blossom.png',
    artScale: 1.88,
    colors: [Color(0xFFFCD34D), Color(0xFFFF72B2), Color(0xFF60E0FF)],
  ),
  cyberHorns(
    id: 'cyber_horns',
    label: 'Chibi Imp',
    sparkCost: 24,
    isAnimated: true,
    assetPath: 'assets/shop/frames/frame_crimson_royal.png',
    artScale: 1.72,
    colors: [Color(0xFFFF4C6C), Color(0xFFA8387E), Color(0xFFFFB2C6)],
  ),
  voltHalo(
    id: 'volt_halo',
    label: 'Volt Spark',
    sparkCost: 20,
    isAnimated: true,
    assetPath: 'assets/shop/frames/frame_volt_neko.png',
    artScale: 1.78,
    colors: [Color(0xFFC8FF2E), Color(0xFF44E8B2), Color(0xFF22D3EE)],
  ),
  prismEdge(
    id: 'prism_edge',
    label: 'Prism Halo',
    sparkCost: 15,
    isAnimated: true,
    assetPath: null,
    artScale: 1.0,
    colors: [
      Color(0xFFC8FF2E),
      Color(0xFF38BDF8),
      Color(0xFFA855F7),
      Color(0xFFFF5A47),
    ],
  ),
  cobaltPulse(
    id: 'cobalt_pulse',
    label: 'Glacier Ring',
    sparkCost: 10,
    isAnimated: true,
    assetPath: null,
    artScale: 1.0,
    colors: [Color(0xFF93E2FF), Color(0xFF0A84FF), Color(0xFF38BDF8)],
  ),
  infraredRing(
    id: 'infrared_ring',
    label: 'Solar Ring',
    sparkCost: 12,
    isAnimated: true,
    assetPath: null,
    artScale: 1.0,
    colors: [Color(0xFFFF5A47), Color(0xFFF59E0B), Color(0xFFFDE047)],
  );

  final String id;
  final String label;
  final int sparkCost;
  final bool isAnimated;
  final String? assetPath;
  final double artScale;
  final List<Color> colors;

  String get shopKey => 'frame:$id';

  const DrimAvatarFrame({
    required this.id,
    required this.label,
    required this.sparkCost,
    required this.isAnimated,
    required this.assetPath,
    required this.artScale,
    required this.colors,
  });

  /// How far the frame artwork extends past each edge of an avatar of [size].
  double overflowAt(double size) => size * (artScale - 1) / 2;

  static DrimAvatarFrame fromId(String? raw) {
    for (final f in DrimAvatarFrame.values) {
      if (f.id == raw) return f;
    }
    return DrimAvatarFrame.none;
  }
}

/// Unified one-piece 9-slice illustrated chat bubble styles (100% original DrimLink designs).
/// Each bubble's silhouette, sculpted corner details, and body are ONE continuous artwork
/// that stretches seamlessly via native 9-slice (`centerSlice`) to fit any text length.
enum DrimBubbleStyle {
  matteClassic(
    id: 'classic',
    label: 'Default',
    sparkCost: 0,
    isAnimated: false,
    bubbleAsset: null,
    textColor: Color(0xFF0A0A0D),
    contentPadding: EdgeInsets.symmetric(horizontal: 15, vertical: 10),
    previewTint: Color(0xFFF5F5F7),
  ),
  meshPulse(
    id: 'neon_outline',
    label: 'Mesh Pulse',
    sparkCost: 12,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_mesh_pulse.png',
    textColor: Color(0xFFF5FAF0),
    contentPadding: EdgeInsets.fromLTRB(22, 20, 22, 18),
    previewTint: Color(0xFFC8FF2E),
  ),
  frostGlacier(
    id: 'winter_frost',
    label: 'Glacier Snow',
    sparkCost: 16,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_frost_glacier.png',
    textColor: Color(0xFFEBF8FF),
    contentPadding: EdgeInsets.fromLTRB(22, 22, 22, 18),
    previewTint: Color(0xFF93E2FF),
  ),
  midnightSpark(
    id: 'crown_vip',
    label: 'Midnight Spark',
    sparkCost: 18,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_midnight_spark.png',
    textColor: Color(0xFFFFF8E8),
    contentPadding: EdgeInsets.fromLTRB(24, 20, 22, 18),
    previewTint: Color(0xFFFCD34D),
  ),
  sakuraSilk(
    id: 'sakura_petal',
    label: 'Sakura Silk',
    sparkCost: 18,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_sakura_silk.png',
    textColor: Color(0xFFFFEEF6),
    contentPadding: EdgeInsets.fromLTRB(24, 20, 24, 18),
    previewTint: Color(0xFFF9A8D4),
  ),
  cyberVisor(
    id: 'cat_ear_frame',
    label: 'Cyber Visor',
    sparkCost: 18,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_cyber_visor.png',
    textColor: Color(0xFFECFAFF),
    contentPadding: EdgeInsets.fromLTRB(24, 20, 24, 18),
    previewTint: Color(0xFF22D3EE),
  ),
  auroraGlass(
    id: 'holo_shimmer',
    label: 'Aurora Mist',
    sparkCost: 20,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_aurora_glass.png',
    textColor: Color(0xFFECFFF8),
    contentPadding: EdgeInsets.fromLTRB(22, 20, 22, 18),
    previewTint: Color(0xFF34D399),
  ),
  moonCloud(
    id: 'ribbon_heart',
    label: 'Moon Cloud',
    sparkCost: 20,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_moon_cloud.png',
    textColor: Color(0xFF302654),
    contentPadding: EdgeInsets.fromLTRB(24, 21, 24, 19),
    previewTint: Color(0xFFE8E4F8),
  ),
  eclipseGold(
    id: 'starlight_cosmic',
    label: 'Solar Eclipse',
    sparkCost: 24,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_eclipse_gold.png',
    textColor: Color(0xFFFFF4E8),
    contentPadding: EdgeInsets.fromLTRB(22, 20, 24, 18),
    previewTint: Color(0xFFF2C252),
  );

  final String id;
  final String label;
  final int sparkCost;
  final bool isAnimated;
  final String? bubbleAsset;
  final Color textColor;
  final EdgeInsets contentPadding;
  final Color previewTint;

  String get shopKey => 'bubble:$id';

  const DrimBubbleStyle({
    required this.id,
    required this.label,
    required this.sparkCost,
    required this.isAnimated,
    required this.bubbleAsset,
    required this.textColor,
    required this.contentPadding,
    required this.previewTint,
  });

  static DrimBubbleStyle fromId(String? raw) {
    for (final s in DrimBubbleStyle.values) {
      if (s.id == raw) return s;
    }
    return DrimBubbleStyle.matteClassic;
  }
}

/// Illustrated Dark Luxury OLED & Animated Chat Wallpapers unlocked in the Drim Spark Shop.
enum DrimChatWallpaper {
  pureOled(
    id: 'pure_oled',
    label: 'Pure OLED',
    sparkCost: 0,
    isAnimated: false,
    assetPath: null,
    swatch: Color(0xFF0A0A0D),
  ),
  winterSnow(
    id: 'winter_snow',
    label: 'Winter Snow',
    sparkCost: 15,
    isAnimated: true,
    assetPath: 'assets/shop/wallpapers/wall_winter_snow.jpg',
    swatch: Color(0xFF0E1F38),
  ),
  newYearEve(
    id: 'new_year',
    label: 'New Year Eve',
    sparkCost: 18,
    isAnimated: true,
    assetPath: 'assets/shop/wallpapers/wall_newyear_fireworks.jpg',
    swatch: Color(0xFF231730),
  ),
  sakuraNight(
    id: 'sakura_night',
    label: 'Sakura Moon',
    sparkCost: 22,
    isAnimated: true,
    assetPath: 'assets/shop/wallpapers/wall_sakura_moon.jpg',
    swatch: Color(0xFF281320),
  ),
  auroraNight(
    id: 'aurora_night',
    label: 'Aurora Fjord',
    sparkCost: 20,
    isAnimated: true,
    assetPath: 'assets/shop/wallpapers/wall_aurora_fjord.jpg',
    swatch: Color(0xFF0E232A),
  ),
  crimsonEclipse(
    id: 'neon_rain',
    label: 'Crimson Eclipse',
    sparkCost: 20,
    isAnimated: true,
    assetPath: 'assets/shop/wallpapers/wall_crimson_eclipse.jpg',
    swatch: Color(0xFF2B1113),
  ),
  cyberGrid(
    id: 'cyber_grid',
    label: 'Cyber Prism',
    sparkCost: 18,
    isAnimated: true,
    assetPath: 'assets/shop/wallpapers/wall_cyber_prism.jpg',
    swatch: Color(0xFF102230),
  ),
  topoMesh(
    id: 'topo_mesh',
    label: 'Topo Contour',
    sparkCost: 10,
    isAnimated: false,
    assetPath: null,
    swatch: Color(0xFF1F2B1A),
  );

  final String id;
  final String label;
  final int sparkCost;
  final bool isAnimated;
  final String? assetPath;
  final Color swatch;

  String get shopKey => 'wall:$id';

  const DrimChatWallpaper({
    required this.id,
    required this.label,
    required this.sparkCost,
    required this.isAnimated,
    required this.assetPath,
    required this.swatch,
  });

  static DrimChatWallpaper fromId(String? raw) {
    for (final w in DrimChatWallpaper.values) {
      if (w.id == raw) return w;
    }
    return DrimChatWallpaper.pureOled;
  }
}

/// Clean Matte OLED neutral ramp + semantic colors.
class DrimColors {
  static const Color canvas = Color(0xFF000000);
  static const Color surface = Color(0xFF121216);
  static const Color surfaceRaised = Color(0xFF1A1A20);
  static const Color surfaceHover = Color(0xFF25252D);
  static const Color surfaceActive = Color(0xFF25252D);
  static const Color hairline = Color(0x12FFFFFF);
  static const Color hairlineSoft = Color(0x0AFFFFFF);

  static const Color inkPrimary = Color(0xFFF5F5F7);
  static const Color inkSecondary = Color(0xFFB0B0BA);
  static const Color inkMuted = Color(0xFF8A8A94);
  static const Color inkOnLight = Color(0xFF0A0A0D);

  static const Color signalLive = Color(0xFF34D399);
  static const Color warning = Color(0xFFF59E0B);
  static const Color danger = Color(0xFFFF453A);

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
    fontSize: 13,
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
      surface: finish.surfaceColor,
      onSurface: DrimColors.inkPrimary,
      error: DrimColors.danger,
      onError: Colors.white,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: finish.canvasColor,
      dividerColor: DrimColors.hairline,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      appBarTheme: AppBarTheme(
        backgroundColor: finish.canvasColor,
        foregroundColor: DrimColors.inkPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: finish.surfaceRaisedColor,
        contentTextStyle: const TextStyle(
          color: DrimColors.inkPrimary,
          fontSize: 14,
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
        fillColor: finish.surfaceColor,
        hintStyle: const TextStyle(
          color: DrimColors.inkMuted,
          fontWeight: FontWeight.w400,
        ),
        errorStyle: const TextStyle(
          color: DrimColors.danger,
          fontSize: 13,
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
          borderSide: BorderSide(color: finish.accent.withAlpha(80), width: 1),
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
