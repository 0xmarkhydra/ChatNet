import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/core/widgets/mobile_page_header.dart';
import 'package:soco/core/widgets/sky_app_bar.dart';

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
            (widget.icon as AppIcon).icon == LucideIcons.qrCode,
      );
      await tap(qr);
      final qrPage = find.byType(QrImageView);
      expect(qrPage, findsOneWidget);
      Navigator.of(tester.element(qrPage)).pop();
      await tester.pumpAndSettle();
      expect(qrPage, findsNothing);

      if (width <= 760) {
        await tap(key('header-search-open'));
        expect(key('shell-global-search'), findsOneWidget);
        await tap(key('header-search-close'));
        expect(key('shell-global-search'), findsNothing);
      }
      await tap(key('profile-settings-open'));
      await tap(key('profile-back'));
      expect(key('profile-settings-open').hitTestable(), findsOneWidget);
      // The trips tab is ready at once; let the posts behind it load.
      await tester.pump(const Duration(milliseconds: 200));
    });
  }

  for (final size in const [Size(320, 568), Size(390, 640), Size(390, 844)]) {
    testWidgets('Search sits at one place on four tabs at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(SocoApp(api: DemoApi()));
      await tester.pumpAndSettle();
      for (final (destination, search) in [
        ('nav-chat', 'header-search-open'),
        ('nav-contacts', 'contacts-search-open'),
        ('nav-discover', 'explore-compact-search'),
        ('nav-feed', 'header-search-open'),
      ]) {
        await tester.tap(find.byKey(ValueKey(destination)).hitTestable());
        await tester.pumpAndSettle();
        final box = find.byKey(ValueKey(search)).hitTestable();
        expect(box, findsOneWidget, reason: destination);
        expect(
          tester.getRect(box),
          Rect.fromLTWH(
            16,
            164,
            size.width - 32,
            MobilePageHeader.searchHeight,
          ),
          reason: destination,
        );
        expect(tester.takeException(), isNull, reason: destination);
      }
      // Profile has no search box, only the search action in its bar.
      await tester.tap(find.byKey(const ValueKey('nav-profile')).hitTestable());
      await tester.pumpAndSettle();
      expect(find.byType(MobileHeaderSearchPrompt).hitTestable(), findsNothing);
      expect(
        find.byKey(const ValueKey('header-search-open')).hitTestable(),
        findsOneWidget,
      );
      // The trips tab is ready at once; let the posts behind it load.
      await tester.pump(const Duration(milliseconds: 200));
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
        ('nav-chat', 'header-notifications', 208.0),
        ('nav-contacts', 'contacts-search-open', null),
        ('nav-feed', 'feed-communities-toggle', 208.0),
        ('nav-profile', 'profile-settings-open', 52.0),
        ('nav-discover', 'explore-compact-search', 208.0),
        ('explore-market', 'market-header-cart', null),
      ]) {
        await tester.tap(key(destination).hitTestable());
        await tester.pumpAndSettle();
        expect(
          // The market is a sub-screen of Explore, so it has a back button.
          find.byType(
            destination == 'explore-market' ? SkyAppBar : MobilePageHeader,
          ),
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
          // A wide search box may be a little shorter than an icon button.
          greaterThanOrEqualTo(
            const {
                  'explore-compact-search',
                  'contacts-search-open',
                }.contains(action)
                ? MobilePageHeader.searchHeight
                : 44,
          ),
          reason: action,
        );
        expect(tester.takeException(), isNull);
      }
    });
  }
}
