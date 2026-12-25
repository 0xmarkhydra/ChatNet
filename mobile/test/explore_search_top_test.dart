import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

void main() {
  testWidgets('Explore search moves to the top of the header like Chat', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();

    Finder key(String name) => find.byKey(ValueKey(name));

    // Where Chat puts its opened search box.
    await tester.tap(key('header-search-open').hitTestable());
    await tester.pumpAndSettle();
    final chatTop = tester.getTopLeft(key('shell-global-search')).dy;
    await tester.tap(key('header-search-close'));
    await tester.pumpAndSettle();

    await tester.tap(key('nav-discover').hitTestable());
    await tester.pumpAndSettle();
    final search = key('explore-compact-search');
    final resting = tester.getRect(search);
    expect(key('explore-search-close'), findsNothing);

    await tester.tap(search);
    await tester.pumpAndSettle();
    final top = tester.getRect(search);
    expect(top.top, lessThan(resting.top));
    expect((top.top - chatTop).abs(), lessThanOrEqualTo(4));
    expect(key('explore-search-close').hitTestable(), findsOneWidget);
    final field = tester.widget<TextField>(search);
    expect(field.focusNode!.hasFocus, isTrue);

    // Typing keeps the box on top, and the back action restores the header.
    await tester.enterText(search, 'Hội An');
    await tester.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(tester.getRect(search).top, top.top);

    await tester.tap(key('explore-search-close'));
    await tester.pumpAndSettle();
    expect(key('explore-search-close'), findsNothing);
    expect(tester.getRect(search), resting);
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
