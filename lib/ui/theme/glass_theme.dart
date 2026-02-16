import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class GlassTheme {
  // ─── Core Palette ──────────────────────────────
  static const Color primaryColor = Color(0xFF1DB954); // Spotify Green
  static const Color scaffoldBg = Color(0xFF0D0D0D); // Near Black
  static const Color surfaceColor = Color(0xFF1A1A1A); // Dark card surface
  static const Color elevatedSurface = Color(0xFF1E1E1E); // Slightly elevated
  static const Color borderColor = Color(0xFF2A2A2A); // Subtle borders

  // Legacy aliases (for existing code that uses them)
  static const Color scaffoldBackgroundColor = scaffoldBg;
  static const Color glassColor = Color(0x33000000);
  static const Color glassBorderColor = Color(0x1FFFFFFF);

  // ─── Text Colors ───────────────────────────────
  static const Color textPrimary = Colors.white;
  static const Color textSecondary = Color(0xFFB3B3B3);
  static const Color textTertiary = Color(0xFFB3B3B3);

  // ─── Gradient for screen backgrounds ───────────
  static const LinearGradient screenGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color(0xFF112117), // Dark green tint at top
      Color(0xFF0D0D0D), // Near black
    ],
    stops: [0.0, 0.35],
  );

  static ThemeData get themeData {
    return ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: scaffoldBg,
      primaryColor: primaryColor,
      textTheme: GoogleFonts.interTextTheme(ThemeData.dark().textTheme),
      colorScheme: ColorScheme.dark(
        primary: primaryColor,
        secondary: primaryColor,
        surface: surfaceColor,
      ),
      cardColor: surfaceColor,
      dividerColor: borderColor,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: Colors.transparent,
        elevation: 0,
        selectedItemColor: primaryColor,
        unselectedItemColor: Color(0xFFB3B3B3),
        type: BottomNavigationBarType.fixed,
        selectedLabelStyle:
            TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        unselectedLabelStyle: TextStyle(fontSize: 12),
      ),
      useMaterial3: true,
    );
  }
}
