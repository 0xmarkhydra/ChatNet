import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../theme.dart';
import 'sovo_hues.dart';
import 'soco_tokens.dart';

/// Shadcn shares the existing Sovo palette without replacing Material routes.
final socoShadTheme = ShadThemeData(
  brightness: Brightness.light,
  colorScheme: const ShadBlueColorScheme.light(
    background: SovoHues.canvas,
    foreground: SovoHues.navy,
    card: Colors.white,
    cardForeground: SovoHues.navy,
    popover: Colors.white,
    popoverForeground: SovoHues.navy,
    primary: SovoHues.blue600,
    primaryForeground: Colors.white,
    secondary: SovoHues.softBlue,
    secondaryForeground: SovoHues.navy,
    muted: SovoHues.canvas,
    mutedForeground: SovoHues.inkMuted,
    accent: SovoHues.softBlue,
    accentForeground: SovoHues.navy,
    destructive: SocoTokens.danger,
    destructiveForeground: Colors.white,
    border: SovoHues.line,
    input: SovoHues.line,
    ring: SovoHues.blue600,
  ),
  radius: BorderRadius.circular(SocoTokens.radiusMd),
);
