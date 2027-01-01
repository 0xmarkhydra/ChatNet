import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

void main() {
  for (final size in [const Size(390, 844), const Size(1200, 800)]) {
    testWidgets(
      'chat interpretation has no floating shortcut at ${size.width}',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(SocoApp(api: DemoApi()));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('global-interpretation-shortcut')),
          findsNothing,
        );
        await tester.tap(
          find.byKey(const ValueKey('header-interpretation')).hitTestable(),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('ambient-interpretation-screen')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('live-close')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('ambient-interpretation-screen')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
