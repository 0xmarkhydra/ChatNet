import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_screen.dart';

const _pill = ValueKey('feed-collapsed-navigation');
const _feed = ValueKey('nav-feed');

void main() {
  for (final (size, reducedMotion, wheel) in [
    (const Size(390, 844), false, false),
    (const Size(320, 568), true, false),
    (const Size(390, 844), false, true),
    (const Size(320, 568), true, true),
  ]) {
    final input = wheel ? 'wheel' : 'touch';
    final name = 'Feed navigation reopens after $input scroll at ${size.width}';
    testWidgets(name, (tester) async {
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

      Future<void> move({required double drag, required double signal}) async {
        if (wheel) {
          await tester.sendEventToBinding(
            PointerScrollEvent(
              position: tester.getCenter(scroll),
              scrollDelta: Offset(0, signal),
            ),
          );
        } else {
          await tester.drag(scroll, Offset(0, drag));
        }
        if (drag == -110 && !reducedMotion) {
          final expanded = find.byKey(
            const ValueKey('feed-dock-expanded-opacity'),
          );
          final compact = find.byKey(
            const ValueKey('feed-dock-collapsed-opacity'),
          );
          await tester.pump();
          expect(expanded, findsOneWidget);
          var sawExpandedFade = false;
          var sawCompactFade = false;
          for (var frame = 0; frame < 10; frame++) {
            await tester.pump(const Duration(milliseconds: 32));
            final expandedOpacity = tester.widget<Opacity>(expanded).opacity;
            final compactOpacity = compact.evaluate().isEmpty
                ? 0.0
                : tester.widget<Opacity>(compact).opacity;
            sawExpandedFade |= expandedOpacity > 0 && expandedOpacity < 1;
            sawCompactFade |= compactOpacity > 0 && compactOpacity < 1;
            expect(expandedOpacity * compactOpacity, 0);
            expect(find.byKey(_feed).hitTestable(), findsNothing);
          }
          expect(sawExpandedFade, isTrue);
          expect(sawCompactFade, isTrue);
          expect(find.byKey(_pill).hitTestable(), findsOneWidget);
        }
        await settleChrome();
      }

      await move(drag: -32, signal: 48);
      if (wheel) expect(position(), 48);
      expect(position(), inInclusiveRange(0, 48));
      expect(find.byKey(_pill), findsNothing);

      await move(drag: -110, signal: 1);
      if (wheel) expect(position(), 49);
      final collapsedPosition = position();
      expect(collapsedPosition, greaterThan(48));
      final pill = find.byKey(_pill);
      expect(pill.hitTestable(), findsOneWidget);
      expect(tester.getSize(pill).height, 56);
      expect(find.byKey(_feed).hitTestable(), findsNothing);
      expect(find.bySemanticsLabel('Mở thanh điều hướng'), findsOneWidget);

      await tester.tap(pill);
      if (!reducedMotion) {
        await tester.pump();
        final expanded = find.byKey(
          const ValueKey('feed-dock-expanded-opacity'),
        );
        final compact = find.byKey(
          const ValueKey('feed-dock-collapsed-opacity'),
        );
        for (var frame = 0; frame < 10; frame++) {
          await tester.pump(const Duration(milliseconds: 32));
          final expandedOpacity = tester.widget<Opacity>(expanded).opacity;
          final compactOpacity = compact.evaluate().isEmpty
              ? 0.0
              : tester.widget<Opacity>(compact).opacity;
          expect(expandedOpacity * compactOpacity, 0);
          expect(pill.hitTestable(), findsNothing);
        }
        expect(tester.widget<Opacity>(expanded).opacity, 1);
      }
      await settleChrome();
      expect(position(), closeTo(collapsedPosition, 0.1));
      expect(pill, findsNothing);
      expect(find.byKey(_feed).hitTestable(), findsOneWidget);

      await move(drag: -96, signal: 80);
      expect(pill.hitTestable(), findsOneWidget);
      await move(drag: 72, signal: -30);
      expect(pill, findsNothing);
      expect(find.byKey(_feed).hitTestable(), findsOneWidget);
      final feedTab = find.byKey(_feed);
      final tabElement = tester.element(feedTab);
      await tester.tap(
        find.byKey(const ValueKey('nav-contacts')).hitTestable(),
      );
      await settleChrome();
      expect(tester.element(feedTab), same(tabElement));
      expect(tester.takeException(), isNull);
    });
  }
}
