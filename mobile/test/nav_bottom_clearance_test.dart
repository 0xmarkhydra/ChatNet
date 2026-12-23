import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/presentation/soco_nav_clearance.dart';
import 'package:soco/profile_screen.dart';

void main() {
  testWidgets('pages on phones end clear of the floating navigation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 600));
    }

    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await settle();

    final dock = find.byKey(const ValueKey('floating-navigation'));
    expect(dock, findsOneWidget);
    final covered = 844 - tester.getTopLeft(dock).dy;
    final needed = covered + kSocoDockBreathingRoom;
    expect(
      find.byKey(const ValueKey('floating-navigation-scrim')),
      findsOneWidget,
    );

    double listEnd(String key) =>
        (tester.widget<ListView>(find.byKey(ValueKey(key))).padding!
                as EdgeInsets)
            .bottom;

    await tester.tap(find.byKey(const ValueKey('nav-discover')));
    await settle();
    expect(listEnd('explore-compact-all'), greaterThanOrEqualTo(needed));

    // Market opens from the Discover shortcut.
    await tester.tap(find.text('Chợ').hitTestable().first);
    await settle();
    expect(listEnd('market-products-list'), greaterThanOrEqualTo(needed));

    await tester.tap(find.byKey(const ValueKey('nav-profile')));
    await settle();
    final profile = find.byType(ProfileScreen);
    expect(
      SocoNavClearance.of(tester.element(profile)),
      greaterThanOrEqualTo(needed),
    );
    final scroll = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.descendant(
              of: profile,
              matching: find.byType(CustomScrollView),
            ),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    for (var i = 0; i < 3; i++) {
      scroll.position.jumpTo(scroll.position.maxScrollExtent);
      await settle();
    }
    expect(
      find.descendant(
        of: profile,
        matching: find.byWidgetPredicate(
          (w) => w is SizedBox && (w.height ?? 0) >= needed,
        ),
      ),
      findsWidgets,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('wide layouts keep only the normal end padding', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('floating-navigation')), findsNothing);
    final shell = find.byType(SocoNavClearance);
    expect(tester.widget<SocoNavClearance>(shell).bottom, 0);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}
