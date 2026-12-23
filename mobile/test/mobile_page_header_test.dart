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
    testWidgets('FigCraft headers keep actions accessible at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(SocoApp(api: DemoApi()));
      await tester.pumpAndSettle();

      Finder key(String id) => find.byKey(ValueKey(id));
      for (final (destination, action, height) in [
        ('nav-chat', 'header-notifications', 170.0),
        ('header-contacts', 'contacts-search-open', null),
        ('nav-feed', 'feed-communities-toggle', 112.0),
        ('nav-profile', 'profile-settings-open', 60.0),
        ('nav-travel', 'journey-header-card', 60.0),
        ('nav-discover', 'explore-compact-search', 112.0),
        ('explore-market', 'market-header-cart', 60.0),
      ]) {
        await tester.tap(key(destination).hitTestable());
        await tester.pumpAndSettle();
        expect(
          find.byType(MobilePageHeader),
          findsOneWidget,
          reason: destination,
        );
        final header = key('web-appbar');
        if (height != null) {
          expect(header, findsOneWidget, reason: destination);
          expect(
            tester.getSize(header),
            Size(width, height),
            reason: destination,
          );
          expect(tester.getTopLeft(header).dy, 0, reason: destination);
        }
        final target = key(action).hitTestable();
        expect(target, findsOneWidget, reason: action);
        expect(
          tester.getSize(target).shortestSide,
          greaterThanOrEqualTo(44),
          reason: action,
        );
        expect(tester.takeException(), isNull);
      }
    });
  }
}
