import 'sovo_colors.dart';
import 'package:flutter/material.dart';

import 'soco_accent_palette.dart';
import 'soco_tokens.dart';
import 'sovo_font.dart';

/// FigCraft DS-007 / DS-11 OLED colors. Media is not filtered by this theme.
abstract final class SocoDarkColors {
  static const canvas = Color(0xFF080D1A);
  static const surface = Color(0xFF121B30);
  static const surfaceSoft = Color(0xFF192644);
  static const surfaceMuted = Color(0xFF162139);
  static const accentSoft = Color(0x701E3A8A);
  static const violet = Color(0xFFA78BFA);
  static const skeletonBase = surfaceSoft;
  static const skeletonHighlight = line;
  static const line = Color(0xFF23314E);
  static const ink = Color(0xFFF4F7FC);
  static const muted = Color(0xFFA1B2CA);
  static const accentText = Color(0xFF60A5FA);
  static const primary = Color(0xFF2563EB);
  static const onPrimary = Color(0xFFFFFFFF);
  static const reactionLike = Color(0xFFFB7185);
  static const greenText = Color(0xFF2DD4BF);
  static const emeraldText = Color(0xFF4ADE80);
  static const orangeText = Color(0xFFFBBF24);
  static const navSurface = Color(0xDB0F172A);
  static const navMuted = Color(0xFF94A3B8);
}

/// Real dark Material theme for migrated surfaces. Do not nest it inside the
/// legacy color filter: routes using fixed light colors migrate separately.
ThemeData buildSocoDarkTheme({
  SocoAccentPalette accent = SocoAccentPalette.indigo,
}) {
  final scheme = ColorScheme.dark(
    primary: accent.primary,
    onPrimary: SocoDarkColors.onPrimary,
    secondary: accent.accentTextDark,
    onSecondary: SocoDarkColors.canvas,
    tertiary: SocoDarkColors.greenText,
    onTertiary: SocoDarkColors.canvas,
    error: SocoDarkColors.reactionLike,
    onError: SocoDarkColors.canvas,
    surface: SocoDarkColors.surface,
    onSurface: SocoDarkColors.ink,
    onSurfaceVariant: SocoDarkColors.muted,
    surfaceContainer: SocoDarkColors.surfaceSoft,
    surfaceContainerLow: SocoDarkColors.surface,
    surfaceContainerHigh: SocoDarkColors.surfaceSoft,
    outline: SocoDarkColors.muted,
    outlineVariant: SocoDarkColors.line,
    surfaceTint: Colors.transparent,
  );
  return ThemeData(
    extensions: const [SovoColors.dark],
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: SocoDarkColors.canvas,
    fontFamily: kSovoFontFamily,
    appBarTheme: const AppBarTheme(
      backgroundColor: SocoDarkColors.canvas,
      foregroundColor: SocoDarkColors.ink,
      surfaceTintColor: Colors.transparent,
    ),
    dialogTheme: const DialogThemeData(backgroundColor: SocoDarkColors.surface),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: SocoDarkColors.surface,
      showDragHandle: true,
    ),
    dividerTheme: const DividerThemeData(color: SocoDarkColors.line),
    chipTheme: sovoChipTheme(SovoColors.dark),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: SocoDarkColors.surfaceSoft,
      hintStyle: const TextStyle(color: SocoDarkColors.muted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: SocoDarkColors.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: SocoDarkColors.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: accent.accentTextDark, width: 2),
      ),
    ),
    // Button label styles must match the light theme's; see socoButtonLabel.
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        minimumSize: const Size.square(SocoTokens.touch),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        textStyle: socoButtonLabel,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        textStyle: socoButtonLabel,
        foregroundColor: accent.accentTextDark,
        minimumSize: const Size(48, 46),
        side: const BorderSide(color: SocoDarkColors.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: accent.accentTextDark,
        minimumSize: const Size.square(SocoTokens.touch),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ),
    ),
  );
}
