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
  jellyfishGlow,
  matchaPollen,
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
    canvasColor: Color(0xFF040B18),
    surfaceColor: Color(0xFF0E1829),
    surfaceRaisedColor: Color(0xFF16243B),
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
    canvasColor: Color(0xFF061121),
    surfaceColor: Color(0xFF0E1B30),
    surfaceRaisedColor: Color(0xFF162844),
    bubbleFill: Color(0xFF1D5B8E),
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
    canvasColor: Color(0xFF0E0818),
    surfaceColor: Color(0xFF1A1228),
    surfaceRaisedColor: Color(0xFF261A38),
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
    canvasColor: Color(0xFF140914),
    surfaceColor: Color(0xFF221222),
    surfaceRaisedColor: Color(0xFF2E1A2F),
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
    canvasColor: Color(0xFF05111B),
    surfaceColor: Color(0xFF0D1E2B),
    surfaceRaisedColor: Color(0xFF152C3D),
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
    canvasColor: Color(0xFF140709),
    surfaceColor: Color(0xFF211013),
    surfaceRaisedColor: Color(0xFF2E171B),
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
    canvasColor: Color(0xFF0B081D),
    surfaceColor: Color(0xFF16122E),
    surfaceRaisedColor: Color(0xFF211B40),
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
    canvasColor: Color(0xFF120E07),
    surfaceColor: Color(0xFF1F190F),
    surfaceRaisedColor: Color(0xFF2C2316),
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
    canvasColor: Color(0xFF05120C),
    surfaceColor: Color(0xFF0E2018),
    surfaceRaisedColor: Color(0xFF162F24),
    bubbleFill: Color(0xFF059669),
    bubbleInk: Color(0xFFFFFFFF),
    atmosphere: DrimAtmosphereKind.forestFireflies,
  ),
  bioluminescentTide(
    id: 'jelly_tide',
    label: 'Jellyfish Tide',
    edition: 'Deep Glow',
    sparkCost: 22,
    isAnimated: true,
    accent: Color(0xFF7AE8FF),
    secondaryAccent: Color(0xFFF0ABFC),
    accentInk: Color(0xFF061524),
    accentMuted: Color(0xFF0E263D),
    canvasColor: Color(0xFF050E22),
    surfaceColor: Color(0xFF0D1B36),
    surfaceRaisedColor: Color(0xFF15284C),
    bubbleFill: Color(0xFF2563EB),
    bubbleInk: Color(0xFFF0FAFF),
    atmosphere: DrimAtmosphereKind.jellyfishGlow,
  ),
  matchaDusk(
    id: 'matcha_dusk',
    label: 'Matcha Dusk',
    edition: 'Botanical',
    sparkCost: 20,
    isAnimated: true,
    accent: Color(0xFFA7E887),
    secondaryAccent: Color(0xFFFDE68A),
    accentInk: Color(0xFF0D1E0B),
    accentMuted: Color(0xFF1A2B18),
    canvasColor: Color(0xFF0C140D),
    surfaceColor: Color(0xFF162218),
    surfaceRaisedColor: Color(0xFF203023),
    bubbleFill: Color(0xFF4D7C46),
    bubbleInk: Color(0xFFF6FBE9),
    atmosphere: DrimAtmosphereKind.matchaPollen,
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

/// Independent per-piece animation physics for multi-piece animated avatar frames.
enum DrimFramePieceMotion {
  earTwitch,
  wingFlapLeft,
  wingFlapRight,
  bobFloat,
  orbit360,
  swayPendulum,
  twinkle,
}

/// Specification of one independent animated ornament piece attached to a [DrimAvatarFrame].
/// Offsets [dx], [dy], and [sizeRatio] are relative to the avatar diameter `size`.
class DrimFramePieceSpec {
  final String assetPath;
  final double dx;
  final double dy;
  final double sizeRatio;
  final DrimFramePieceMotion motion;
  final double phaseOffset;
  final double amplitude;

  const DrimFramePieceSpec({
    required this.assetPath,
    required this.dx,
    required this.dy,
    required this.sizeRatio,
    required this.motion,
    this.phaseOffset = 0.0,
    this.amplitude = 1.0,
  });
}

/// High-craft 3D & Multi-Piece Animated Avatar Decoration Frames.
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
  // --- Brand-New Multi-Piece Animated Living Frames ---
  jellyHalo(
    id: 'jelly_halo',
    label: 'Jellyfish Halo',
    sparkCost: 26,
    isAnimated: true,
    assetPath: 'assets/shop/frames/parts/jelly_ring.png',
    artScale: 1.52,
    colors: [Color(0xFF7AE8FF), Color(0xFFC89BFF), Color(0xFFF5A8E8)],
    pieces: [
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/jelly_big.png',
        dx: -0.44,
        dy: -0.50,
        sizeRatio: 0.72,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.0,
        amplitude: 1.1,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/jelly_small.png',
        dx: 0.44,
        dy: 0.40,
        sizeRatio: 0.56,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.48,
        amplitude: 0.95,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/jelly_bubbles.png',
        dx: 0.46,
        dy: -0.42,
        sizeRatio: 0.48,
        motion: DrimFramePieceMotion.twinkle,
        phaseOffset: 0.22,
      ),
    ],
  ),
  matchaShiba(
    id: 'matcha_shiba',
    label: 'Matcha Shiba',
    sparkCost: 26,
    isAnimated: true,
    assetPath: 'assets/shop/frames/parts/shiba_ring.png',
    artScale: 1.52,
    colors: [Color(0xFFF8C87A), Color(0xFFA7E887), Color(0xFFEF476F)],
    pieces: [
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/shiba_ear_l.png',
        dx: -0.40,
        dy: -0.52,
        sizeRatio: 0.62,
        motion: DrimFramePieceMotion.earTwitch,
        phaseOffset: 0.0,
        amplitude: 1.0,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/shiba_ear_r.png',
        dx: 0.40,
        dy: -0.52,
        sizeRatio: 0.62,
        motion: DrimFramePieceMotion.earTwitch,
        phaseOffset: 0.35,
        amplitude: -1.0,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/shiba_bell.png',
        dx: 0.40,
        dy: 0.44,
        sizeRatio: 0.52,
        motion: DrimFramePieceMotion.swayPendulum,
        phaseOffset: 0.15,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/shiba_leaf.png',
        dx: -0.44,
        dy: 0.42,
        sizeRatio: 0.46,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.6,
        amplitude: 0.75,
      ),
    ],
  ),
  lunarMoth(
    id: 'lunar_moth',
    label: 'Lunar Moth',
    sparkCost: 28,
    isAnimated: true,
    assetPath: 'assets/shop/frames/parts/moth_ring.png',
    artScale: 1.52,
    colors: [Color(0xFFC4B5FD), Color(0xFFFDE68A), Color(0xFF818CF8)],
    pieces: [
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/moth_wing_l.png',
        dx: -0.58,
        dy: -0.04,
        sizeRatio: 0.70,
        motion: DrimFramePieceMotion.wingFlapLeft,
        phaseOffset: 0.0,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/moth_wing_r.png',
        dx: 0.58,
        dy: -0.04,
        sizeRatio: 0.70,
        motion: DrimFramePieceMotion.wingFlapRight,
        phaseOffset: 0.0,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/moth_moon.png',
        dx: 0.36,
        dy: -0.54,
        sizeRatio: 0.50,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.25,
        amplitude: 0.85,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/moth_star.png',
        dx: -0.40,
        dy: 0.46,
        sizeRatio: 0.44,
        motion: DrimFramePieceMotion.twinkle,
        phaseOffset: 0.5,
      ),
    ],
  ),
  kitsuneFlame(
    id: 'kitsune_flame',
    label: 'Kitsune Flame',
    sparkCost: 28,
    isAnimated: true,
    assetPath: 'assets/shop/frames/parts/kitsune_ring.png',
    artScale: 1.52,
    colors: [Color(0xFFFF4D6D), Color(0xFF7AE8FF), Color(0xFFFDE68A)],
    pieces: [
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/kitsune_ear_l.png',
        dx: -0.38,
        dy: -0.54,
        sizeRatio: 0.62,
        motion: DrimFramePieceMotion.earTwitch,
        phaseOffset: 0.1,
        amplitude: 0.9,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/kitsune_ear_r.png',
        dx: 0.38,
        dy: -0.54,
        sizeRatio: 0.62,
        motion: DrimFramePieceMotion.earTwitch,
        phaseOffset: 0.55,
        amplitude: -0.9,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/kitsune_wisp.png',
        dx: 0.58,
        dy: 0.0,
        sizeRatio: 0.42,
        motion: DrimFramePieceMotion.orbit360,
        phaseOffset: 0.0,
        amplitude: 0.60,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/kitsune_charm.png',
        dx: -0.44,
        dy: 0.46,
        sizeRatio: 0.48,
        motion: DrimFramePieceMotion.swayPendulum,
        phaseOffset: 0.3,
      ),
    ],
  ),
  cloudSprout(
    id: 'cloud_sprout',
    label: 'Cloud Sprout',
    sparkCost: 24,
    isAnimated: true,
    assetPath: 'assets/shop/frames/parts/cloud_ring.png',
    artScale: 1.52,
    colors: [Color(0xFF93E2FF), Color(0xFFC6FF78), Color(0xFFFFD6EC)],
    pieces: [
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/cloud_sprout.png',
        dx: 0.0,
        dy: -0.60,
        sizeRatio: 0.52,
        motion: DrimFramePieceMotion.swayPendulum,
        phaseOffset: 0.0,
        amplitude: 0.85,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/cloud_l.png',
        dx: -0.46,
        dy: 0.40,
        sizeRatio: 0.62,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.15,
        amplitude: 0.9,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/cloud_r.png',
        dx: 0.46,
        dy: -0.36,
        sizeRatio: 0.54,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.65,
        amplitude: 0.8,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/cloud_drop.png',
        dx: 0.44,
        dy: 0.44,
        sizeRatio: 0.42,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.38,
        amplitude: 1.15,
      ),
    ],
  ),
  crystalPrism(
    id: 'crystal_prism',
    label: 'Crystal Prism',
    sparkCost: 28,
    isAnimated: true,
    assetPath: 'assets/shop/frames/parts/prism_ring.png',
    artScale: 1.52,
    colors: [Color(0xFF7AE8FF), Color(0xFFC084FC), Color(0xFFF472B6)],
    pieces: [
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/prism_shard_l.png',
        dx: -0.42,
        dy: -0.50,
        sizeRatio: 0.64,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.0,
        amplitude: 0.85,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/prism_shard_r.png',
        dx: 0.42,
        dy: -0.50,
        sizeRatio: 0.64,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.45,
        amplitude: 0.85,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/prism_gem.png',
        dx: 0.42,
        dy: 0.46,
        sizeRatio: 0.50,
        motion: DrimFramePieceMotion.twinkle,
        phaseOffset: 0.20,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/prism_spark.png',
        dx: -0.46,
        dy: 0.44,
        sizeRatio: 0.44,
        motion: DrimFramePieceMotion.twinkle,
        phaseOffset: 0.65,
      ),
    ],
  ),
  lanternFestival(
    id: 'lantern_festival',
    label: 'Lantern Festival',
    sparkCost: 28,
    isAnimated: true,
    assetPath: 'assets/shop/frames/parts/lantern_ring.png',
    artScale: 1.52,
    colors: [Color(0xFFF59E0B), Color(0xFFEF4444), Color(0xFFFDE68A)],
    pieces: [
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/lantern_big.png',
        dx: -0.50,
        dy: 0.36,
        sizeRatio: 0.74,
        motion: DrimFramePieceMotion.swayPendulum,
        phaseOffset: 0.0,
        amplitude: 0.85,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/lantern_small.png',
        dx: 0.52,
        dy: 0.32,
        sizeRatio: 0.60,
        motion: DrimFramePieceMotion.swayPendulum,
        phaseOffset: 0.42,
        amplitude: 0.90,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/lantern_petal.png',
        dx: 0.42,
        dy: -0.50,
        sizeRatio: 0.48,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.20,
        amplitude: 0.95,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/lantern_tassel.png',
        dx: 0.0,
        dy: 0.72,
        sizeRatio: 0.46,
        motion: DrimFramePieceMotion.swayPendulum,
        phaseOffset: 0.70,
        amplitude: 0.75,
      ),
    ],
  ),
  // --- Studio Pack 2: 10 Diverse Multi-Piece Animated Living Frames ---
  astralOrrery(
    id: 'astral_orrery',
    label: 'Astral Orrery',
    sparkCost: 28,
    isAnimated: true,
    assetPath: 'assets/shop/frames/parts/astro_ring.png',
    artScale: 1.52,
    colors: [Color(0xFFF5C96B), Color(0xFF60A5FA), Color(0xFF312E81)],
    pieces: [
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/astro_sun.png',
        dx: 0.00,
        dy: -0.60,
        sizeRatio: 0.50,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.0,
        amplitude: 0.5,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/astro_comet.png',
        dx: 0.49,
        dy: -0.46,
        sizeRatio: 0.50,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.35,
        amplitude: 0.8,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/astro_star.png',
        dx: -0.42,
        dy: 0.44,
        sizeRatio: 0.42,
        motion: DrimFramePieceMotion.twinkle,
        phaseOffset: 0.2,
        amplitude: 1.0,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/astro_planet.png',
        dx: -0.60,
        dy: -0.06,
        sizeRatio: 0.42,
        motion: DrimFramePieceMotion.orbit360,
        phaseOffset: 0.0,
        amplitude: 0.60,
      ),
    ],
  ),
  sakuraTorii(
    id: 'sakura_torii',
    label: 'Sakura Torii',
    sparkCost: 28,
    isAnimated: true,
    assetPath: 'assets/shop/frames/parts/sakura_ring.png',
    artScale: 1.52,
    colors: [Color(0xFFF9A8D4), Color(0xFFF43F5E), Color(0xFFFDE68A)],
    pieces: [
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/sakura_branch.png',
        dx: -0.50,
        dy: -0.34,
        sizeRatio: 0.62,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.0,
        amplitude: 0.55,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/sakura_fan.png',
        dx: 0.44,
        dy: 0.44,
        sizeRatio: 0.58,
        motion: DrimFramePieceMotion.swayPendulum,
        phaseOffset: 0.15,
        amplitude: 0.8,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/sakura_petal_l.png',
        dx: -0.42,
        dy: 0.48,
        sizeRatio: 0.32,
        motion: DrimFramePieceMotion.swayPendulum,
        phaseOffset: 0.5,
        amplitude: 1.0,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/sakura_petal_r.png',
        dx: 0.54,
        dy: -0.26,
        sizeRatio: 0.36,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.4,
        amplitude: 1.0,
      ),
    ],
  ),
  lofiVinyl(
    id: 'lofi_vinyl',
    label: 'Lo-Fi Vinyl',
    sparkCost: 26,
    isAnimated: true,
    assetPath: 'assets/shop/frames/parts/vinyl_ring.png',
    artScale: 1.52,
    colors: [Color(0xFFF59E0B), Color(0xFFF472B6), Color(0xFF94A3B8)],
    pieces: [
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/vinyl_disc.png',
        dx: 0.44,
        dy: 0.44,
        sizeRatio: 0.52,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.0,
        amplitude: 0.7,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/vinyl_note_l.png',
        dx: -0.46,
        dy: -0.44,
        sizeRatio: 0.46,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.25,
        amplitude: 1.0,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/vinyl_note_r.png',
        dx: 0.48,
        dy: -0.42,
        sizeRatio: 0.48,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.6,
        amplitude: 1.0,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/vinyl_spark.png',
        dx: -0.46,
        dy: 0.44,
        sizeRatio: 0.50,
        motion: DrimFramePieceMotion.twinkle,
        phaseOffset: 0.3,
        amplitude: 1.0,
      ),
    ],
  ),
  coralReef(
    id: 'coral_reef',
    label: 'Coral Reef',
    sparkCost: 26,
    isAnimated: true,
    assetPath: 'assets/shop/frames/parts/coral_ring.png',
    artScale: 1.52,
    colors: [Color(0xFF67E8F9), Color(0xFFFDA4AF), Color(0xFFE9D5FF)],
    pieces: [
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/coral_shell.png',
        dx: -0.44,
        dy: 0.44,
        sizeRatio: 0.52,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.0,
        amplitude: 0.6,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/coral_starfish.png',
        dx: 0.46,
        dy: -0.42,
        sizeRatio: 0.48,
        motion: DrimFramePieceMotion.swayPendulum,
        phaseOffset: 0.3,
        amplitude: 0.8,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/coral_pearl.png',
        dx: 0.44,
        dy: 0.44,
        sizeRatio: 0.52,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.5,
        amplitude: 0.7,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/coral_bubble.png',
        dx: -0.46,
        dy: -0.44,
        sizeRatio: 0.48,
        motion: DrimFramePieceMotion.twinkle,
        phaseOffset: 0.2,
        amplitude: 1.0,
      ),
    ],
  ),
  mechaHud(
    id: 'mecha_hud',
    label: 'Mecha HUD',
    sparkCost: 28,
    isAnimated: true,
    assetPath: 'assets/shop/frames/parts/cyber_ring.png',
    artScale: 1.52,
    colors: [Color(0xFF22D3EE), Color(0xFFC8FF2E), Color(0xFFC084FC)],
    pieces: [
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/cyber_visor_l.png',
        dx: -0.66,
        dy: -0.06,
        sizeRatio: 0.56,
        motion: DrimFramePieceMotion.wingFlapLeft,
        phaseOffset: 0.0,
        amplitude: 1.0,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/cyber_visor_r.png',
        dx: 0.66,
        dy: -0.06,
        sizeRatio: 0.56,
        motion: DrimFramePieceMotion.wingFlapRight,
        phaseOffset: 0.0,
        amplitude: 1.0,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/cyber_glitch.png',
        dx: 0.00,
        dy: 0.58,
        sizeRatio: 0.44,
        motion: DrimFramePieceMotion.twinkle,
        phaseOffset: 0.25,
        amplitude: 1.0,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/cyber_drone.png',
        dx: 0.42,
        dy: 0.44,
        sizeRatio: 0.40,
        motion: DrimFramePieceMotion.orbit360,
        phaseOffset: 0.75,
        amplitude: 0.62,
      ),
    ],
  ),
  yuzuCapybara(
    id: 'yuzu_capybara',
    label: 'Yuzu Capybara',
    sparkCost: 26,
    isAnimated: true,
    assetPath: 'assets/shop/frames/parts/capy_ring.png',
    artScale: 1.52,
    colors: [Color(0xFFFBBF24), Color(0xFFF5D0A9), Color(0xFF93C5FD)],
    pieces: [
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/capy_head.png',
        dx: 0.00,
        dy: -0.62,
        sizeRatio: 0.60,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.0,
        amplitude: 0.4,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/capy_steam.png',
        dx: 0.50,
        dy: -0.38,
        sizeRatio: 0.44,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.3,
        amplitude: 0.9,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/capy_towel.png',
        dx: 0.48,
        dy: 0.42,
        sizeRatio: 0.56,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.55,
        amplitude: 0.6,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/capy_yuzu.png',
        dx: -0.44,
        dy: 0.42,
        sizeRatio: 0.42,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.8,
        amplitude: 1.0,
      ),
    ],
  ),
  velvetRose(
    id: 'velvet_rose',
    label: 'Velvet Rose',
    sparkCost: 28,
    isAnimated: true,
    assetPath: 'assets/shop/frames/parts/rose_ring.png',
    artScale: 1.52,
    colors: [Color(0xFFE11D48), Color(0xFFFDE68A), Color(0xFF10B981)],
    pieces: [
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/rose_bloom_l.png',
        dx: -0.42,
        dy: 0.40,
        sizeRatio: 0.64,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.0,
        amplitude: 0.5,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/rose_bloom_r.png',
        dx: 0.46,
        dy: -0.42,
        sizeRatio: 0.56,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.45,
        amplitude: 0.6,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/rose_petal.png',
        dx: -0.46,
        dy: -0.40,
        sizeRatio: 0.34,
        motion: DrimFramePieceMotion.swayPendulum,
        phaseOffset: 0.3,
        amplitude: 1.0,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/rose_key.png',
        dx: 0.43,
        dy: 0.58,
        sizeRatio: 0.56,
        motion: DrimFramePieceMotion.swayPendulum,
        phaseOffset: 0.1,
        amplitude: 1.0,
      ),
    ],
  ),
  auroraBorealisFrame(
    id: 'aurora_borealis_frame',
    label: 'Aurora Borealis',
    sparkCost: 28,
    isAnimated: true,
    assetPath: 'assets/shop/frames/parts/aurora_ring.png',
    artScale: 1.52,
    colors: [Color(0xFF34D399), Color(0xFF67E8F9), Color(0xFFA78BFA)],
    pieces: [
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/aurora_wing_l.png',
        dx: -0.66,
        dy: -0.06,
        sizeRatio: 0.57,
        motion: DrimFramePieceMotion.wingFlapLeft,
        phaseOffset: 0.0,
        amplitude: 1.0,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/aurora_wing_r.png',
        dx: 0.66,
        dy: -0.06,
        sizeRatio: 0.57,
        motion: DrimFramePieceMotion.wingFlapRight,
        phaseOffset: 0.0,
        amplitude: 1.0,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/aurora_star.png',
        dx: 0.00,
        dy: -0.62,
        sizeRatio: 0.42,
        motion: DrimFramePieceMotion.twinkle,
        phaseOffset: 0.2,
        amplitude: 1.0,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/aurora_flake.png',
        dx: 0.00,
        dy: 0.58,
        sizeRatio: 0.46,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.5,
        amplitude: 0.7,
      ),
    ],
  ),
  matchaBoba(
    id: 'matcha_boba',
    label: 'Matcha Boba',
    sparkCost: 26,
    isAnimated: true,
    assetPath: 'assets/shop/frames/parts/boba_ring.png',
    artScale: 1.52,
    colors: [Color(0xFFA7E887), Color(0xFFD97706), Color(0xFFFDF2E9)],
    pieces: [
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/boba_cup.png',
        dx: 0.44,
        dy: 0.38,
        sizeRatio: 0.64,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.0,
        amplitude: 0.6,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/boba_pearls.png',
        dx: -0.45,
        dy: 0.42,
        sizeRatio: 0.50,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.5,
        amplitude: 0.7,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/boba_leaf.png',
        dx: -0.40,
        dy: -0.48,
        sizeRatio: 0.48,
        motion: DrimFramePieceMotion.earTwitch,
        phaseOffset: 0.2,
        amplitude: 0.7,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/boba_spark.png',
        dx: 0.46,
        dy: -0.44,
        sizeRatio: 0.42,
        motion: DrimFramePieceMotion.twinkle,
        phaseOffset: 0.35,
        amplitude: 1.0,
      ),
    ],
  ),
  jadeDragon(
    id: 'jade_dragon',
    label: 'Jade Dragon',
    sparkCost: 30,
    isAnimated: true,
    assetPath: 'assets/shop/frames/parts/dragon_ring.png',
    artScale: 1.52,
    colors: [Color(0xFF34D399), Color(0xFFF59E0B), Color(0xFF67E8F9)],
    pieces: [
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/dragon_horn_l.png',
        dx: -0.42,
        dy: -0.65,
        sizeRatio: 0.56,
        motion: DrimFramePieceMotion.earTwitch,
        phaseOffset: 0.0,
        amplitude: 0.5,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/dragon_horn_r.png',
        dx: 0.42,
        dy: -0.65,
        sizeRatio: 0.56,
        motion: DrimFramePieceMotion.earTwitch,
        phaseOffset: 0.0,
        amplitude: -0.5,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/dragon_cloud.png',
        dx: -0.38,
        dy: 0.46,
        sizeRatio: 0.56,
        motion: DrimFramePieceMotion.bobFloat,
        phaseOffset: 0.3,
        amplitude: 0.8,
      ),
      DrimFramePieceSpec(
        assetPath: 'assets/shop/frames/parts/dragon_pearl.png',
        dx: 0.44,
        dy: 0.42,
        sizeRatio: 0.42,
        motion: DrimFramePieceMotion.orbit360,
        phaseOffset: 0.1,
        amplitude: 0.60,
      ),
    ],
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
  final List<DrimFramePieceSpec> pieces;

  String get shopKey => 'frame:$id';

  const DrimAvatarFrame({
    required this.id,
    required this.label,
    required this.sparkCost,
    required this.isAnimated,
    required this.assetPath,
    required this.artScale,
    required this.colors,
    this.pieces = const [],
  });

  /// How far the frame artwork extends past each edge of an avatar of [size].
  double overflowAt(double size) {
    final effectiveScale = pieces.isNotEmpty ? 1.90 : artScale;
    return size * (effectiveScale - 1) / 2;
  }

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
  // --- Studio-Grade Sculpted & Editorial 9-Slice Bubbles ---
  shibaToast(
    id: 'shiba_toast',
    label: 'Shiba Loaf',
    sparkCost: 22,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_shiba_toast.png',
    textColor: Color(0xFF3A2210),
    contentPadding: EdgeInsets.fromLTRB(22, 24, 22, 18),
    previewTint: Color(0xFFFBE5B8),
  ),
  axolotlBlush(
    id: 'axolotl_blush',
    label: 'Axolotl Blush',
    sparkCost: 22,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_axolotl_blush.png',
    textColor: Color(0xFF4A182D),
    contentPadding: EdgeInsets.fromLTRB(24, 22, 24, 18),
    previewTint: Color(0xFFFFDCE8),
  ),
  redPandaNap(
    id: 'red_panda',
    label: 'Crimson Scroll',
    sparkCost: 24,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_red_panda.png',
    textColor: Color(0xFF3E1C0E),
    contentPadding: EdgeInsets.fromLTRB(26, 22, 26, 18),
    previewTint: Color(0xFFFCE8D5),
  ),
  bobaGhost(
    id: 'boba_ghost',
    label: 'Mochi Ghost',
    sparkCost: 20,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_boba_ghost.png',
    textColor: Color(0xFF362519),
    contentPadding: EdgeInsets.fromLTRB(22, 24, 22, 18),
    previewTint: Color(0xFFF7EFE2),
  ),
  spaceWhale(
    id: 'space_whale',
    label: 'Star Whale',
    sparkCost: 24,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_space_whale.png',
    textColor: Color(0xFFF0F6FF),
    contentPadding: EdgeInsets.fromLTRB(22, 22, 22, 18),
    previewTint: Color(0xFF1D2654),
  ),
  matchaBear(
    id: 'matcha_bear',
    label: 'Matcha Bear',
    sparkCost: 22,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_matcha_bear.png',
    textColor: Color(0xFF213C1E),
    contentPadding: EdgeInsets.fromLTRB(22, 24, 22, 18),
    previewTint: Color(0xFFD7ECC9),
  ),
  retroCassette(
    id: 'retro_cassette',
    label: 'Retro Cassette',
    sparkCost: 24,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_retro_cassette.png',
    textColor: Color(0xFFFFF7E8),
    contentPadding: EdgeInsets.fromLTRB(22, 24, 22, 20),
    previewTint: Color(0xFF2B2420),
  ),
  origamiCrane(
    id: 'origami_crane',
    label: 'Origami Crane',
    sparkCost: 22,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_origami_crane.png',
    textColor: Color(0xFF1A2744),
    contentPadding: EdgeInsets.fromLTRB(22, 24, 22, 18),
    previewTint: Color(0xFFFDF6E8),
  ),
  crystalPrism(
    id: 'crystal_prism',
    label: 'Crystal Prism',
    sparkCost: 24,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_crystal_prism.png',
    textColor: Color(0xFFECFAFF),
    contentPadding: EdgeInsets.fromLTRB(22, 24, 22, 18),
    previewTint: Color(0xFF221F4B),
  ),
  // --- Studio Pack 2: Diverse One-Piece Sculpted & Editorial 9-Slice Bubbles ---
  capybaraOnsen(
    id: 'capybara_onsen',
    label: 'Capybara Onsen',
    sparkCost: 24,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_capybara_onsen.png',
    textColor: Color(0xFF3B2111),
    contentPadding: EdgeInsets.fromLTRB(22, 22, 22, 18),
    previewTint: Color(0xFFF6D7AA),
  ),
  gameboyPocket(
    id: 'gameboy_pocket',
    label: 'Pocket Console',
    sparkCost: 24,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_gameboy_pocket.png',
    textColor: Color(0xFF182914),
    contentPadding: EdgeInsets.fromLTRB(22, 16, 22, 20),
    previewTint: Color(0xFFC7DF9B),
  ),
  nekoRamen(
    id: 'neko_ramen',
    label: 'Neko Ramen',
    sparkCost: 24,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_neko_ramen.png',
    textColor: Color(0xFF3A1F12),
    contentPadding: EdgeInsets.fromLTRB(22, 22, 22, 18),
    previewTint: Color(0xFFFBE7C6),
  ),
  vinylRecord(
    id: 'vinyl_record',
    label: 'Midnight Vinyl',
    sparkCost: 24,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_vinyl_record.png',
    textColor: Color(0xFFF7F1E3),
    contentPadding: EdgeInsets.fromLTRB(22, 22, 28, 18),
    previewTint: Color(0xFF222024),
  ),
  stainedGlass(
    id: 'stained_glass',
    label: 'Stained Glass',
    sparkCost: 26,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_stained_glass.png',
    textColor: Color(0xFFF2FAFF),
    contentPadding: EdgeInsets.fromLTRB(22, 22, 22, 18),
    previewTint: Color(0xFF1C2E6B),
  ),
  sakuraBento(
    id: 'sakura_bento',
    label: 'Sakura Bento',
    sparkCost: 22,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_sakura_bento.png',
    textColor: Color(0xFF3F162B),
    contentPadding: EdgeInsets.fromLTRB(22, 22, 22, 18),
    previewTint: Color(0xFFFFE5EE),
  ),
  cyberTicket(
    id: 'cyber_ticket',
    label: 'Maglev Pass',
    sparkCost: 24,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_cyber_ticket.png',
    textColor: Color(0xFFE8FFF8),
    contentPadding: EdgeInsets.fromLTRB(22, 20, 22, 17),
    previewTint: Color(0xFF11353B),
  ),
  polaroidFilm(
    id: 'polaroid_film',
    label: 'Scrapbook Note',
    sparkCost: 22,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_polaroid_film.png',
    textColor: Color(0xFF242228),
    contentPadding: EdgeInsets.fromLTRB(22, 22, 22, 18),
    previewTint: Color(0xFFF7F0E2),
  ),
  koiPond(
    id: 'koi_pond',
    label: 'Koi Pond',
    sparkCost: 26,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_koi_pond.png',
    textColor: Color(0xFFEFF8FF),
    contentPadding: EdgeInsets.fromLTRB(22, 22, 22, 18),
    previewTint: Color(0xFF103442),
  ),
  croissantCafe(
    id: 'croissant_cafe',
    label: 'Croissant Cafe',
    sparkCost: 22,
    isAnimated: false,
    bubbleAsset: 'assets/shop/bubbles/bubble_croissant_cafe.png',
    textColor: Color(0xFF381E0E),
    contentPadding: EdgeInsets.fromLTRB(22, 20, 22, 18),
    previewTint: Color(0xFFFDF1D6),
  ),
  // --- Classic DrimLink 9-Slice Bubbles ---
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
  ),
  // --- Brand-New Original Studio Illustrated Chat Wallpapers ---
  lanternAlley(
    id: 'lantern_alley',
    label: 'Lantern Alley',
    sparkCost: 20,
    isAnimated: false,
    assetPath: 'assets/shop/wallpapers/wall_midnight_ramen.jpg',
    swatch: Color(0xFF2A181D),
  ),
  rainyGreenhouse(
    id: 'rainy_greenhouse',
    label: 'Rainy Greenhouse',
    sparkCost: 20,
    isAnimated: false,
    assetPath: 'assets/shop/wallpapers/wall_glass_greenhouse.jpg',
    swatch: Color(0xFF8FB09C),
  ),
  jellyfishTide(
    id: 'jellyfish_tide',
    label: 'Jellyfish Tide',
    sparkCost: 22,
    isAnimated: true,
    assetPath: 'assets/shop/wallpapers/wall_jellyfish_tide.jpg',
    swatch: Color(0xFF0A1B3A),
  ),
  twilightPier(
    id: 'twilight_pier',
    label: 'Twilight Pier',
    sparkCost: 20,
    isAnimated: false,
    assetPath: 'assets/shop/wallpapers/wall_peach_sunset_pier.jpg',
    swatch: Color(0xFFB77B8E),
  ),
  origamiSky(
    id: 'origami_sky',
    label: 'Origami Sky',
    sparkCost: 18,
    isAnimated: true,
    assetPath: 'assets/shop/wallpapers/wall_paper_planes.jpg',
    swatch: Color(0xFF8EA7E5),
  ),
  matchaMorning(
    id: 'matcha_morning',
    label: 'Matcha Morning',
    sparkCost: 18,
    isAnimated: false,
    assetPath: 'assets/shop/wallpapers/wall_mochi_bakery.jpg',
    swatch: Color(0xFFD9C3A8),
  ),
  starlightCamp(
    id: 'starlight_camp',
    label: 'Starlight Camp',
    sparkCost: 22,
    isAnimated: true,
    assetPath: 'assets/shop/wallpapers/wall_starlight_camp.jpg',
    swatch: Color(0xFF0E1A3B),
  ),
  velvetDunes(
    id: 'velvet_dunes',
    label: 'Velvet Dunes',
    sparkCost: 18,
    isAnimated: false,
    assetPath: 'assets/shop/wallpapers/wall_terracotta_dunes.jpg',
    swatch: Color(0xFFA85D63),
  ),
  // --- Studio Pack 2: 10 Brand-New 3D Blender & Shader OLED Wallpapers ---
  neonRainAlley(
    id: 'neon_rain_alley',
    label: 'Neon Rain Alley',
    sparkCost: 24,
    isAnimated: true,
    assetPath: 'assets/shop/wallpapers/wall_cyber_rain_alley.jpg',
    swatch: Color(0xFF1A142D),
  ),
  kyotoBamboo(
    id: 'kyoto_bamboo',
    label: 'Kyoto Bamboo',
    sparkCost: 22,
    isAnimated: false,
    assetPath: 'assets/shop/wallpapers/wall_kyoto_bamboo.jpg',
    swatch: Color(0xFF102822),
  ),
  cloudCitadel(
    id: 'cloud_citadel',
    label: 'Cloud Citadel',
    sparkCost: 24,
    isAnimated: true,
    assetPath: 'assets/shop/wallpapers/wall_floating_islands.jpg',
    swatch: Color(0xFF141838),
  ),
  lofiRooftop(
    id: 'lofi_rooftop',
    label: 'Lo-Fi Rooftop',
    sparkCost: 22,
    isAnimated: false,
    assetPath: 'assets/shop/wallpapers/wall_lo_fi_rooftop.jpg',
    swatch: Color(0xFF20172B),
  ),
  deepNebula(
    id: 'deep_nebula',
    label: 'Deep Nebula',
    sparkCost: 22,
    isAnimated: true,
    assetPath: 'assets/shop/wallpapers/wall_deep_nebula.jpg',
    swatch: Color(0xFF19122B),
  ),
  snowyOnsen(
    id: 'snowy_onsen',
    label: 'Snowy Onsen',
    sparkCost: 24,
    isAnimated: true,
    assetPath: 'assets/shop/wallpapers/wall_snow_onsen.jpg',
    swatch: Color(0xFF111D30),
  ),
  moonlitSea(
    id: 'moonlit_sea',
    label: 'Moonlit Sea',
    sparkCost: 24,
    isAnimated: true,
    assetPath: 'assets/shop/wallpapers/wall_moonlit_ocean.jpg',
    swatch: Color(0xFF0E1B3A),
  ),
  midnightLibrary(
    id: 'midnight_library',
    label: 'Midnight Library',
    sparkCost: 22,
    isAnimated: false,
    assetPath: 'assets/shop/wallpapers/wall_library_study.jpg',
    swatch: Color(0xFF231814),
  ),
  midnightKoi(
    id: 'midnight_koi',
    label: 'Midnight Koi',
    sparkCost: 24,
    isAnimated: false,
    assetPath: 'assets/shop/wallpapers/wall_koi_garden.jpg',
    swatch: Color(0xFF0C242B),
  ),
  velvetPrism(
    id: 'velvet_prism',
    label: 'Velvet Prism',
    sparkCost: 24,
    isAnimated: true,
    assetPath: 'assets/shop/wallpapers/wall_prism_aurora.jpg',
    swatch: Color(0xFF0D1422),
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
