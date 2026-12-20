import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';

/// Curated matte OLED cosmetic finishes (Drim Spark customization foundation).
/// IDs ('volt', 'titanium', 'infrared', 'amber') are preserved for SQLite migration.
enum DrimFinish {
  voltField(
    id: 'volt',
    label: 'Mono Volt',
    edition: 'Standard',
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
    accent: Color(0xFFF59E0B),
    accentInk: Color(0xFF0A0A0D),
    accentMuted: Color(0xFF2A1F0C),
    bubbleFill: Color(0xFFF59E0B),
    bubbleInk: Color(0xFF0A0A0D),
    bubbleBorder: null,
  );

  final String id;
  final String label;
  final String edition;
  final Color accent;
  final Color accentInk;
  final Color accentMuted;
  final Color bubbleFill;
  final Color bubbleInk;
  final Color? bubbleBorder;

  const DrimFinish({
    required this.id,
    required this.label,
    required this.edition,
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
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
        },
      ),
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
