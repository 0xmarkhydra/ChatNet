import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_screen.dart';

const _feed = ValueKey('nav-feed');
const _dock = ValueKey('floating-navigation');

/// The feed's bottom navigation behaves like every other tab's: it slides
/// away while reading down and comes back on the way up. There is no
/// feed-only collapsed pill.
void main() {
  for (final (size, reducedMotion) in [
    (const Size(390, 844), false),
    (const Size(320, 568), true),
  ]) {
    testWidgets('Feed navigation hides and returns like the other tabs at '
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
      final slide = find.descendant(
        of: find.byKey(_dock),
        matching: find.byType(AnimatedSlide),
      );
      Offset dockOffset() => tester.widget<AnimatedSlide>(slide).offset;

      expect(find.byKey(_feed).hitTestable(), findsOneWidget);
      expect(dockOffset(), Offset.zero);
      if (reducedMotion) {
        expect(tester.widget<AnimatedSlide>(slide).duration, Duration.zero);
      }
      // The old feed-only pill is gone.
      expect(
        find.byKey(const ValueKey('feed-collapsed-navigation')),
        findsNothing,
      );

      // Reading down: the same slide-away as Explore, Contacts or Profile.
      await tester.drag(scroll, const Offset(0, -260));
      await settleChrome();
      expect(dockOffset().dy, greaterThan(1));
      expect(find.byKey(_feed).hitTestable(), findsNothing);
      expect(
        find.byKey(const ValueKey('feed-collapsed-navigation')),
        findsNothing,
      );

      // In its place, a small arrow back to the top.
      final arrow = find.byKey(const ValueKey('feed-back-to-top'));
      expect(arrow.hitTestable(), findsOneWidget);
      expect(tester.getSize(arrow).width, greaterThanOrEqualTo(44));
      expect(find.byTooltip('Về đầu bảng tin'), findsOneWidget);

      // Back up by hand: the full bar returns and the arrow steps aside.
      await tester.drag(scroll, const Offset(0, 120));
      await settleChrome();
      expect(dockOffset(), Offset.zero);
      expect(find.byKey(_feed).hitTestable(), findsOneWidget);
      expect(arrow.hitTestable(), findsNothing);

      // Read down again, then tap the arrow: back to the top, bar back.
      await tester.drag(scroll, const Offset(0, -260));
      await settleChrome();
      final scrollable = find
          .descendant(of: scroll, matching: find.byType(Scrollable))
          .first;
      double position() =>
          tester.state<ScrollableState>(scrollable).position.pixels;
      expect(position(), greaterThan(0));
      await tester.tap(arrow.hitTestable());
      await settleChrome();
      await settleChrome();
      expect(position(), 0);
      expect(dockOffset(), Offset.zero);
      expect(find.byKey(_feed).hitTestable(), findsOneWidget);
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
