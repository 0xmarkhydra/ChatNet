import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_screen.dart';

const _pill = ValueKey('feed-collapsed-navigation');
const _feed = ValueKey('nav-feed');

void main() {
  for (final (size, reducedMotion) in [
    (const Size(390, 844), false),
    (const Size(320, 568), true),
  ]) {
    testWidgets('Feed can reopen navigation after scrolling at ${size.width}', (
      tester,
    ) async {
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
      final scrollable = find
          .descendant(of: scroll, matching: find.byType(Scrollable))
          .first;
      double position() =>
          tester.state<ScrollableState>(scrollable).position.pixels;
      final footer = find.byKey(const ValueKey('floating-navigation'));
      expect(find.byKey(_feed).hitTestable(), findsOneWidget);
      expect(find.byKey(_pill), findsNothing);
      if (reducedMotion) {
        final slide = find.descendant(
          of: footer,
          matching: find.byType(AnimatedSlide),
        );
        expect(tester.widget<AnimatedSlide>(slide).duration, Duration.zero);
      }

      Future<void> drag(double amount) async {
        await tester.drag(scroll, Offset(0, amount));
        await settleChrome();
      }

      await drag(-32);
      expect(position(), inInclusiveRange(0, 48));
      expect(find.byKey(_pill), findsNothing);

      await drag(-110);
      final collapsedPosition = position();
      expect(collapsedPosition, greaterThan(48));
      final pill = find.byKey(_pill);
      expect(pill.hitTestable(), findsOneWidget);
      expect(tester.getSize(pill).height, 56);
      expect(find.byKey(_feed).hitTestable(), findsNothing);
      expect(find.bySemanticsLabel('Mở thanh điều hướng'), findsOneWidget);

      await tester.tap(pill);
      await settleChrome();
      expect(position(), closeTo(collapsedPosition, 0.1));
      expect(pill, findsNothing);
      expect(find.byKey(_feed).hitTestable(), findsOneWidget);

      await drag(-96);
      expect(pill.hitTestable(), findsOneWidget);
      await drag(72);
      expect(pill, findsNothing);
      expect(find.byKey(_feed).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
