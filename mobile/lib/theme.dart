import 'core/theme/soco_tokens.dart';
import 'core/theme/sovo_colors.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:soco/core/theme/sovo_font.dart';

import 'core/theme/soco_accent_palette.dart';
import 'core/theme/sovo_hues.dart';

export 'core/theme/sovo_colors.dart';

const mobileToolbarHeight = SocoTokens.touch + 2 * SocoTokens.space1;
const socoBlue = SovoHues.blue600;
const socoViolet = Color(0xFF7C3AED);
const socoOrange = Color(0xFFD97706);
const socoTeal = SovoHues.teal600;
const socoRed = SovoHues.rose600;
const socoNavy = SovoHues.navy;
const socoText = SovoHues.navy;
const socoMuted = SovoHues.inkMuted;
const socoLine = SovoHues.line;
const socoCanvas = SovoHues.canvas;
const socoSurfaceMuted = SovoHues.surfaceMuted;
const socoSoftBlue = SovoHues.softBlue;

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

ThemeData buildSocoTheme({
  SocoAccentPalette accent = SocoAccentPalette.indigo,
}) {
  final scheme = ColorScheme.fromSeed(
    seedColor: accent.primary,
    brightness: Brightness.light,
    surface: Colors.white,
  );
  return ThemeData(
    extensions: const [SovoColors.light],
    useMaterial3: true,
    colorScheme: scheme.copyWith(
      primary: accent.primary,
      secondary: socoViolet,
      tertiary: socoOrange,
      surface: Colors.white,
      outline: socoLine,
      outlineVariant: socoLine,
    ),
    scaffoldBackgroundColor: socoCanvas,
    fontFamily: kSovoFontFamily,
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
        color: socoNavy,
        fontSize: 30,
        height: 1.15,
        fontWeight: FontWeight.w700,
      ),
      headlineSmall: TextStyle(
        color: socoNavy,
        fontSize: 22,
        height: 1.2,
        fontWeight: FontWeight.w700,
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
        backgroundColor: accent.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        textStyle: socoButtonLabel,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        textStyle: socoButtonLabel,
        foregroundColor: accent.primary,
        minimumSize: const Size(48, 46),
        side: const BorderSide(color: Color(0xFFDCE5FB)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: accent.primary,
        backgroundColor: Colors.transparent,
        minimumSize: const Size.square(44),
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
    chipTheme: sovoChipTheme(SovoColors.light),
    // The outline token is a hairline, too faint for the "off" switch.
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? Colors.white
            : SovoHues.slate500,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? Colors.transparent
            : SovoHues.slate500,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: socoNavy,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dialogTheme: const DialogThemeData(backgroundColor: Colors.white),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      showDragHandle: true,
    ),
  );
}
