import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/feed/presentation/widgets/soco_collapsed_feed_navigation.dart';
import 'package:soco/core/widgets/soco_nav_icons.dart';
import 'package:soco/profile_screen.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('DM-04 collapsed dock stroke and expand, dark: $dark', (
      tester,
    ) async {
      var expanded = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? buildSocoDarkTheme() : buildSocoTheme(),
          home: Scaffold(
            body: SocoCollapsedFeedNavigation(onExpand: () => expanded++),
          ),
        ),
      );
      final icon = tester.widget<SocoNavIcon>(find.byType(SocoNavIcon));
      expect(icon.color, dark ? SocoDarkColors.accentText : socoBlue);
      await tester.tap(find.byType(InkWell));
      expect(expanded, 1);
    });

    testWidgets('DM-05 profile solid search topbar, dark: $dark', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = DemoApi();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiProvider.overrideWithValue(api)],
          child: MaterialApp(
            theme: dark ? buildSocoDarkTheme() : buildSocoTheme(),
            home: Scaffold(
              body: ProfileScreen(
                api: api,
                onLogout: () async {},
                onConnect: (_) {},
                onLocaleChanged: (_) {},
                headerSearch: const SizedBox(
                  key: ValueKey('fake-profile-search'),
                ),
              ),
            ),
          ),
        ),
      );
      const key = ValueKey('profile-appearance-topbar');
      for (
        var step = 0;
        step < 12 && find.byKey(key).evaluate().isEmpty;
        step++
      ) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      final canvas = dark ? SocoDarkColors.canvas : socoCanvas;
      expect(
        find.descendant(
          of: find.byKey(key),
          matching: find.byWidgetPredicate(
            (widget) => widget is ColoredBox && widget.color == canvas,
          ),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('fake-profile-search')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }
}
