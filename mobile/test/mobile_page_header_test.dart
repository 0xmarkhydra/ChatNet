import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/core/widgets/mobile_page_header.dart';

void main() {
  for (final width in [320.0, 740.0, 1024.0]) {
    testWidgets('Profile actions open and close at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(SocoApp(api: DemoApi()));
      await tester.pumpAndSettle();

      Finder key(String name) => find.byKey(ValueKey(name));
      Future<void> tap(Finder target) async {
        expect(target.hitTestable(), findsOneWidget);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(key('nav-profile'));
      final qr = find.byWidgetPredicate(
        (widget) =>
            widget is IconButton &&
            widget.onPressed != null &&
            widget.icon is AppIcon &&
            (widget.icon as AppIcon).icon == Icons.qr_code_2_rounded,
      );
      await tap(qr);
      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      Navigator.of(tester.element(dialog)).pop();
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);

      if (width <= 760) {
        await tap(key('header-search-open'));
        expect(key('shell-global-search'), findsOneWidget);
        await tap(key('header-search-close'));
        expect(key('shell-global-search'), findsNothing);
      }
      await tap(key('profile-settings-open'));
      await tap(key('profile-back'));
      expect(key('profile-settings-open').hitTestable(), findsOneWidget);
    });
  }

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
          // Chat's quick-create is the one filled primary action; every
          // other header action shares the neutral style.
          if (button.key != const ValueKey('quick-create')) {
            expect(
              button.style,
              same(MobilePageHeader.actionStyle),
              reason: destination,
            );
          }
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
