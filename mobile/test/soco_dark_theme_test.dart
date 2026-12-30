import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/widgets/soco_nav_icons.dart';
import 'package:soco/core/theme/soco_accent_palette.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/presentation/mobile_shell_state.dart';
import 'package:soco/presentation/soco_bottom_navigation.dart';
import 'package:soco/theme.dart';

double contrast(Color first, Color second) {
  final a = first.computeLuminance();
  final b = second.computeLuminance();
  return a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
}

void main() {
  test('DS-007 uses the FigCraft OLED background and semantic colors', () {
    final dark = buildSocoDarkTheme();
    final light = buildSocoTheme();

    expect(dark.brightness, Brightness.dark);
    expect(light.brightness, Brightness.light);
    expect(dark.scaffoldBackgroundColor, const Color(0xFF080D1A));
    expect(dark.colorScheme.surface, const Color(0xFF121B30));
    expect(dark.colorScheme.surfaceContainer, const Color(0xFF192644));
    expect(dark.colorScheme.outlineVariant, const Color(0xFF23314E));
    expect(dark.colorScheme.onSurface, const Color(0xFFF4F7FC));
    expect(dark.colorScheme.onSurfaceVariant, const Color(0xFFA1B2CA));
    expect(dark.colorScheme.secondary, const Color(0xFF60A5FA));
  });

  test('DS-011 dark text and normal button labels meet AA', () {
    final theme = buildSocoDarkTheme();
    final scheme = theme.colorScheme;
    for (final surface in [scheme.surface, scheme.surfaceContainer]) {
      for (final ink in [
        scheme.onSurface,
        scheme.onSurfaceVariant,
        scheme.secondary,
        SocoDarkColors.reactionLike,
        SocoDarkColors.greenText,
        SocoDarkColors.emeraldText,
        SocoDarkColors.orangeText,
      ]) {
        expect(contrast(ink, surface), greaterThanOrEqualTo(4.5));
      }
    }
    final button = theme.filledButtonTheme.style!;
    expect(
      contrast(
        button.foregroundColor!.resolve({})!,
        button.backgroundColor!.resolve({})!,
      ),
      greaterThanOrEqualTo(4.5),
    );
  });

  test('dark outlined buttons are readable and match the light shape', () {
    for (final accent in SocoAccentPalette.values) {
      final theme = buildSocoDarkTheme(accent: accent);
      final style = theme.outlinedButtonTheme.style!;
      for (final surface in [
        theme.scaffoldBackgroundColor,
        theme.colorScheme.surface,
      ]) {
        expect(
          contrast(style.foregroundColor!.resolve({})!, surface),
          greaterThanOrEqualTo(4.5),
          reason: '$accent',
        );
      }
      expect(style.side!.resolve({})!.color, SocoDarkColors.line);
      final light = buildSocoTheme().outlinedButtonTheme.style!;
      expect(style.shape!.resolve({}), light.shape!.resolve({}));
      expect(style.minimumSize!.resolve({}), light.minimumSize!.resolve({}));
    }
  });

  test('filled and icon buttons match light geometry in dark mode', () {
    for (final accent in SocoAccentPalette.values) {
      final light = buildSocoTheme(accent: accent);
      final dark = buildSocoDarkTheme(accent: accent);
      for (final (lightStyle, darkStyle) in [
        (light.filledButtonTheme.style!, dark.filledButtonTheme.style!),
        (light.iconButtonTheme.style!, dark.iconButtonTheme.style!),
      ]) {
        expect(darkStyle.shape!.resolve({}), lightStyle.shape!.resolve({}));
      }
    }
  });

  test('dialogs sit on the card colour with readable text buttons', () {
    for (final accent in SocoAccentPalette.values) {
      for (final (theme, colors) in [
        (buildSocoTheme(accent: accent), SovoColors.light),
        (buildSocoDarkTheme(accent: accent), SovoColors.dark),
      ]) {
        final ground = theme.dialogTheme.backgroundColor!;
        expect(ground, colors.surface);
        expect(ground, theme.bottomSheetTheme.backgroundColor);
        final ink =
            theme.textButtonTheme.style?.foregroundColor?.resolve({}) ??
            theme.colorScheme.primary;
        expect(
          contrast(ink, ground),
          greaterThanOrEqualTo(4.5),
          reason: '$accent',
        );
      }
    }
  });

  testWidgets('DS-007 Material accepts the dark ThemeData without a filter', (
    tester,
  ) async {
    const canvas = Key('dark-canvas');
    const input = Key('dark-input');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSocoTheme(),
        darkTheme: buildSocoDarkTheme(),
        themeMode: ThemeMode.dark,
        home: Scaffold(
          key: canvas,
          body: Column(
            children: [
              const TextField(key: input),
              FilledButton(onPressed: () {}, child: const Text('Confirm')),
            ],
          ),
        ),
      ),
    );
    final context = tester.element(find.byKey(canvas));
    expect(Theme.of(context).brightness, Brightness.dark);
    expect(find.byType(ColorFiltered), findsNothing);
    final field = tester.widget<InputDecorator>(find.byType(InputDecorator));
    expect(field.decoration.fillColor, SocoDarkColors.surfaceSoft);
    final button = tester.getSize(find.byType(FilledButton));
    expect(button.width, greaterThanOrEqualTo(44));
    expect(button.height, greaterThanOrEqualTo(44));
    expect(tester.takeException(), isNull);
  });

  testWidgets('DS-007 OLED Wave Nav uses FigCraft colors and has five tabs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SocoTab? chosen;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSocoDarkTheme(),
        home: Scaffold(
          bottomNavigationBar: SocoBottomNavigationBar(
            selected: SocoTab.chat,
            onSelected: (tab) => chosen = tab,
            unreadTotal: 1,
          ),
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey('nav-capsule')),
      paints..path(color: SocoDarkColors.surface),
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is SocoNavIcon && widget.color == SocoDarkColors.muted,
      ),
      // Contacts, Explore and Feed; Profile shows the account avatar.
      findsNWidgets(3),
    );
    const key = ValueKey('nav-discover');
    expect(tester.getSize(find.byKey(key)).height, greaterThanOrEqualTo(44));
    await tester.tap(find.byKey(key));
    expect(chosen, SocoTab.discover);
    expect(tester.takeException(), isNull);
  });
}
