import 'package:flutter/material.dart';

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

  static const light = SovoColors(
    brightness: Brightness.light,
    bg: Color(0xFFF4F6FB),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFEEF1F7),
    line: Color(0xFFE3E8F2),
    text: Color(0xFF0F172A),
    text2: Color(0xFF556079),
    text3: Color(0xFF5E6A84),
    accent: Color(0xFF2563EB),
    primary: Color(0xFF2563EB),
    primarySoft: Color(0xFFE8EFFF),
    onPrimarySoft: Color(0xFF1D4ED8),
    bubbleIn: Color(0xFFFFFFFF),
    badge: Color(0xFFD61F4F),
    like: Color(0xFFD61F4F),
    online: Color(0xFF16A34A),
    elevatedShadow: Color(0x1F213882),
    bubbleOut: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF2563EB), Color(0xFF6D4AEF)],
    ),
  );

  static const dark = SovoColors(
    brightness: Brightness.dark,
    bg: Color(0xFF111827),
    surface: Color(0xFF1C2538),
    surface2: Color(0xFF26314A),
    line: Color(0xFF33415E),
    text: Color(0xFFE8ECF6),
    text2: Color(0xFFA3AEC6),
    text3: Color(0xFF929DB8),
    accent: Color(0xFF7DA2FF),
    primary: Color(0xFF3366F0),
    primarySoft: Color(0xFF253766),
    onPrimarySoft: Color(0xFFC9D8FF),
    bubbleIn: Color(0xFF26314A),
    badge: Color(0xFFE11D48),
    like: Color(0xFFFF6B8B),
    online: Color(0xFF4ADE80),
    elevatedShadow: Color(0x00000000),
    bubbleOut: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF2E5BE6), Color(0xFF5B4BE0)],
    ),
  );

  static SovoColors of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  @override
  SovoColors copyWith({
    Brightness? brightness,
    Color? bg,
    Color? surface,
    Color? surface2,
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
  /// Role colours for the current theme. Falls back to the light palette when
  /// a widget is pumped without the Sovo theme (older tests).
  SovoColors get sovo =>
      Theme.of(this).extension<SovoColors>() ?? SovoColors.light;
}
