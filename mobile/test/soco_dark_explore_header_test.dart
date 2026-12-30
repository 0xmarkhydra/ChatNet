import 'package:soco/core/theme/sovo_palette.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/core/widgets/sky_scene.dart';
import 'package:soco/demo.dart';
import 'package:soco/explore_screen.dart';
import 'package:soco/theme.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('DM-03 Explore header search and palette, dark: $dark', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? buildSocoDarkTheme() : buildSocoTheme(),
          home: ExploreScreen(api: DemoApi(), query: ''),
        ),
      );
      for (var step = 0; step < 8; step++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.pumpAndSettle();
      final title = find
          .descendant(
            of: find.byKey(const ValueKey('web-appbar')),
            matching: find.text('Khám phá'),
          )
          .first;
      // The scene behind the header looks the same in both modes.
      expect(tester.widget<Text>(title).style!.color, SkyColors.ink);
      final search = find.byKey(const ValueKey('explore-compact-search'));
      expect(tester.getSize(search).height, 40);
      expect(
        tester.widget<TextField>(search).decoration!.fillColor,
        dark ? SovoDark.surface : Colors.white,
      );
      expect(find.byKey(const ValueKey('explore-search')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }
}
