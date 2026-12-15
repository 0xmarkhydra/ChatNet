import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/core/widgets/mobile_page_header.dart';

void main() {
  for (final width in [320.0, 390.0]) {
    testWidgets('Mobile headers share one toolbar at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(SocoApp(api: DemoApi()));
      await tester.pumpAndSettle();

      final header = find.byKey(const ValueKey('web-appbar'));
      for (final destination in [
        'nav-chat',
        'nav-contacts',
        'nav-feed',
        'nav-profile',
        'nav-market',
        'market-header-explore',
      ]) {
        await tester.tap(find.byKey(ValueKey(destination)));
        await tester.pumpAndSettle();
        expect(header, findsOneWidget, reason: destination);
        expect(tester.getSize(header), Size(width, 52), reason: destination);
        expect(tester.getTopLeft(header).dy, 0, reason: destination);
        final buttons = find.descendant(
          of: header,
          matching: find.byType(IconButton),
        );
        expect(buttons, findsWidgets, reason: destination);
        for (final button in tester.widgetList<IconButton>(buttons)) {
          expect(
            button.style,
            same(MobilePageHeader.actionStyle),
            reason: destination,
          );
          expect(
            tester.getSize(find.byWidget(button)),
            const Size.square(44),
            reason: destination,
          );
        }
      }
    });
  }
}
