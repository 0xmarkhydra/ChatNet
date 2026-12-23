/// The Sovo design tokens: one import for colours, type, spacing, radius,
/// elevation and motion.
///
/// ```dart
/// import 'package:soco/core/theme/sovo_tokens.dart';
///
/// Container(
///   padding: const EdgeInsets.all(SovoSpace.s4),
///   decoration: BoxDecoration(
///     color: context.sovo.surface,
///     borderRadius: SovoRadius.card,
///   ),
///   child: Text('Hi', style: SovoText.paragraph(context)),
/// );
/// ```
///
/// Colours come from `context.sovo` so they follow light and dark mode.
/// Sizes are plain constants. Older names (`SocoTokens`, `socoBlue`,
/// `SocoDarkColors`) point at these values and will be removed as screens
/// move over.
library;

import 'package:flutter/material.dart';

import 'sovo_colors.dart';
import 'sovo_font.dart';

export 'sovo_colors.dart';
export 'sovo_font.dart';

/// Spacing on a 4px grid.
abstract final class SovoSpace {
  static const double s1 = 4,
      s2 = 8,
      s3 = 12,
      s4 = 16,
      s5 = 20,
      s6 = 24,
      s8 = 32;

  /// Horizontal page padding on phones.
  static const double page = s4;
}

/// Corner radii.
abstract final class SovoRadius {
  static const double sm = 8, md = 12, lg = 16, xl = 22, full = 999;

  /// Cards and grouped lists.
  static const card = BorderRadius.all(Radius.circular(lg));

  /// Inputs and small controls.
  static const control = BorderRadius.all(Radius.circular(md));

  /// Chips, pills and the floating dock.
  static const pill = BorderRadius.all(Radius.circular(full));

  /// Top corners of a bottom sheet.
  static const sheet = BorderRadius.vertical(top: Radius.circular(xl));
}

/// Icon sizes and touch targets.
abstract final class SovoSize {
  static const double iconSm = 16, iconMd = 20, iconLg = 24;
  static const double control = 40;

  /// Minimum touch target.
  static const double touch = 44;
}

/// The type scale. Sizes are constants; the `*(context)` helpers return a
/// full style in the current theme's text colour.
abstract final class SovoText {
  static const double caption = 12,
      label = 13,
      body = 14,
      subtitle = 16,
      section = 18,
      page = 20,
      display = 24;

  static TextStyle _style(
    BuildContext context,
    double size,
    FontWeight weight, {
    Color? color,
    double height = 1.35,
  }) => TextStyle(
    fontFamily: kSovoFontFamily,
    fontSize: size,
    fontWeight: weight,
    height: height,
    color: color ?? context.sovo.text,
  );

  /// Screen titles.
  static TextStyle pageTitle(BuildContext context) =>
      _style(context, page, FontWeight.w800, height: 1.2);

  /// Section headings inside a screen.
  static TextStyle sectionTitle(BuildContext context) =>
      _style(context, section, FontWeight.w800, height: 1.25);

  /// List row titles, names.
  static TextStyle title(BuildContext context) =>
      _style(context, subtitle, FontWeight.w700);

  /// Running text.
  static TextStyle paragraph(BuildContext context) =>
      _style(context, body, FontWeight.w400, height: 1.4);

  /// Secondary text: previews, descriptions.
  static TextStyle secondary(BuildContext context) =>
      _style(context, body, FontWeight.w400, color: context.sovo.text2);

  /// Small labels on chips and buttons.
  static TextStyle labelStyle(BuildContext context) =>
      _style(context, label, FontWeight.w700);

  /// Times, counts and other meta text.
  static TextStyle meta(BuildContext context) =>
      _style(context, caption, FontWeight.w500, color: context.sovo.text3);
}

/// Shadows for raised elements. Dark mode uses a lighter surface instead,
/// so these fade to nothing there.
abstract final class SovoShadow {
  static List<BoxShadow> card(BuildContext context) => [
    BoxShadow(
      color: context.sovo.elevatedShadow.withValues(
        alpha: context.sovo.elevatedShadow.a * .5,
      ),
      blurRadius: 12,
      offset: const Offset(0, 4),
    ),
  ];

  static List<BoxShadow> floating(BuildContext context) => [
    BoxShadow(
      color: context.sovo.elevatedShadow,
      blurRadius: 24,
      offset: const Offset(0, 8),
    ),
  ];
}

/// Animation durations.
abstract final class SovoMotion {
  static const fast = Duration(milliseconds: 120);
  static const normal = Duration(milliseconds: 200);
  static const slow = Duration(milliseconds: 320);
}

/// Label style for the light and dark button themes.
///
/// Both themes must give each button theme the same kind of text style: when
/// one theme sets a style (`inherit: true`) and the other leaves it to
/// Material's default (`inherit: false`), animating between light and dark
/// fails with "Failed to interpolate TextStyles with different inherit
/// values". It names the family itself because a button text style replaces
/// the theme's text style instead of inheriting from it.
const sovoButtonLabel = TextStyle(
  fontFamily: kSovoFontFamily,
  fontWeight: FontWeight.w700,
);
