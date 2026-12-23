import 'package:flutter/material.dart';

import 'sovo_tokens.dart';

/// Older name for [sovoButtonLabel].
const socoButtonLabel = sovoButtonLabel;

/// Older names for the Sovo scale in `sovo_tokens.dart`. Every value points
/// there; new code should use [SovoSpace], [SovoRadius], [SovoText],
/// [SovoSize], [SovoMotion] and `context.sovo` instead.
abstract final class SocoTokens {
  static const double caption = SovoText.caption,
      label = SovoText.label,
      body = SovoText.body,
      subtitle = SovoText.subtitle,
      section = SovoText.section,
      page = SovoText.page,
      display = SovoText.display;
  static const double space1 = SovoSpace.s1,
      space2 = SovoSpace.s2,
      space3 = SovoSpace.s3,
      space4 = SovoSpace.s4,
      space5 = SovoSpace.s5,
      space6 = SovoSpace.s6,
      space8 = SovoSpace.s8;
  static const double radiusSm = SovoRadius.sm,
      radiusMd = SovoRadius.md,
      radiusLg = SovoRadius.lg,
      radiusXl = SovoRadius.xl,
      radiusFull = SovoRadius.full;
  static const accentSoft = SovoLight.primarySoft;
  static const emerald = SovoLight.success;
  static const double iconSm = SovoSize.iconSm,
      iconMd = SovoSize.iconMd,
      iconLg = SovoSize.iconLg;
  static const double controlMd = SovoSize.control, touch = SovoSize.touch;
  static const reactionLike = SovoLight.like;

  /// Hover tint behind the like button; light mode only.
  static const reactionLikeHover = Color(0xFFFFF2F6);

  /// Older input fill, kept until inputs use `context.sovo.surface2`.
  static const surfaceInput = Color(0xFFF8FAFE);
  static const danger = SovoLight.danger;
  static const motionFast = SovoMotion.fast;
  static const motionNormal = SovoMotion.normal;
  static const motionSlow = SovoMotion.slow;
}
