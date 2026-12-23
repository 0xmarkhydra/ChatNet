import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/core/theme/soco_tokens.dart';
import 'package:soco/core/theme/sovo_tokens.dart';
import 'package:soco/theme.dart';

/// WCAG 2.x contrast ratio between two opaque colours.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + .05) / (lo + .05);
}

void main() {
  for (final colors in [SovoColors.light, SovoColors.dark]) {
    final mode = colors.isDark ? 'dark' : 'light';

    test('$mode text roles meet WCAG AA on every background', () {
      for (final (name, fg) in [
        ('text', colors.text),
        ('text2', colors.text2),
        ('text3', colors.text3),
        ('accent', colors.accent),
      ]) {
        for (final (bgName, bg) in [
          ('bg', colors.bg),
          ('surface', colors.surface),
          ('surface2', colors.surface2),
        ]) {
          expect(
            _contrast(fg, bg),
            greaterThanOrEqualTo(4.5),
            reason: '$mode $name on $bgName',
          );
        }
      }
      expect(
        _contrast(colors.onPrimary, colors.primary),
        greaterThanOrEqualTo(4.5),
        reason: '$mode onPrimary on primary',
      );
      expect(
        _contrast(colors.onPrimarySoft, colors.primarySoft),
        greaterThanOrEqualTo(4.5),
        reason: '$mode onPrimarySoft on primarySoft',
      );
    });
  }

  test('both themes carry the role colours', () {
    expect(buildSocoTheme().extension<SovoColors>(), SovoColors.light);
    expect(buildSocoDarkTheme().extension<SovoColors>(), SovoColors.dark);
  });

  test('older names point at the single token source', () {
    expect(socoBlue, SovoColors.light.primary);
    expect(socoLine, SovoColors.light.line);
    expect(socoMuted, SovoColors.light.text2);
    expect(SocoDarkColors.canvas, SovoColors.dark.bg);
    expect(SocoDarkColors.surface, SovoColors.dark.surface);
    expect(SocoDarkColors.ink, SovoColors.dark.text);
    expect(SocoDarkColors.accentText, SovoColors.dark.accent);
    expect(SocoTokens.space4, SovoSpace.s4);
    expect(SocoTokens.radiusLg, SovoRadius.lg);
    expect(SocoTokens.body, SovoText.body);
    expect(SocoTokens.touch, SovoSize.touch);
    expect(socoButtonLabel, sovoButtonLabel);
  });

  test('role colours animate between light and dark', () {
    final mid = SovoColors.light.lerp(SovoColors.dark, .5);
    expect(mid.bg, Color.lerp(SovoColors.light.bg, SovoColors.dark.bg, .5));
    expect(SovoColors.light.lerp(SovoColors.dark, 1).isDark, isTrue);
  });

  testWidgets('text styles follow the current theme', (tester) async {
    late TextStyle light, dark;
    Widget probe(ThemeData theme, void Function(TextStyle) out) => MaterialApp(
      theme: theme,
      home: Builder(
        builder: (context) {
          out(SovoText.secondary(context));
          return const SizedBox();
        },
      ),
    );
    await tester.pumpWidget(probe(buildSocoTheme(), (s) => light = s));
    await tester.pumpWidget(probe(buildSocoDarkTheme(), (s) => dark = s));
    // MaterialApp animates between themes; read the settled one.
    await tester.pumpAndSettle();
    expect(light.color, SovoColors.light.text2);
    expect(dark.color, SovoColors.dark.text2);
    expect(light.fontFamily, kSovoFontFamily);
    expect(light.fontSize, SovoText.body);
  });
}
