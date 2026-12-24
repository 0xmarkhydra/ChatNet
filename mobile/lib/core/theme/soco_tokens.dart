import 'package:flutter/material.dart';

import 'sovo_font.dart';

/// Label style for the light and dark button themes.
///
/// Both themes must give each button theme the same kind of text style: when
/// one theme sets a style (`inherit: true`) and the other leaves it to
/// Material's default (`inherit: false`), animating between light and dark
/// fails with "Failed to interpolate TextStyles with different inherit
/// values". It names the family itself because a button text style replaces
/// the theme's text style instead of inheriting it.
const socoButtonLabel = TextStyle(
  fontFamily: kSovoFontFamily,
  fontWeight: FontWeight.w700,
);

/// Sovo design scale, aligned with frontend/src/styles/soco-theme.css.
abstract final class SocoTokens {
  static const double caption = 12,
      label = 13,
      body = 14,
      subtitle = 16,
      section = 18,
      page = 20,
      display = 24,
      titleSm = 22,
      titleMd = 26,
      titleLg = 28,
      titleXl = 30,
      titleXxl = 34;
  static const double space1 = 4,
      space2 = 8,
      space3 = 12,
      space4 = 16,
      space5 = 20,
      space6 = 24,
      space8 = 32;
  static const double radiusSm = 8,
      radiusMd = 12,
      radiusLg = 16,
      radiusXl = 22,
      radiusFull = 999;
  static const accentSoft = Color(0xFFEDF3FF);
  static const emerald = Color(0xFF16A34A);
  static const double iconSm = 16, iconMd = 20, iconLg = 24;
  static const double controlMd = 40, touch = 44;
  static const reactionLike = Color(0xFFEE416A);
  static const reactionLikeHover = Color(0xFFFFF2F6);
  static const surfaceInput = Color(0xFFF8FAFE);
  static const skeletonBase = Color(0xFFE2E8F5);
  static const skeletonHighlight = Color(0xFFEEF3FF);
  static const danger = Color(0xFFB91C1C);
  static const motionFast = Duration(milliseconds: 120);
  static const motionNormal = Duration(milliseconds: 200);
  static const motionSlow = Duration(milliseconds: 320);
}
