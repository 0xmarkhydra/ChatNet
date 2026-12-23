import 'sovo_colors.dart';
import 'package:flutter/material.dart';

import 'soco_tokens.dart';
import 'sovo_font.dart';

/// Older names for the dark roles in [SovoDark]. Every opaque colour points
/// there; new code should read `context.sovo` instead.
abstract final class SocoDarkColors {
  static const canvas = SovoDark.bg;
  static const surface = SovoDark.surface;
  static const surfaceSoft = SovoDark.surface2;
  static const surfaceMuted = SovoDark.surface2;

  /// Translucent accent wash laid over images and surfaces.
  static const accentSoft = Color(0x701E3A8A);
  static const violet = SovoDark.secondary;
  static const skeletonBase = surfaceSoft;
  static const skeletonHighlight = line;
  static const line = SovoDark.line;
  static const ink = SovoDark.text;
  static const muted = SovoDark.text2;
  static const accentText = SovoDark.accent;
  static const primary = SovoDark.primary;
  static const onPrimary = SovoDark.onPrimary;
  static const reactionLike = SovoDark.like;
  static const greenText = SovoDark.info;
  static const emeraldText = SovoDark.success;
  static const orangeText = SovoDark.warning;

  /// Translucent glass behind the floating navigation dock.
  static const navSurface = Color(0xDB0F172A);
  static const navMuted = SovoDark.text3;
}

/// Real dark Material theme for migrated surfaces. Do not nest it inside the
/// legacy color filter: routes using fixed light colors migrate separately.
ThemeData buildSocoDarkTheme() {
  const scheme = ColorScheme.dark(
    primary: SocoDarkColors.primary,
    onPrimary: SocoDarkColors.onPrimary,
    secondary: SocoDarkColors.accentText,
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
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: SocoDarkColors.surface,
      showDragHandle: true,
    ),
    dividerColor: SocoDarkColors.line,
    dividerTheme: const DividerThemeData(color: SocoDarkColors.line),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: SocoDarkColors.surfaceSoft,
      hintStyle: TextStyle(color: SocoDarkColors.muted),
      focusedBorder: OutlineInputBorder(
        borderSide: BorderSide(color: SocoDarkColors.accentText, width: 2),
      ),
    ),
    // Button label styles must match the light theme's; see socoButtonLabel.
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        minimumSize: const Size.square(SocoTokens.touch),
        textStyle: socoButtonLabel,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(textStyle: socoButtonLabel),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: SocoDarkColors.accentText,
        minimumSize: const Size.square(SocoTokens.touch),
      ),
    ),
  );
}
