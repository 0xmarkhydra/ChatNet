import 'package:flutter/material.dart';

import '../../api.dart';

/// DS-008 / FigCraft DS-17a: five WCAG 2.2 AA accent palettes.
/// Never alters `reactionLike` (#EE416A / #FB7185) or error/warning colors.
enum SocoAccentPalette {
  indigo(
    dot: Color(0xFF2563EB),
    primary: Color(0xFF2563EB),
    accentTextDark: Color(0xFF60A5FA),
    softLight: Color(0xFFEDF3FF),
    softDark: Color(0x701E3A8A),
    contrastLabel: '5.17:1 AA',
    labelKey: 'settings.accent.indigo',
  ),
  ocean(
    dot: Color(0xFF0284C7),
    primary: Color(0xFF0369A1),
    accentTextDark: Color(0xFF38BDF8),
    softLight: Color(0xFFE0F2FE),
    softDark: Color(0x700C4A6E),
    contrastLabel: '5.93:1 AA',
    labelKey: 'settings.accent.ocean',
  ),
  emerald(
    dot: Color(0xFF059669),
    primary: Color(0xFF047857),
    accentTextDark: Color(0xFF4ADE80),
    softLight: Color(0xFFDCFCE7),
    softDark: Color(0x70064E3B),
    contrastLabel: '5.48:1 AA',
    labelKey: 'settings.accent.emerald',
  ),
  coral(
    dot: Color(0xFFEA580C),
    primary: Color(0xFFC2410C),
    accentTextDark: Color(0xFFFB923C),
    softLight: Color(0xFFFFEDD5),
    softDark: Color(0x707C2D12),
    contrastLabel: '5.18:1 AA',
    labelKey: 'settings.accent.coral',
  ),
  violet(
    dot: Color(0xFF7C3AED),
    primary: Color(0xFF7C3AED),
    accentTextDark: Color(0xFFA78BFA),
    softLight: Color(0xFFEDE9FE),
    softDark: Color(0x704C1D95),
    contrastLabel: '5.70:1 AA',
    labelKey: 'settings.accent.violet',
  );

  const SocoAccentPalette({
    required this.dot,
    required this.primary,
    required this.accentTextDark,
    required this.softLight,
    required this.softDark,
    required this.contrastLabel,
    required this.labelKey,
  });

  /// Swatch dot color shown in the palette selector.
  final Color dot;

  /// AA-verified fill/text color on light surfaces and white-text buttons.
  final Color primary;

  /// AA-verified accent text/icon color on dark OLED surfaces.
  final Color accentTextDark;

  /// Soft tinted background for light mode chips and selected rows.
  final Color softLight;

  /// Soft tinted background for dark mode chips and selected rows.
  final Color softDark;

  /// Measured WCAG contrast ratio label shown in DS-17a.
  final String contrastLabel;

  /// Localization key for the palette name.
  final String labelKey;

  Color textFor(Brightness brightness) =>
      brightness == Brightness.dark ? accentTextDark : primary;

  Color softFor(Brightness brightness) =>
      brightness == Brightness.dark ? softDark : softLight;
}

final ValueNotifier<SocoAccentPalette> accentPaletteNotifier =
    ValueNotifier<SocoAccentPalette>(SocoAccentPalette.indigo);

const accentStorageKey = 'soco.ui.accent';

SocoAccentPalette accentPaletteFromStorage(String? value) =>
    SocoAccentPalette.values.firstWhere(
      (palette) => palette.name == value,
      orElse: () => SocoAccentPalette.indigo,
    );

Future<void> loadAccentPalette(Api api) async {
  try {
    accentPaletteNotifier.value = accentPaletteFromStorage(
      await api.storage.read(key: accentStorageKey),
    );
  } catch (_) {
    accentPaletteNotifier.value = SocoAccentPalette.indigo;
  }
}

Future<void> setAccentPalette(Api api, SocoAccentPalette value) async {
  accentPaletteNotifier.value = value;
  try {
    await api.storage.write(key: accentStorageKey, value: value.name);
  } catch (_) {
    /* Preference stays for this session only. */
  }
}
