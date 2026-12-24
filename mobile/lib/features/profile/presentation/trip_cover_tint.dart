import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/theme/sovo_colors.dart';

/// WCAG contrast ratio of two opaque colours.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + .05) / (lo + .05);
}

/// The colour most of a picture is made of, from its RGBA bytes: the
/// busiest hue among pixels with real colour in them, averaged. Null for a
/// picture that is mostly grey, black or white.
Color? dominantCoverColour(Uint8List rgba) {
  const bins = 12;
  final weight = List<double>.filled(bins, 0);
  final red = List<double>.filled(bins, 0);
  final green = List<double>.filled(bins, 0);
  final blue = List<double>.filled(bins, 0);
  var pixels = 0;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    if (rgba[i + 3] < 128) continue;
    pixels++;
    final r = rgba[i] / 255, g = rgba[i + 1] / 255, b = rgba[i + 2] / 255;
    final hsv = HSVColor.fromColor(
      Color.from(alpha: 1, red: r, green: g, blue: b),
    );
    // Photos of sea and sky are often only faintly coloured, so a light
    // cast still counts; true greys and near black or white do not.
    if (hsv.saturation < .1 || hsv.value < .15 || hsv.value > .98) continue;
    final w = hsv.saturation * hsv.value;
    final bin = (hsv.hue / (360 / bins)).floor() % bins;
    weight[bin] += w;
    red[bin] += r * w;
    green[bin] += g * w;
    blue[bin] += b * w;
  }
  var best = 0;
  for (var i = 1; i < bins; i++) {
    if (weight[i] > weight[best]) best = i;
  }
  // Too little colour to call it the picture's colour.
  if (pixels == 0 || weight[best] < pixels * .015) return null;
  final w = weight[best];
  return Color.from(
    alpha: 1,
    red: red[best] / w,
    green: green[best] / w,
    blue: blue[best] / w,
  );
}

/// [colour] made lighter or darker, keeping its hue, until [on] reads on
/// it (or it reads on [on]) at [ratio].
Color readableAgainst(Color colour, Color on, {double ratio = 4.5}) {
  var hsl = HSLColor.fromColor(colour);
  // Lighter than the other colour means move up, otherwise down.
  final up = colour.computeLuminance() > on.computeLuminance();
  for (var i = 0; i < 60 && contrastRatio(hsl.toColor(), on) < ratio; i++) {
    final next = (hsl.lightness + (up ? .015 : -.015)).clamp(0.0, 1.0);
    if (next == hsl.lightness) break;
    hsl = hsl.withLightness(next);
  }
  return hsl.toColor();
}

/// [base] with its primary roles taken from the cover colour [tint]. Every
/// pair a screen draws stays at AA: white on the button, the accent on the
/// page, and its text on the soft fill.
SovoColors tintedSovo(SovoColors base, Color tint) {
  final hsl = HSLColor.fromColor(tint);
  // Keep greyish covers from turning muddy and loud ones from glowing.
  final seed = hsl
      .withSaturation(hsl.saturation.clamp(.45, .85))
      .withLightness(hsl.lightness.clamp(.3, .6))
      .toColor();
  final primary = readableAgainst(seed, base.onPrimary);
  final accent = readableAgainst(seed, base.surface);
  final soft = Color.alphaBlend(
    primary.withValues(alpha: base.isDark ? .26 : .14),
    base.surface,
  );
  return base.copyWith(
    primary: primary,
    accent: accent,
    primarySoft: soft,
    onPrimarySoft: readableAgainst(accent, soft),
  );
}

/// Cover colours already worked out, by cover key; null for covers that
/// have none to give.
final _tints = <String, Color?>{};

@visibleForTesting
void clearCoverTints() => _tints.clear();

/// The dominant colour of [image], read from a 24 x 24 copy. Null when the
/// picture fails to load or has no clear colour.
Future<Color?> coverTint(String key, ImageProvider image) async {
  if (_tints.containsKey(key)) return _tints[key];
  final small = ResizeImage(
    image,
    width: 24,
    height: 24,
    policy: ResizeImagePolicy.exact,
  );
  final done = Completer<ui.Image?>();
  final stream = small.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      if (!done.isCompleted) done.complete(info.image.clone());
      info.dispose();
    },
    onError: (_, _) {
      if (!done.isCompleted) done.complete(null);
    },
  );
  stream.addListener(listener);
  ui.Image? picture;
  try {
    // No timer: a picture that never loads leaves the page in app colours,
    // and the image cache reports failures through onError.
    picture = await done.future;
  } finally {
    stream.removeListener(listener);
  }
  if (picture == null) return null;
  try {
    final bytes = await picture.toByteData(format: ui.ImageByteFormat.rawRgba);
    final tint = bytes == null
        ? null
        : dominantCoverColour(bytes.buffer.asUint8List());
    return _tints[key] = tint;
  } finally {
    picture.dispose();
  }
}
