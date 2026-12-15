import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'core/theme/soco_tokens.dart';

const mobileToolbarHeight = SocoTokens.touch + 2 * SocoTokens.space1;
const mobileHeaderSurface = Color(0xFFF5F8FF);

const socoBlue = Color(0xFF2563EB);
const socoViolet = Color(0xFF8B5CF6);
const socoOrange = Color(0xFFFF9F0E);
const socoTeal = Color(0xFF14B8A6);
const socoRed = Color(0xFFEE416A);
const socoNavy = Color(0xFF0F172A);
const socoText = Color(0xFF17233D);
const socoMuted = Color(0xFF697894);
const socoLine = Color(0xFFE8ECF7);
const socoCanvas = Color(0xFFF5F7FD);
const socoSurfaceMuted = Color(0xFFF8FAFE);
const socoSoftBlue = Color(0xFFEFF4FF);

const socoGradient = LinearGradient(
  begin: Alignment.centerLeft,
  end: Alignment.centerRight,
  colors: [Color(0xFF1769F8), Color(0xFF4267FD), Color(0xFF8955F6)],
  stops: [0, .49, 1],
);

const socoStoryRingGradient = SweepGradient(
  colors: [
    Color(0xFF126DF7),
    Color(0xFF0988F5),
    Color(0xFF8B5CF6),
    Color(0xFFEF4DBB),
    Color(0xFFFF9F0E),
    Color(0xFF14B8A6),
    Color(0xFF126DF7),
  ],
);

ThemeData buildSocoTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: socoBlue,
    brightness: Brightness.light,
    surface: Colors.white,
  );
  return ThemeData(
    useMaterial3: true,
    appBarTheme: const AppBarThemeData(
      toolbarHeight: mobileToolbarHeight,
      backgroundColor: mobileHeaderSurface,
      foregroundColor: socoNavy,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: SocoTokens.space2,
      titleTextStyle: TextStyle(
        fontSize: SocoTokens.section,
        fontWeight: FontWeight.w800,
        color: socoNavy,
      ),
    ),
    colorScheme: scheme.copyWith(
      primary: socoBlue,
      secondary: socoViolet,
      tertiary: socoOrange,
      surface: Colors.white,
      outline: socoLine,
    ),
    scaffoldBackgroundColor: socoCanvas,
    fontFamily: 'Be Vietnam Pro',
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
        color: socoNavy,
        fontSize: 30,
        height: 1.15,
        fontWeight: FontWeight.w800,
      ),
      headlineSmall: TextStyle(
        color: socoNavy,
        fontSize: 22,
        height: 1.2,
        fontWeight: FontWeight.w800,
      ),
      titleLarge: TextStyle(
        color: socoNavy,
        fontSize: 18,
        fontWeight: FontWeight.w700,
      ),
      titleMedium: TextStyle(
        color: socoNavy,
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
      bodyLarge: TextStyle(color: socoText, fontSize: 16, height: 1.45),
      bodyMedium: TextStyle(color: socoText, fontSize: 14, height: 1.4),
      bodySmall: TextStyle(color: socoMuted, fontSize: 12, height: 1.35),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFFF7F9FD),
      hintStyle: const TextStyle(color: Color(0xFF8E9AB2)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: socoLine),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: socoLine),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Color(0xFFA6BEFD), width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: socoBlue,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: socoBlue,
        minimumSize: const Size(48, 46),
        side: const BorderSide(color: Color(0xFFDCE5FB)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: socoBlue,
        backgroundColor: socoSoftBlue,
        minimumSize: const Size.square(42),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ),
    ),
    // Edge swipe back: finger-following pop with a parallax underlay on every
    // pushed route (post detail, profile, search, product, settings, details).
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.fuchsia: CupertinoPageTransitionsBuilder(),
        TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
      },
    ),
    dividerTheme: const DividerThemeData(color: socoLine, thickness: 1),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: socoNavy,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      showDragHandle: true,
    ),
  );
}
