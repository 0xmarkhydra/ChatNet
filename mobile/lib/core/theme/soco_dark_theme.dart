import 'package:flutter/material.dart';

import 'soco_accent_palette.dart';
import 'soco_tokens.dart';
import 'sovo_colors.dart';
import 'sovo_font.dart';
import 'sovo_palette.g.dart';

/// Real dark Material theme for migrated surfaces. Do not nest it inside the
/// legacy color filter: routes using fixed light colors migrate separately.
ThemeData buildSocoDarkTheme({
  SocoAccentPalette accent = SocoAccentPalette.indigo,
}) {
  final scheme = ColorScheme.dark(
    primary: accent.primary,
    onPrimary: SovoDark.onPrimary,
    secondary: accent.accentTextDark,
    onSecondary: SovoDark.bg,
    tertiary: SovoDark.info,
    onTertiary: SovoDark.bg,
    error: SovoDark.like,
    onError: SovoDark.bg,
    surface: SovoDark.surface,
    onSurface: SovoDark.text,
    onSurfaceVariant: SovoDark.text2,
    surfaceContainer: SovoDark.surface2,
    surfaceContainerLow: SovoDark.surface,
    surfaceContainerHigh: SovoDark.surface2,
    outline: SovoDark.text2,
    outlineVariant: SovoDark.line,
    surfaceTint: Colors.transparent,
  );
  return ThemeData(
    extensions: const [SovoColors.dark],
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: SovoDark.bg,
    fontFamily: kSovoFontFamily,
    appBarTheme: const AppBarTheme(
      backgroundColor: SovoDark.bg,
      foregroundColor: SovoDark.text,
      surfaceTintColor: Colors.transparent,
    ),
    dialogTheme: const DialogThemeData(backgroundColor: SovoDark.surface),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: SovoDark.surface,
      showDragHandle: true,
    ),
    dividerTheme: const DividerThemeData(color: SovoDark.line),
    chipTheme: sovoChipTheme(SovoColors.dark),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: SovoDark.surface2,
      hintStyle: const TextStyle(color: SovoDark.text2),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: SovoDark.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: SovoDark.line),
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
        side: const BorderSide(color: SovoDark.line),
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
