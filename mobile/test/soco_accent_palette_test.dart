import 'package:soco/core/theme/sovo_palette.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/soco_accent_palette.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/settings/presentation/accent_palette_screen.dart';
import 'package:soco/localization.dart';
import 'package:soco/theme.dart';

void main() {
  tearDown(() => accentPaletteNotifier.value = SocoAccentPalette.indigo);

  test('DS-008 stored accent falls back to indigo', () {
    expect(accentPaletteFromStorage('ocean'), SocoAccentPalette.ocean);
    expect(accentPaletteFromStorage('emerald'), SocoAccentPalette.emerald);
    expect(accentPaletteFromStorage('coral'), SocoAccentPalette.coral);
    expect(accentPaletteFromStorage('violet'), SocoAccentPalette.violet);
    expect(accentPaletteFromStorage(null), SocoAccentPalette.indigo);
    expect(accentPaletteFromStorage('invalid'), SocoAccentPalette.indigo);
  });

  test('DS-008 light and dark themes adopt the selected palette', () {
    final light = buildSocoTheme(accent: SocoAccentPalette.ocean);
    final dark = buildSocoDarkTheme(accent: SocoAccentPalette.ocean);
    expect(light.colorScheme.primary, const Color(0xFF0369A1));
    expect(dark.colorScheme.primary, const Color(0xFF0369A1));
    expect(dark.colorScheme.secondary, const Color(0xFF38BDF8));
    expect(dark.colorScheme.error, SovoDark.like);
  });

  testWidgets('DS-008 screen selects a palette and resets to default', (
    tester,
  ) async {
    final api = DemoApi();
    await tester.pumpWidget(
      UiTranslations(
        messages: uiSourceMessages,
        locale: 'vi',
        child: MaterialApp(
          theme: buildSocoTheme(),
          home: AccentPaletteScreen(api: api),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('accent-palette-preview')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('accent-palette-ocean')));
    await tester.pumpAndSettle();
    expect(accentPaletteNotifier.value, SocoAccentPalette.ocean);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('accent-palette-reset')),
      120,
    );
    await tester.tap(find.byKey(const ValueKey('accent-palette-reset')));
    await tester.pumpAndSettle();
    expect(accentPaletteNotifier.value, SocoAccentPalette.indigo);
  });
}
