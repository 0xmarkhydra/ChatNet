import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/explore_screen.dart';

void main() {
  testWidgets('compact primary tabs show one usable header and dock', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();

    const headerControls = {
      'chat': 'header-notifications',
      'contacts': 'contacts-search-open',
      'discover': 'explore-map',
      'feed': 'header-search-open',
      'profile': 'profile-settings-open',
    };
    for (final entry in headerControls.entries) {
      await tester.tap(find.byKey(ValueKey('nav-${entry.key}')).hitTestable());
      await tester.pumpAndSettle();

      final header = find.byKey(const ValueKey('web-appbar'));
      final control = find.byKey(ValueKey(entry.value)).hitTestable();
      final dock = find.byKey(const ValueKey('bottom-navigation'));
      expect(control, findsOneWidget, reason: 'usable ${entry.key} header');
      expect(dock, findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('nav-capsule'))),
        const Size(358, 64),
      );
      expect(find.byKey(const ValueKey('header-explore')), findsNothing);
      expect(
        find
            .byKey(const ValueKey('global-interpretation-shortcut'))
            .hitTestable(),
        // The floating interpreter button sits over every tab but Profile.
        entry.key == 'profile' ? findsNothing : findsOneWidget,
      );
      expect(find.byKey(const ValueKey('nav-profile-avatar')), findsOneWidget);
      expect(find.byKey(const ValueKey('mobile-search-dock')), findsNothing);
      expect(
        tester.getBottomRight(control).dy,
        lessThan(tester.getTopLeft(dock).dy),
        reason: 'header actions stay above the dock',
      );
      if (entry.key == 'contacts' || entry.key == 'profile') {
        // These pages own their headers; the shell must not add a duplicate.
        expect(header, findsNothing, reason: entry.key);
      } else if (entry.key == 'discover') {
        // The market belongs to the overview, not the header.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('explore-compact-all')),
            matching: find.byKey(const ValueKey('explore-market')),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('explore-saved')).hitTestable(),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('explore-communities')).hitTestable(),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('explore-back')), findsNothing);
      } else {
        expect(header, findsOneWidget, reason: entry.key);
        expect(tester.getSize(header).height, greaterThanOrEqualTo(44));
      }
    }
    // IA-001: the market is reached from Khám phá and keeps its header.
    await tester.tap(find.byKey(const ValueKey('nav-discover')).hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('explore-market')).hitTestable(),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('market-header-explore')), findsNothing);
    for (var step = 0; step < 3; step++) {
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('DM-03 wide Explore tabs keep readable colors and navigation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(880, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSocoDarkTheme(),
        home: Scaffold(
          body: ExploreScreen(api: api, query: ''),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final strip = find.byKey(const ValueKey('explore-fixed-tabs'));
    final pane = tester.widget<Container>(strip).decoration! as BoxDecoration;
    expect(pane.color, SocoDarkColors.surface);
    expect((pane.border! as Border).bottom.color, SocoDarkColors.line);
    final all = find.byKey(const ValueKey('explore-tab-all'));
    final people = find.byKey(const ValueKey('explore-tab-people'));
    Color? fill(Finder tab) =>
        (tester
                    .widget<AnimatedContainer>(
                      find.descendant(
                        of: tab,
                        matching: find.byType(AnimatedContainer),
                      ),
                    )
                    .decoration!
                as BoxDecoration)
            .color;
    expect(fill(all), SocoDarkColors.primary);
    expect(fill(people), SocoDarkColors.surface);
    final initialY = tester.getTopLeft(strip).dy;
    await tester.tap(people);
    await tester.pumpAndSettle();
    expect(fill(people), SocoDarkColors.primary);
    expect(fill(all), SocoDarkColors.surface);
    expect(find.byKey(const ValueKey('explore-scroll-people')), findsOneWidget);
    expect(tester.getTopLeft(strip).dy, initialY);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('Explore categories stay above an independently scrolling body', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExploreScreen(api: DemoApi(), query: ''),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final categoryStrip = find.byKey(const ValueKey('explore-fixed-tabs'));
    expect(find.byKey(const ValueKey('explore-compact-all')), findsOneWidget);
    expect(categoryStrip.hitTestable(), findsOneWidget);

    tester.view.physicalSize = const Size(880, 760);
    await tester.pumpAndSettle();
    final scrollArea = find.byKey(const ValueKey('explore-scroll-all'));
    expect(categoryStrip, findsOneWidget);
    expect(scrollArea, findsOneWidget);
    expect(find.byKey(const ValueKey('explore-tab-all')), findsOneWidget);

    final before = tester.getTopLeft(categoryStrip).dy;
    final bodyPosition = tester
        .state<ScrollableState>(
          find
              .descendant(of: scrollArea, matching: find.byType(Scrollable))
              .first,
        )
        .position;
    final initialOffset = bodyPosition.pixels;
    await tester.drag(scrollArea, const Offset(0, -450));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(categoryStrip).dy,
      before,
      reason: 'horizontal category navigation cannot scroll out of view',
    );

    expect(bodyPosition.pixels, greaterThan(initialOffset));

    final nearby = find.byKey(const ValueKey('explore-tab-recent'));
    expect(nearby.hitTestable(), findsOneWidget);
    await tester.tap(nearby);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('explore-nearby-scanner')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('explore-fixed-tabs')), findsOneWidget);
  });
  testWidgets('Explore scroll hides and restores compact chrome', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-discover')));
    await tester.pumpAndSettle();

    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: false);
    addTearDown(
      tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    await tester.pump();

    final scroller = find.byKey(const ValueKey('explore-compact-all'));
    expect(find.byKey(const ValueKey('explore-back')), findsNothing);
    expect(
      find.byKey(const ValueKey('explore-fixed-tabs')).hitTestable(),
      findsOneWidget,
    );

    final footer = find.byKey(const ValueKey('bottom-navigation'));
    final visibleFooterTop = tester.getTopLeft(footer).dy;
    final header = find.byKey(const ValueKey('mobile-header-slot'));
    final visibleHeaderHeight = tester.getSize(header).height;
    expect(visibleHeaderHeight, greaterThan(0));
    expect(
      tester.widget<AnimatedContainer>(header).duration,
      isNot(Duration.zero),
    );
    final swipe = await tester.startGesture(tester.getCenter(scroller));
    await swipe.moveBy(const Offset(0, -24));
    await swipe.moveBy(const Offset(0, -160));
    // The scroll notification schedules a post-frame rebuild. Sample actual
    // animation frames rather than assuming the animation has already started.
    var midHeight = tester.getSize(header).height;
    for (
      var frame = 0;
      frame < 60 && midHeight == visibleHeaderHeight;
      frame++
    ) {
      await tester.pump(const Duration(milliseconds: 16));
      midHeight = tester.getSize(header).height;
    }
    expect(midHeight, inExclusiveRange(0, visibleHeaderHeight));
    expect(
      tester.getTopLeft(footer).dy,
      inExclusiveRange(visibleFooterTop, visibleFooterTop + 72),
    );
    await swipe.up();
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pump();
    expect(
      tester.getSize(find.byKey(const ValueKey('mobile-header-slot'))).height,
      0,
    );
    expect(find.byKey(const ValueKey('explore-back')), findsNothing);
    expect(
      find.byKey(const ValueKey('explore-fixed-tabs')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.getTopLeft(footer).dy, greaterThan(visibleFooterTop + 56));
    final reverse = await tester.startGesture(tester.getCenter(scroller));
    await reverse.moveBy(const Offset(0, 24));
    await reverse.moveBy(const Offset(0, 160));
    await tester.pump();
    await reverse.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pump();
    expect(
      tester.getSize(find.byKey(const ValueKey('mobile-header-slot'))).height,
      visibleHeaderHeight,
    );
    expect(tester.getTopLeft(footer).dy, closeTo(visibleFooterTop, 1));
  });
  for (final size in [const Size(320, 568), const Size(375, 667)]) {
    testWidgets('Chat inbox chrome tracks ONLY scroll on narrow $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final api = DemoApi();
      // Make the inbox much taller than the viewport on a small phone.
      for (var index = 0; index < 20; index++) {
        api.rooms.add({
          ...api.rooms[1],
          'id': 500 + index,
          'name': 'Hội thoại bổ sung $index',
          'otherUserId': 500 + index,
        });
      }

      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      final header = find.byKey(const ValueKey('mobile-header-slot'));
      final filters = find.byKey(const ValueKey('mobile-filter-slot'));
      final rail = find.byKey(const ValueKey('mobile-avatar-rail'));
      final footer = find.byKey(const ValueKey('bottom-navigation'));
      expect(header, findsOneWidget);
      expect(rail, findsOneWidget);
      expect(footer, findsOneWidget);
      final visibleHeaderHeight = tester.getSize(header).height;
      expect(visibleHeaderHeight, greaterThanOrEqualTo(44));
      expect(tester.getSize(filters).height, 46);
      final visibleFooterTop = tester.getTopLeft(footer).dy;
      final list = tester.widget<ListView>(rail);
      expect((list.padding as EdgeInsets).bottom, greaterThanOrEqualTo(88));

      // Header and navigation hide, but the folder strip stays available.
      await tester.drag(rail, const Offset(0, -320));
      await tester.pumpAndSettle();
      expect(tester.getSize(header).height, 0);
      expect(tester.getSize(filters).height, 46);
      expect(tester.getTopLeft(footer).dy, greaterThan(visibleFooterTop + 56));

      // Reaching the bottom must not reveal the main chrome.
      await tester.drag(rail, const Offset(0, -1200));
      await tester.pumpAndSettle();
      expect(tester.getSize(header).height, 0);
      expect(tester.getSize(filters).height, 46);
      expect(tester.getTopLeft(footer).dy, greaterThan(visibleFooterTop + 56));

      // An actual reverse finger drag is the only way to reveal chrome.
      await tester.drag(rail, const Offset(0, 120));
      await tester.pumpAndSettle();
      expect(tester.getSize(header).height, visibleHeaderHeight);
      expect(tester.getSize(filters).height, 46);
      expect(
        (tester.getTopLeft(footer).dy - visibleFooterTop).abs(),
        lessThan(2),
      );

      // At the beginning of the list, downward overscroll alone cannot
      // make the navigation vanish due to an unrelated nested scroll.
      await tester.drag(rail, const Offset(0, 1200));
      await tester.pumpAndSettle();
      expect(tester.getSize(header).height, visibleHeaderHeight);
      expect(tester.getSize(filters).height, 46);
    });
  }
  for (final size in [const Size(320, 568), const Size(375, 667)]) {
    testWidgets('Chat footer reveals on reverse trackpad and edge drag $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = DemoApi();
      for (var index = 0; index < 18; index++) {
        api.rooms.add({
          ...api.rooms[1],
          'id': 700 + index,
          'name': 'Cuộn Chat $index',
          'otherUserId': 700 + index,
        });
      }
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      final rail = find.byKey(const ValueKey('mobile-avatar-rail'));
      final header = find.byKey(const ValueKey('mobile-header-slot'));
      final filters = find.byKey(const ValueKey('mobile-filter-slot'));
      final footer = find.byKey(const ValueKey('bottom-navigation'));
      final visibleHeaderHeight = tester.getSize(header).height;
      expect(visibleHeaderHeight, greaterThanOrEqualTo(44));
      final originalFooterTop = tester.getTopLeft(footer).dy;
      await tester.drag(rail, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.getSize(header).height, 0);
      expect(tester.getSize(filters).height, 46);
      expect(tester.getTopLeft(footer).dy, greaterThan(originalFooterTop + 56));

      // Simulate scrolling UP with a laptop trackpad in Flutter Web.
      // The Flutter ScrollUpdateNotification has no dragDetails for a wheel,
      // so the old implementation left the navigation permanently hidden.
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(rail),
          scrollDelta: const Offset(0, -40),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(header).height, visibleHeaderHeight);
      expect(tester.getSize(filters).height, 46);
      expect(
        (tester.getTopLeft(footer).dy - originalFooterTop).abs(),
        lessThan(2),
      );

      // Hide once more, move the list to its clamped bottom, and swipe
      // upward through content. The reverse finger movement must reveal
      // footer even if no scroll delta is delivered at the boundary.
      await tester.drag(rail, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.getSize(header).height, 0);
      expect(tester.getSize(filters).height, 46);
      // Use a real downward swipe to hit the clamped bottom; jumping the
      // controller programmatically changes extents during header resize.
      await tester.drag(rail, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.getSize(header).height, 0);
      expect(tester.getSize(filters).height, 46);

      final gesture = await tester.startGesture(tester.getCenter(rail));
      await gesture.moveBy(const Offset(0, 34));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.getSize(header).height, visibleHeaderHeight);
      expect(tester.getSize(filters).height, 46);
      expect(
        (tester.getTopLeft(footer).dy - originalFooterTop).abs(),
        lessThan(2),
      );
    });
  }
}
