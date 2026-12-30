import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_screen.dart';

const _feed = ValueKey('nav-feed');
const _header = ValueKey('mobile-header-slot');

/// While the feed is read, its header slides away and the bottom
/// navigation stays. The header comes back only at the top of the feed,
/// by hand or with the back-to-top arrow. There is no feed-only pill.
void main() {
  for (final (size, reducedMotion) in [
    (const Size(390, 844), false),
    (const Size(320, 568), true),
  ]) {
    testWidgets('Feed header hides while reading and the dock stays at '
        '${size.width}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: reducedMotion);
      addTearDown(
        tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final api = DemoApi();
      final post = api.posts.first;
      api.posts.addAll([
        for (var i = 0; i < 16; i++)
          {
            ...post,
            'id': 800 + i,
            'content': 'Bài mẫu để cuộn $i',
            'attachments': [],
          },
      ]);

      Future<void> settleChrome() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
      }

      await tester.pumpWidget(SocoApp(api: api));
      await settleChrome();
      await tester.tap(find.byKey(_feed));
      await settleChrome();

      final scroll = find.descendant(
        of: find.byType(FeedScreen),
        matching: find.byType(CustomScrollView),
      );
      // The header scrolls with the posts: measure how much of it is on
      // screen below the top of the feed.
      final feedTop = tester.getTopLeft(find.byType(FeedScreen)).dy;
      double header() {
        // Scrolled well past, the header is offstage in the timeline.
        final slot = find.byKey(_header);
        if (slot.evaluate().isEmpty) return 0;
        final bottom = tester.getRect(slot.first).bottom;
        return (bottom - feedTop).clamp(0.0, double.infinity).toDouble();
      }

      final shown = header();
      // It is part of the timeline, so the page never resizes for it.
      expect(
        find.byKey(const ValueKey('feed-scrolling-header')),
        findsOneWidget,
      );

      expect(find.byKey(_feed).hitTestable(), findsOneWidget);
      expect(shown, greaterThan(0));
      // The old feed-only pill is gone.
      expect(
        find.byKey(const ValueKey('feed-collapsed-navigation')),
        findsNothing,
      );

      // Reading down: the header scrolls away, the dock stays usable.
      await tester.drag(scroll, const Offset(0, -600));
      await settleChrome();
      expect(header(), 0);
      expect(find.byKey(_feed).hitTestable(), findsOneWidget);
      expect(
        find.byKey(const ValueKey('feed-collapsed-navigation')),
        findsNothing,
      );

      // A small arrow back to the top sits above the dock.
      final arrow = find.byKey(const ValueKey('feed-back-to-top'));
      expect(arrow.hitTestable(), findsOneWidget);
      expect(tester.getSize(arrow).width, greaterThanOrEqualTo(44));
      expect(find.byTooltip('Về đầu bảng tin'), findsOneWidget);
      expect(
        tester.getRect(arrow).bottom,
        lessThanOrEqualTo(
          tester.getRect(find.byKey(const ValueKey('floating-navigation'))).top,
        ),
      );

      final scrollable = find
          .descendant(of: scroll, matching: find.byType(Scrollable))
          .first;
      double position() =>
          tester.state<ScrollableState>(scrollable).position.pixels;

      // Back up a little by hand: still mid-feed, so the header stays away.
      await tester.drag(scroll, const Offset(0, 60));
      await settleChrome();
      expect(position(), greaterThan(0));
      expect(header(), 0);
      expect(arrow.hitTestable(), findsOneWidget);

      // All the way back up by hand: the header returns.
      await tester.drag(scroll, const Offset(0, 2000));
      await settleChrome();
      expect(position(), 0);
      expect(header(), shown);
      expect(arrow.hitTestable(), findsNothing);

      // Read down again, then tap the arrow: back to the top, header back.
      await tester.drag(scroll, const Offset(0, -600));
      await settleChrome();
      expect(position(), greaterThan(0));
      await tester.tap(arrow.hitTestable());
      await settleChrome();
      await settleChrome();
      expect(position(), 0);
      expect(header(), shown);
      expect(arrow.hitTestable(), findsNothing);

      // Switching tabs keeps the same bar element.
      final tabElement = tester.element(find.byKey(_feed));
      await tester.tap(
        find.byKey(const ValueKey('nav-contacts')).hitTestable(),
      );
      await settleChrome();
      expect(tester.element(find.byKey(_feed)), same(tabElement));
      expect(tester.takeException(), isNull);
    });
  }
}
