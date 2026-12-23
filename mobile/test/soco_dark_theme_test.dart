import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/core/widgets/soco_nav_icons.dart';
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
    // The dark Material theme is built from the Sovo dark roles.
    expect(dark.scaffoldBackgroundColor, SovoDark.bg);
    expect(dark.colorScheme.surface, SovoDark.surface);
    expect(dark.colorScheme.surfaceContainer, SovoDark.surface2);
    expect(dark.colorScheme.outlineVariant, SovoDark.line);
    expect(dark.colorScheme.onSurface, SovoDark.text);
    expect(dark.colorScheme.onSurfaceVariant, SovoDark.text2);
    expect(dark.colorScheme.secondary, SovoDark.accent);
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

  testWidgets('DS-007 OLED dock uses FigCraft colors and keeps five tabs', (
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
            compact: true,
          ),
        ),
      ),
    );
    final capsule = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('nav-capsule')),
    );
    final decoration = capsule.decoration as BoxDecoration;
    expect(decoration.color, const Color(0xDB0F172A));
    expect(
      find.byWidgetPredicate(
        (widget) =>
            (widget is SocoNavIcon &&
                widget.color == SocoDarkColors.navMuted) ||
            (widget is AppIcon && widget.color == SocoDarkColors.navMuted),
      ),
      findsNWidgets(3),
    );
    const key = ValueKey('nav-discover');
    expect(tester.getSize(find.byKey(key)).height, greaterThanOrEqualTo(44));
    await tester.tap(find.byKey(key));
    expect(chosen, SocoTab.discover);
    expect(tester.takeException(), isNull);
  });
}
