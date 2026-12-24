import 'package:flutter/material.dart';

/// Gradient behind a text post; null for the default, unknown or `none`.
BoxDecoration? postBackgroundDecoration(String name) {
  const gradients = <String, List<Color>>{
    'violet': [Color(0xFF536BE9), Color(0xFFAD52D5)],
    'blue': [Color(0xFF1D70E9), Color(0xFF19BAD1)],
    'sunset': [Color(0xFFEC668F), Color(0xFFFEAE5E)],
    'mint': [Color(0xFF0D9488), Color(0xFF5BAA99)],
    'night': [Color(0xFF121D3D), Color(0xFF49527C)],
  };
  final colors = gradients[name];
  if (colors == null) return null;
  return BoxDecoration(
    borderRadius: BorderRadius.circular(16),
    gradient: LinearGradient(colors: colors),
  );
}
