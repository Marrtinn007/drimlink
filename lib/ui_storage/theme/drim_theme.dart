import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';

/// Cosmetic finishes for Backstage Pass & Chat Accents (foundation for future cosmetic shop).
enum DrimFinish {
  voltField(
    id: 'volt',
    label: 'Volt Field',
    edition: 'Standard issue',
    accent: Color(0xFFC8FF2E),
    accentMuted: Color(0xFF232B12),
    bubbleFill: Color(0xFF222818),
    bubbleBorder: Color(0xFF3D4B22),
  ),
  stageAmber(
    id: 'amber',
    label: 'Stage Amber',
    edition: 'Festival pack',
    accent: Color(0xFFFFB020),
    accentMuted: Color(0xFF2D2210),
    bubbleFill: Color(0xFF292116),
    bubbleBorder: Color(0xFF4F3B1D),
  ),
  iceTitanium(
    id: 'titanium',
    label: 'Ice Titanium',
    edition: 'Night shift pack',
    accent: Color(0xFF7DD3FC),
    accentMuted: Color(0xFF132631),
    bubbleFill: Color(0xFF17242D),
    bubbleBorder: Color(0xFF284354),
  ),
  infraredStage(
    id: 'infrared',
    label: 'Infrared Stage',
    edition: 'Backstage VIP',
    accent: Color(0xFFFF6B57),
    accentMuted: Color(0xFF2E1917),
    bubbleFill: Color(0xFF2A1B1A),
    bubbleBorder: Color(0xFF522E2B),
  );

  final String id;
  final String label;
  final String edition;
  final Color accent;
  final Color accentMuted;
  final Color bubbleFill;
  final Color bubbleBorder;

  const DrimFinish({
    required this.id,
    required this.label,
    required this.edition,
    required this.accent,
    required this.accentMuted,
    required this.bubbleFill,
    required this.bubbleBorder,
  });

  static DrimFinish fromId(String? raw) {
    for (final f in DrimFinish.values) {
      if (f.id == raw) return f;
    }
    return DrimFinish.voltField;
  }
}

/// Graphite-carbon neutral ramp + semantic tokens (4.5:1+ WCAG AA contrast verified).
class DrimColors {
  // Single graphite-carbon neutral ramp (no purple/blue surface tinting)
  static const Color canvas = Color(0xFF0C0D10);
  static const Color surface = Color(0xFF14161B);
  static const Color surfaceRaised = Color(0xFF1C1F26);
  static const Color surfaceActive = Color(0xFF242832);
  static const Color hairline = Color(0xFF262A34);

  // Strict 3-tier text ramp
  static const Color inkPrimary = Color(0xFFF3F4F6); // ~16.8:1 on canvas
  static const Color inkSecondary = Color(0xFFA5ACB8); // ~7.6:1 on surface
  static const Color inkMuted = Color(0xFF7B8394); // >=4.5:1 on canvas/surface
  static const Color inkOnLight = Color(0xFF0C0D10);

  // Semantic signal colors (calm, non-neon)
  static const Color signalLive = Color(0xFF2EE59D);
  static const Color warning = Color(0xFFF5A524);
  static const Color danger = Color(0xFFF05D48);
}

/// Shared motion & layout tokens (Emil Kowalski + Jakub Krehel timing discipline).
class DrimTokens {
  // 4px grid spacing scale
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s20 = 20;
  static const double s24 = 24;
  static const double s32 = 32;

  // Nested corner radii (outer - padding = inner)
  static const double radiusControl = 10;
  static const double radiusCard = 14;
  static const double radiusPanel = 20;

  // Motion curves & durations (never bare Curves.ease)
  static const Curve curveOut = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Duration microFast = Duration(milliseconds: 130);
  static const Duration stateTransition = Duration(milliseconds: 220);
  static const Duration radarSweep = Duration(milliseconds: 680);

  /// Adaptive horizontal gutter for iPhone vs iPad portrait/landscape.
  static double pageGutter(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    if (w >= 840) return 40;
    if (w >= 600) return 28;
    return 16;
  }
}

class DrimType {
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static const TextStyle display = TextStyle(
    fontSize: 30,
    height: 1.15,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.6,
    color: DrimColors.inkPrimary,
  );

  static const TextStyle title = TextStyle(
    fontSize: 19,
    height: 1.25,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.3,
    color: DrimColors.inkPrimary,
  );

  static const TextStyle section = TextStyle(
    fontSize: 13,
    height: 1.35,
    fontWeight: FontWeight.w500,
    color: DrimColors.inkSecondary,
  );

  static const TextStyle body = TextStyle(
    fontSize: 15,
    height: 1.45,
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
    fontWeight: FontWeight.w500,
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
      onSecondary: DrimColors.inkOnLight,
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
          borderRadius: BorderRadius.circular(DrimTokens.radiusControl),
          side: const BorderSide(color: DrimColors.hairline),
        ),
        behavior: SnackBarBehavior.floating,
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
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusControl),
          borderSide: const BorderSide(color: DrimColors.hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusControl),
          borderSide: const BorderSide(color: DrimColors.hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusControl),
          borderSide: BorderSide(color: finish.accent, width: 1.2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusControl),
          borderSide: const BorderSide(color: DrimColors.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusControl),
          borderSide: const BorderSide(color: DrimColors.danger, width: 1.2),
        ),
      ),
    );
  }
}
