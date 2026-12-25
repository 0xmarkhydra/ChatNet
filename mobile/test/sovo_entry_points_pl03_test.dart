import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
import 'package:soco/app.dart';
import 'package:soco/presentation/profile_timeline.dart';

void main() {
  testWidgets('PL-03a chat header has no Khám phá duplicate', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('header-explore')), findsNothing);
    // Live interpretation opens from the floating button, not the header.
    expect(find.byKey(const ValueKey('header-interpretation')), findsNothing);
    final interpretation = find.byKey(
      const ValueKey('global-interpretation-shortcut'),
    );
    expect(interpretation.hitTestable(), findsOneWidget);
    await tester.tap(interpretation);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ambient-interpretation-screen')),
      findsOneWidget,
    );
  });

  testWidgets('PL-03b market is entered from the Khám phá quick tiles', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-discover')).hitTestable());
    await tester.pumpAndSettle();

    final tiles = find.byKey(const ValueKey('explore-quick-tiles'));
    expect(tiles, findsOneWidget);
    for (final key in [
      'explore-map-shortcut',
      'explore-communities',
      'explore-market',
      'explore-saved',
    ]) {
      final tile = find.descendant(
        of: tiles,
        matching: find.byKey(ValueKey(key)),
      );
      expect(tile, findsOneWidget, reason: key);
      expect(tester.getSize(tile).height, greaterThanOrEqualTo(44));
    }
    await tester.tap(find.byKey(const ValueKey('explore-market')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('market-header-explore')), findsNothing);
    expect(find.byKey(const ValueKey('market-header-cart')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Đã lưu tile opens the saved posts view', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-discover')).hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('explore-saved')));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) => widget is ProfileTimeline && widget.savedOnly,
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
