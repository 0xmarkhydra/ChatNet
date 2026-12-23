import 'package:flutter/material.dart';

/// Raw light-theme values behind [SovoColors.light]. Use `context.sovo`
/// in widgets; these exist so other `const` definitions (legacy aliases,
/// theme builders) can point at the same values.
abstract final class SovoLight {
  static const bg = Color(0xFFF4F6FB);
  static const surface = Color(0xFFFFFFFF);
  static const surface2 = Color(0xFFEEF1F7);
  static const line = Color(0xFFE3E8F2);
  static const text = Color(0xFF0F172A);
  static const text2 = Color(0xFF556079);
  static const text3 = Color(0xFF5E6A84);
  static const accent = Color(0xFF2563EB);
  static const primary = Color(0xFF2563EB);
  static const onPrimary = Color(0xFFFFFFFF);
  static const primarySoft = Color(0xFFE8EFFF);
  static const onPrimarySoft = Color(0xFF1D4ED8);
  static const secondary = Color(0xFF7C3AED);
  static const bubbleIn = Color(0xFFFFFFFF);
  static const badge = Color(0xFFD61F4F);
  static const like = Color(0xFFD61F4F);
  static const online = Color(0xFF16A34A);
  static const success = Color(0xFF16A34A);
  static const warning = Color(0xFFFF9F0E);
  static const danger = Color(0xFFB91C1C);
  static const info = Color(0xFF14B8A6);
  static const elevatedShadow = Color(0x1F213882);
  static const bubbleOut = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF2563EB), Color(0xFF6D4AEF)],
  );
}

/// Raw dark-theme values behind [SovoColors.dark]; see [SovoLight].
abstract final class SovoDark {
  static const bg = Color(0xFF0B1020);
  static const surface = Color(0xFF141B2D);
  static const surface2 = Color(0xFF1C2438);
  static const line = Color(0xFF263049);
  static const text = Color(0xFFE8ECF6);
  static const text2 = Color(0xFFA3AEC6);
  static const text3 = Color(0xFF8A95B0);
  static const accent = Color(0xFF7DA2FF);
  static const primary = Color(0xFF3366F0);
  static const onPrimary = Color(0xFFFFFFFF);
  static const primarySoft = Color(0xFF1E2B4F);
  static const onPrimarySoft = Color(0xFFC9D8FF);
  static const secondary = Color(0xFFA78BFA);
  static const bubbleIn = Color(0xFF1C2438);
  static const badge = Color(0xFFE11D48);
  static const like = Color(0xFFFF6B8B);
  static const online = Color(0xFF4ADE80);
  static const success = Color(0xFF4ADE80);
  static const warning = Color(0xFFFBBF24);
  static const danger = Color(0xFFFB7185);
  static const info = Color(0xFF2DD4BF);
  static const elevatedShadow = Color(0x00000000);
  static const bubbleOut = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF2E5BE6), Color(0xFF5B4BE0)],
  );
}

/// Role-based colour tokens for the Sovo design direction (Dec 2026).
///
/// Every colour is named by what it does (background, surface, secondary
/// text...), and each role has a real light and dark value, so dark mode no
/// longer needs the whole-screen colour inversion. Read them with
/// `context.sovo`. This is the only place app colours are defined; older
/// names (`socoBlue`, `SocoDarkColors`, `SocoTokens` colours) point here.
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
    required this.onPrimary,
    required this.primarySoft,
    required this.onPrimarySoft,
    required this.secondary,
    required this.bubbleIn,
    required this.bubbleOut,
    required this.badge,
    required this.like,
    required this.online,
    required this.success,
    required this.warning,
    required this.danger,
    required this.info,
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

  /// Primary button fill and unread badge.
  final Color primary;

  /// Text and icons on [primary].
  final Color onPrimary;

  /// Soft primary fill (selected chips, tinted icon backgrounds).
  final Color primarySoft;

  /// Text and icons on [primarySoft].
  final Color onPrimarySoft;

  /// Secondary brand colour (violet), for promotional accents only.
  final Color secondary;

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

  /// Done, verified, positive amounts.
  final Color success;

  /// Pending, needs attention.
  final Color warning;

  /// Destructive actions and errors.
  final Color danger;

  /// Neutral highlights (travel, info chips).
  final Color info;

  /// Shadow for floating elements (tab bar, sheets). Transparent in dark,
  /// where a lighter surface replaces the shadow.
  final Color elevatedShadow;

  bool get isDark => brightness == Brightness.dark;

  /// A soft fill of a status role ([success], [warning], [info], [danger]),
  /// for pills and notices.
  Color tint(Color role) => role.withValues(alpha: isDark ? .18 : .12);

  /// Readable text or icon colour on [tint] of the same role: the role moved
  /// toward the main text colour, so it stays legible in light and dark.
  Color onTint(Color role) => Color.lerp(role, text, .45)!;

  static const light = SovoColors(
    brightness: Brightness.light,
    bg: SovoLight.bg,
    surface: SovoLight.surface,
    surface2: SovoLight.surface2,
    line: SovoLight.line,
    text: SovoLight.text,
    text2: SovoLight.text2,
    text3: SovoLight.text3,
    accent: SovoLight.accent,
    primary: SovoLight.primary,
    onPrimary: SovoLight.onPrimary,
    primarySoft: SovoLight.primarySoft,
    onPrimarySoft: SovoLight.onPrimarySoft,
    secondary: SovoLight.secondary,
    bubbleIn: SovoLight.bubbleIn,
    bubbleOut: SovoLight.bubbleOut,
    badge: SovoLight.badge,
    like: SovoLight.like,
    online: SovoLight.online,
    success: SovoLight.success,
    warning: SovoLight.warning,
    danger: SovoLight.danger,
    info: SovoLight.info,
    elevatedShadow: SovoLight.elevatedShadow,
  );

  static const dark = SovoColors(
    brightness: Brightness.dark,
    bg: SovoDark.bg,
    surface: SovoDark.surface,
    surface2: SovoDark.surface2,
    line: SovoDark.line,
    text: SovoDark.text,
    text2: SovoDark.text2,
    text3: SovoDark.text3,
    accent: SovoDark.accent,
    primary: SovoDark.primary,
    onPrimary: SovoDark.onPrimary,
    primarySoft: SovoDark.primarySoft,
    onPrimarySoft: SovoDark.onPrimarySoft,
    secondary: SovoDark.secondary,
    bubbleIn: SovoDark.bubbleIn,
    bubbleOut: SovoDark.bubbleOut,
    badge: SovoDark.badge,
    like: SovoDark.like,
    online: SovoDark.online,
    success: SovoDark.success,
    warning: SovoDark.warning,
    danger: SovoDark.danger,
    info: SovoDark.info,
    elevatedShadow: SovoDark.elevatedShadow,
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
    Color? onPrimary,
    Color? primarySoft,
    Color? onPrimarySoft,
    Color? secondary,
    Color? bubbleIn,
    Gradient? bubbleOut,
    Color? badge,
    Color? like,
    Color? online,
    Color? success,
    Color? warning,
    Color? danger,
    Color? info,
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
    onPrimary: onPrimary ?? this.onPrimary,
    primarySoft: primarySoft ?? this.primarySoft,
    onPrimarySoft: onPrimarySoft ?? this.onPrimarySoft,
    secondary: secondary ?? this.secondary,
    bubbleIn: bubbleIn ?? this.bubbleIn,
    bubbleOut: bubbleOut ?? this.bubbleOut,
    badge: badge ?? this.badge,
    like: like ?? this.like,
    online: online ?? this.online,
    success: success ?? this.success,
    warning: warning ?? this.warning,
    danger: danger ?? this.danger,
    info: info ?? this.info,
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
      onPrimary: l(onPrimary, other.onPrimary),
      primarySoft: l(primarySoft, other.primarySoft),
      onPrimarySoft: l(onPrimarySoft, other.onPrimarySoft),
      secondary: l(secondary, other.secondary),
      bubbleIn: l(bubbleIn, other.bubbleIn),
      bubbleOut: Gradient.lerp(bubbleOut, other.bubbleOut, t)!,
      badge: l(badge, other.badge),
      like: l(like, other.like),
      online: l(online, other.online),
      success: l(success, other.success),
      warning: l(warning, other.warning),
      danger: l(danger, other.danger),
      info: l(info, other.info),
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
