import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../theme.dart';
import 'soco_tokens.dart';

/// Shadcn shares the existing SocCO palette without replacing Material routes.
final socoShadTheme = ShadThemeData(
  brightness: Brightness.light,
  colorScheme: const ShadBlueColorScheme.light(
    background: socoCanvas,
    foreground: socoText,
    card: Colors.white,
    cardForeground: socoText,
    popover: Colors.white,
    popoverForeground: socoText,
    primary: socoBlue,
    primaryForeground: Colors.white,
    secondary: socoSoftBlue,
    secondaryForeground: socoText,
    muted: socoCanvas,
    mutedForeground: socoMuted,
    accent: socoSoftBlue,
    accentForeground: socoText,
    destructive: SocoTokens.danger,
    destructiveForeground: Colors.white,
    border: socoLine,
    input: socoLine,
    ring: socoBlue,
  ),
  radius: BorderRadius.circular(SocoTokens.radiusMd),
);
