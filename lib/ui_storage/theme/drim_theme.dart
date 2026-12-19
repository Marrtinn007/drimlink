import 'package:flutter/material.dart';

/// High-contrast OLED night-venue palette crafted for concerts, festivals, and emergencies.
class DrimColors {
  static const Color background = Color(0xFF090B10);
  static const Color surface = Color(0xFF121622);
  static const Color surfaceElevated = Color(0xFF1A2032);
  static const Color border = Color(0xFF252D44);

  static const Color cyanAccent = Color(0xFF00E5FF);
  static const Color violetPrimary = Color(0xFF6C47FF);
  static const Color emeraldOnline = Color(0xFF00E676);
  static const Color amberWarning = Color(0xFFFFB300);
  static const Color coralError = Color(0xFFFF5252);

  static const Color textPrimary = Color(0xFFF4F6FB);
  static const Color textSecondary = Color(0xFF9AA4BF);
  static const Color textMuted = Color(0xFF646E8A);
}

class DrimTheme {
  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: DrimColors.cyanAccent,
      secondary: DrimColors.violetPrimary,
      surface: DrimColors.surface,
      error: DrimColors.coralError,
      onPrimary: Color(0xFF041016),
      onSecondary: Colors.white,
      onSurface: DrimColors.textPrimary,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: DrimColors.background,
      appBarTheme: const AppBarTheme(
        backgroundColor: DrimColors.background,
        foregroundColor: DrimColors.textPrimary,
        elevation: 0,
        centerTitle: false,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: DrimColors.surfaceElevated,
        contentTextStyle: const TextStyle(color: DrimColors.textPrimary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        behavior: SnackBarBehavior.floating,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: DrimColors.surface,
        hintStyle: const TextStyle(color: DrimColors.textMuted),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: DrimColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: DrimColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(
            color: DrimColors.cyanAccent,
            width: 1.5,
          ),
        ),
      ),
    );
  }
}
