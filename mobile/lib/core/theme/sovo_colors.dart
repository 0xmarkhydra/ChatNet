import 'package:flutter/material.dart';

import 'sovo_palette.g.dart';

/// Role-based colour tokens for the Sovo design direction (Dec 2026).
///
/// Every colour is named by what it does (background, surface, secondary
/// text...), and each role has a real light and dark value, so dark mode no
/// longer needs the whole-screen colour inversion. Read them with
/// `context.sovo`.
@immutable
class SovoColors extends ThemeExtension<SovoColors> {
  const SovoColors({
    required this.brightness,
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.surfaceMuted,
    required this.line,
    required this.text,
    required this.text2,
    required this.text3,
    required this.accent,
    required this.primary,
    required this.primarySoft,
    required this.onPrimarySoft,
    required this.bubbleIn,
    required this.bubbleOut,
    required this.badge,
    required this.like,
    required this.online,
    required this.elevatedShadow,
  });

  final Brightness brightness;

  /// Screen background.
  final Color bg;

  /// Cards, headers, composer, incoming bubble (light).
  final Color surface;

  /// Inputs, date chips, icon backgrounds.
  final Color surface2;

  /// Pinned conversation rows.
  final Color surfaceMuted;

  /// Dividers and card borders.
  final Color line;

  /// Main text.
  final Color text;

  /// Secondary text: previews, times.
  final Color text2;

  /// Placeholder and meta text.
  final Color text3;

  /// Accent text and icons, links.
  final Color accent;

  /// Primary button fill and unread badge; white text on top.
  final Color primary;
  final Color primarySoft;
  final Color onPrimarySoft;

  /// Incoming message bubble.
  final Color bubbleIn;

  /// Own message bubble, send button, selected tab droplet.
  final Gradient bubbleOut;

  /// Red notification badge; white text on top.
  final Color badge;

  /// Liked heart.
  final Color like;

  /// Online dot only, never text.
  final Color online;

  /// Shadow for floating elements (tab bar, sheets). Transparent in dark,
  /// where a lighter surface replaces the shadow.
  final Color elevatedShadow;

  bool get isDark => brightness == Brightness.dark;

  /// Text and icons on [primary].
  Color get onPrimary => isDark ? SovoDark.onPrimary : SovoLight.onPrimary;

  /// Violet, for accents only.
  Color get secondary => isDark ? SovoDark.secondary : SovoLight.secondary;

  /// Status fills and icons. In light mode they are too pale for small text.
  Color get success => isDark ? SovoDark.success : SovoLight.success;
  Color get warning => isDark ? SovoDark.warning : SovoLight.warning;
  Color get danger => isDark ? SovoDark.danger : SovoLight.danger;
  Color get info => isDark ? SovoDark.info : SovoLight.info;

  static const light = SovoColors(
    brightness: Brightness.light,
    bg: SovoLight.bg,
    surface: SovoLight.surface,
    surface2: SovoLight.surface2,
    surfaceMuted: SovoLight.surfaceMuted,
    line: SovoLight.line,
    text: SovoLight.text,
    text2: SovoLight.text2,
    text3: SovoLight.text3,
    accent: SovoLight.accent,
    primary: SovoLight.primary,
    primarySoft: SovoLight.primarySoft,
    onPrimarySoft: SovoLight.onPrimarySoft,
    bubbleIn: SovoLight.bubbleIn,
    badge: SovoLight.badge,
    like: SovoLight.like,
    online: SovoLight.online,
    elevatedShadow: SovoLight.elevatedShadow,
    bubbleOut: SovoLight.bubbleOut,
  );

  static const dark = SovoColors(
    brightness: Brightness.dark,
    bg: SovoDark.bg,
    surface: SovoDark.surface,
    surface2: SovoDark.surface2,
    surfaceMuted: SovoDark.surfaceMuted,
    line: SovoDark.line,
    text: SovoDark.text,
    text2: SovoDark.text2,
    text3: SovoDark.text3,
    accent: SovoDark.accent,
    primary: SovoDark.primary,
    primarySoft: SovoDark.primarySoft,
    onPrimarySoft: SovoDark.onPrimarySoft,
    bubbleIn: SovoDark.bubbleIn,
    badge: SovoDark.badge,
    like: SovoDark.like,
    online: SovoDark.online,
    elevatedShadow: SovoDark.elevatedShadow,
    bubbleOut: SovoDark.bubbleOut,
  );

  static SovoColors of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  @override
  SovoColors copyWith({
    Brightness? brightness,
    Color? bg,
    Color? surface,
    Color? surface2,
    Color? surfaceMuted,
    Color? line,
    Color? text,
    Color? text2,
    Color? text3,
    Color? accent,
    Color? primary,
    Color? primarySoft,
    Color? onPrimarySoft,
    Color? bubbleIn,
    Gradient? bubbleOut,
    Color? badge,
    Color? like,
    Color? online,
    Color? elevatedShadow,
  }) => SovoColors(
    brightness: brightness ?? this.brightness,
    bg: bg ?? this.bg,
    surface: surface ?? this.surface,
    surface2: surface2 ?? this.surface2,
    surfaceMuted: surfaceMuted ?? this.surfaceMuted,
    line: line ?? this.line,
    text: text ?? this.text,
    text2: text2 ?? this.text2,
    text3: text3 ?? this.text3,
    accent: accent ?? this.accent,
    primary: primary ?? this.primary,
    primarySoft: primarySoft ?? this.primarySoft,
    onPrimarySoft: onPrimarySoft ?? this.onPrimarySoft,
    bubbleIn: bubbleIn ?? this.bubbleIn,
    bubbleOut: bubbleOut ?? this.bubbleOut,
    badge: badge ?? this.badge,
    like: like ?? this.like,
    online: online ?? this.online,
    elevatedShadow: elevatedShadow ?? this.elevatedShadow,
  );

  @override
  SovoColors lerp(ThemeExtension<SovoColors>? other, double t) {
    if (other is! SovoColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return SovoColors(
      brightness: t < .5 ? brightness : other.brightness,
      bg: l(bg, other.bg),
      surface: l(surface, other.surface),
      surface2: l(surface2, other.surface2),
      surfaceMuted: l(surfaceMuted, other.surfaceMuted),
      line: l(line, other.line),
      text: l(text, other.text),
      text2: l(text2, other.text2),
      text3: l(text3, other.text3),
      accent: l(accent, other.accent),
      primary: l(primary, other.primary),
      primarySoft: l(primarySoft, other.primarySoft),
      onPrimarySoft: l(onPrimarySoft, other.onPrimarySoft),
      bubbleIn: l(bubbleIn, other.bubbleIn),
      bubbleOut: Gradient.lerp(bubbleOut, other.bubbleOut, t)!,
      badge: l(badge, other.badge),
      like: l(like, other.like),
      online: l(online, other.online),
      elevatedShadow: l(elevatedShadow, other.elevatedShadow),
    );
  }
}

extension SovoThemeX on BuildContext {
  /// Role colours for the current theme. Falls back to the matching brightness palette when
  /// a widget is pumped without the Sovo theme (older tests).
  SovoColors get sovo =>
      Theme.of(this).extension<SovoColors>() ??
      SovoColors.of(Theme.of(this).brightness);
}

/// Filter chips: white pill, filled with the primary colour when selected.
ChipThemeData sovoChipTheme(SovoColors colors) {
  T when<T>(Set<WidgetState> states, T selected, T normal) =>
      states.contains(WidgetState.selected) ? selected : normal;
  return ChipThemeData(
    color: WidgetStateProperty.resolveWith(
      (states) => when(states, colors.primary, colors.surface),
    ),
    side: WidgetStateBorderSide.resolveWith(
      (states) => BorderSide(color: when(states, colors.primary, colors.line)),
    ),
    shape: const StadiumBorder(),
    showCheckmark: false,
    labelStyle: TextStyle(
      fontFamily: 'Be Vietnam Pro',
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: WidgetStateColor.resolveWith(
        (states) => when(states, Colors.white, colors.text),
      ),
    ),
  );
}
