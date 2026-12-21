import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;

import 'core/theme/dark_mode.dart' show LegacyDarkTransitionsBuilder;
import 'core/theme/soco_tokens.dart';
import 'core/theme/sovo_colors.dart';

export 'core/theme/sovo_colors.dart';

const mobileToolbarHeight = SocoTokens.touch + 2 * SocoTokens.space1;

/// Light-only header colour kept for screens that are not on tokens yet.
/// New code uses `context.sovo.bg`.
const mobileHeaderSurface = Color(0xFFF4F6FB);

const socoBlue = Color(0xFF2563EB);
const socoViolet = Color(0xFF8B5CF6);
const socoOrange = Color(0xFFFF9F0E);
const socoTeal = Color(0xFF14B8A6);
// Was #EE416A (3.75:1 with white text); now meets 4.5:1.
const socoRed = Color(0xFFD61F4F);
const socoNavy = Color(0xFF0F172A);
const socoText = Color(0xFF17233D);
// Was #697894 (4.16:1); now meets 4.5:1 on white.
const socoMuted = Color(0xFF556079);
const socoLine = Color(0xFFE3E8F2);
const socoCanvas = Color(0xFFF4F6FB);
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

/// Type scale from the design direction: hierarchy by size, weights 400–700,
/// nothing below 12px.
TextTheme _textTheme(SovoColors c) => TextTheme(
  displaySmall: TextStyle(
    color: c.text,
    fontSize: 28,
    height: 34 / 28,
    fontWeight: FontWeight.w700,
  ),
  headlineLarge: TextStyle(
    color: c.text,
    fontSize: 28,
    height: 34 / 28,
    fontWeight: FontWeight.w700,
  ),
  headlineSmall: TextStyle(
    color: c.text,
    fontSize: 26,
    height: 32 / 26,
    letterSpacing: -.3,
    fontWeight: FontWeight.w700,
  ),
  titleLarge: TextStyle(
    color: c.text,
    fontSize: 20,
    height: 26 / 20,
    fontWeight: FontWeight.w600,
  ),
  titleMedium: TextStyle(
    color: c.text,
    fontSize: 16,
    height: 22 / 16,
    fontWeight: FontWeight.w600,
  ),
  titleSmall: TextStyle(
    color: c.text,
    fontSize: 15,
    height: 21 / 15,
    fontWeight: FontWeight.w600,
  ),
  bodyLarge: TextStyle(
    color: c.text,
    fontSize: 16,
    height: 22 / 16,
    fontWeight: FontWeight.w400,
  ),
  bodyMedium: TextStyle(
    color: c.text,
    fontSize: 15,
    height: 21 / 15,
    fontWeight: FontWeight.w400,
  ),
  bodySmall: TextStyle(
    color: c.text2,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w500,
  ),
  labelLarge: TextStyle(
    color: c.text,
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w600,
  ),
  labelMedium: TextStyle(
    color: c.text2,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w500,
  ),
  labelSmall: TextStyle(
    color: c.text2,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w500,
  ),
);

const _transitions = LegacyDarkTransitionsBuilder(
  CupertinoPageTransitionsBuilder(),
);

/// Builds the Sovo theme. `MaterialApp.theme` uses the light build and
/// `darkTheme` the dark one; colours come from [SovoColors].
ThemeData buildSocoTheme([Brightness brightness = Brightness.light]) {
  final c = SovoColors.of(brightness);
  final dark = c.isDark;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.accent,
    onPrimary: dark ? const Color(0xFF0B1020) : Colors.white,
    primaryContainer: c.primarySoft,
    onPrimaryContainer: c.onPrimarySoft,
    secondary: socoViolet,
    onSecondary: Colors.white,
    tertiary: socoOrange,
    onTertiary: Colors.white,
    error: c.badge,
    onError: Colors.white,
    surface: c.surface,
    onSurface: c.text,
    onSurfaceVariant: c.text2,
    surfaceContainerLowest: c.surface,
    surfaceContainerLow: c.surface,
    surfaceContainer: c.surface2,
    surfaceContainerHigh: c.surface2,
    surfaceContainerHighest: c.surface2,
    outline: c.text3,
    outlineVariant: c.line,
    inverseSurface: c.text,
    onInverseSurface: c.bg,
    shadow: Colors.black,
    scrim: Colors.black,
  );
  final pill = BorderRadius.circular(999);
  final textTheme = _textTheme(c);
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    extensions: [c],
    scaffoldBackgroundColor: c.bg,
    canvasColor: c.bg,
    textTheme: textTheme,
    appBarTheme: AppBarThemeData(
      toolbarHeight: mobileToolbarHeight,
      backgroundColor: c.bg,
      foregroundColor: c.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: SocoTokens.space2,
      titleTextStyle: textTheme.titleLarge,
      systemOverlayStyle: dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surface2,
      hintStyle: TextStyle(color: c.text3),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: SocoTokens.space4,
        vertical: SocoTokens.space3,
      ),
      border: OutlineInputBorder(
        borderRadius: pill,
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: pill,
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: pill,
        borderSide: BorderSide(color: c.accent, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
        ),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.text,
        minimumSize: const Size(48, 48),
        side: BorderSide(color: c.line),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: c.accent),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: c.text,
        backgroundColor: c.surface2,
        minimumSize: const Size.square(SocoTokens.touch),
        shape: const CircleBorder(),
      ),
    ),
    // Edge swipe back: finger-following pop with a parallax underlay on every
    // pushed route (post detail, profile, search, product, settings, details).
    // Pushed routes that are not on tokens yet keep the filtered dark mode.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: _transitions,
        TargetPlatform.iOS: _transitions,
        TargetPlatform.fuchsia: _transitions,
        TargetPlatform.linux: _transitions,
        TargetPlatform.macOS: _transitions,
        TargetPlatform.windows: _transitions,
      },
    ),
    dividerTheme: DividerThemeData(color: c.line, thickness: 1),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? c.surface2 : socoNavy,
      contentTextStyle: TextStyle(color: dark ? c.text : Colors.white),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(SocoTokens.radius2xl),
        ),
      ),
    ),
    dialogTheme: DialogThemeData(backgroundColor: c.surface),
    popupMenuTheme: PopupMenuThemeData(color: c.surface),
  );
}
