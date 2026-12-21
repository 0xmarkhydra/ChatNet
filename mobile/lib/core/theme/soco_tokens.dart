import 'package:flutter/material.dart';

/// Sovo design scale, aligned with frontend/src/styles/soco-theme.css.
abstract final class SocoTokens {
  static const double caption = 12,
      label = 13,
      body = 14,
      subtitle = 16,
      section = 18,
      page = 20,
      display = 24;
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
      radius2xl = 28,
      radiusBubble = 18,
      radiusBubbleJoin = 6;

  /// Bottom inset that keeps the floating droplet tab bar (74 tall plus its
  /// margin) from covering the last item of a list. Add the safe-area inset.
  static const double bottomNavClearance = 100;
  static const double iconSm = 16, iconMd = 20, iconLg = 24;
  static const double controlMd = 40, touch = 44;
  static const reactionLike = Color(0xFFEE416A);
  static const reactionLikeHover = Color(0xFFFFF2F6);
  static const surfaceInput = Color(0xFFF8FAFE);
  static const danger = Color(0xFFB91C1C);
  static const motionFast = Duration(milliseconds: 120);
  static const motionNormal = Duration(milliseconds: 200);
  static const motionSlow = Duration(milliseconds: 320);
}
