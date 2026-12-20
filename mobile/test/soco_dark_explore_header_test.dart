import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/core/widgets/app_icon.dart';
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
      var searches = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? buildSocoDarkTheme() : buildSocoTheme(),
          home: Scaffold(
            body: ExploreScreen(
              api: DemoApi(),
              query: '',
              onSearchRequested: () => searches++,
            ),
          ),
        ),
      );
      for (var step = 0; step < 8; step++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.pumpAndSettle();
      final search = find.byKey(const ValueKey('explore-search'));
      final icon = tester.widget<AppIcon>(
        find.descendant(of: search, matching: find.byType(AppIcon)),
      );
      expect(icon.color, dark ? SocoDarkColors.accentText : socoBlue);
      expect(tester.getSize(search), const Size.square(44));
      await tester.tap(search);
      expect(searches, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }
}
