import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/sovo_tokens.dart';

/// The shared token source; `flutter test` runs from `mobile/`.
final Map<String, dynamic> _tokens =
    jsonDecode(File('../design/tokens/sovo.tokens.json').readAsStringSync())
        as Map<String, dynamic>;

Color _color(String hex) {
  final rgb = hex.substring(1, 7);
  final alpha = hex.length == 9 ? hex.substring(7) : 'FF';
  return Color(int.parse('$alpha$rgb', radix: 16));
}

void main() {
  test('generated palette matches the shared JSON in both modes', () {
    for (final (mode, palette) in [
      (
        'light',
        {
          'bg': SovoLight.bg,
          'surface': SovoLight.surface,
          'surface2': SovoLight.surface2,
          'line': SovoLight.line,
          'text': SovoLight.text,
          'text2': SovoLight.text2,
          'text3': SovoLight.text3,
          'accent': SovoLight.accent,
          'primary': SovoLight.primary,
          'onPrimary': SovoLight.onPrimary,
          'primarySoft': SovoLight.primarySoft,
          'onPrimarySoft': SovoLight.onPrimarySoft,
          'secondary': SovoLight.secondary,
          'bubbleIn': SovoLight.bubbleIn,
          'badge': SovoLight.badge,
          'like': SovoLight.like,
          'online': SovoLight.online,
          'success': SovoLight.success,
          'warning': SovoLight.warning,
          'danger': SovoLight.danger,
          'info': SovoLight.info,
          'elevatedShadow': SovoLight.elevatedShadow,
        },
      ),
      (
        'dark',
        {
          'bg': SovoDark.bg,
          'surface': SovoDark.surface,
          'surface2': SovoDark.surface2,
          'line': SovoDark.line,
          'text': SovoDark.text,
          'text2': SovoDark.text2,
          'text3': SovoDark.text3,
          'accent': SovoDark.accent,
          'primary': SovoDark.primary,
          'onPrimary': SovoDark.onPrimary,
          'primarySoft': SovoDark.primarySoft,
          'onPrimarySoft': SovoDark.onPrimarySoft,
          'secondary': SovoDark.secondary,
          'bubbleIn': SovoDark.bubbleIn,
          'badge': SovoDark.badge,
          'like': SovoDark.like,
          'online': SovoDark.online,
          'success': SovoDark.success,
          'warning': SovoDark.warning,
          'danger': SovoDark.danger,
          'info': SovoDark.info,
          'elevatedShadow': SovoDark.elevatedShadow,
        },
      ),
    ]) {
      final json = (_tokens['color'] as Map)[mode] as Map;
      expect(palette.keys.toSet(), json.keys.toSet(), reason: mode);
      for (final MapEntry(:key, :value) in palette.entries) {
        expect(value, _color(json[key] as String), reason: '$mode.$key');
      }
    }
    final light = (_tokens['gradient'] as Map)['light'] as Map;
    expect(
      SovoLight.bubbleOut.colors,
      (light['bubbleOut'] as List).map((v) => _color(v as String)).toList(),
    );
  });

  test('spacing, radius, sizes, type and motion match the shared JSON', () {
    Map<String, num> group(String name) =>
        ((_tokens[name] as Map).cast<String, num>());
    expect(group('space'), {
      '1': SovoSpace.s1,
      '2': SovoSpace.s2,
      '3': SovoSpace.s3,
      '4': SovoSpace.s4,
      '5': SovoSpace.s5,
      '6': SovoSpace.s6,
      '8': SovoSpace.s8,
    });
    expect(group('radius'), {
      'sm': SovoRadius.sm,
      'md': SovoRadius.md,
      'lg': SovoRadius.lg,
      'xl': SovoRadius.xl,
      'full': SovoRadius.full,
    });
    expect(group('control')['md'], SovoSize.control);
    expect(group('control')['touch'], SovoSize.touch);
    expect(group('icon'), {
      'sm': SovoSize.iconSm,
      'md': SovoSize.iconMd,
      'lg': SovoSize.iconLg,
    });
    expect(group('type'), {
      'caption': SovoText.caption,
      'label': SovoText.label,
      'body': SovoText.body,
      'subtitle': SovoText.subtitle,
      'section': SovoText.section,
      'page': SovoText.page,
      'display': SovoText.display,
    });
    expect(group('motion'), {
      'fast': SovoMotion.fast.inMilliseconds,
      'normal': SovoMotion.normal.inMilliseconds,
      'slow': SovoMotion.slow.inMilliseconds,
    });
  });
}
