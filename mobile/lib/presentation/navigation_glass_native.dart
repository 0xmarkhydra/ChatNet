import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

// Native equivalent of frontend/src/styles/bottom-nav-glass.css.
Widget navigationGlass() {
  final radius = BorderRadius.circular(28);
  return DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: radius,
      boxShadow: const [
        BoxShadow(
          color: Color(0x1F111827),
          blurRadius: 22,
          offset: Offset(0, 6),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.compose(
          outer: const ColorFilter.matrix([
            1.27545,
            -.25025,
            -.02520,
            0,
            0,
            -.07455,
            1.09975,
            -.02520,
            0,
            0,
            -.07455,
            -.25025,
            1.32480,
            0,
            0,
            0,
            0,
            0,
            1,
            0,
          ]),
          inner: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0x52FFFFFF),
            borderRadius: radius,
            border: Border.all(color: const Color(0x73FFFFFF)),
          ),
        ),
      ),
    ),
  );
}
