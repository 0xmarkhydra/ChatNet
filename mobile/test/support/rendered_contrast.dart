import 'dart:ui' as ui;

import 'package:flutter/material.dart';

Future<double> renderedContrast(
  Color foreground,
  Color background,
  ColorFilter? filter,
) async {
  final ink = Color.alphaBlend(foreground, background);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  for (final (x, color) in [(0.0, ink), (1.0, background)]) {
    canvas.drawRect(
      Rect.fromLTWH(x, 0, 1, 1),
      Paint()
        ..color = color
        ..colorFilter = filter,
    );
  }
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(2, 1);
    try {
      final rgba = (await image.toByteData())!;
      Color sample(int offset) => Color.fromARGB(
        rgba.getUint8(offset + 3),
        rgba.getUint8(offset),
        rgba.getUint8(offset + 1),
        rgba.getUint8(offset + 2),
      );
      final a = sample(0).computeLuminance();
      final b = sample(4).computeLuminance();
      return a >= b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}
