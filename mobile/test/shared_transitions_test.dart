import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/feed/presentation/widgets/feed_post_media.dart';
import 'package:soco/features/profile/presentation/travel_screen.dart';
import 'package:soco/theme.dart';

/// flutter_test_config turns motion off for every test; these need it on.
void _motionOn(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures();
  addTearDown(
    () => tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true),
  );
}

Finder _heroes(Object tag) =>
    find.byWidgetPredicate((w) => w is Hero && w.tag == tag);

Widget _gallery() => MaterialApp(
  home: Scaffold(
    body: Center(
      child: SizedBox(
        width: 390,
        child: FeedPostMedia(
          items: [
            {'kind': 'image', 'url': 'https://example.test/one.png'},
            {'kind': 'image', 'url': 'https://example.test/two.png'},
          ],
        ),
      ),
    ),
  ),
);

const _trip = {
  'id': 'osaka',
  'title': 'Osaka về đêm',
  'startDate': '2026-12-22',
  'endDate': '2026-12-26',
  'cover': {'preset': 'coast'},
};

Widget _tripHost(DemoApi api, Object tag) => MaterialApp(
  theme: buildSocoTheme(),
  home: Scaffold(
    body: Builder(
      builder: (context) => Column(
        children: [
          Hero(tag: tag, child: const SizedBox(width: 358, height: 128)),
          TextButton(
            key: const ValueKey('open-trip'),
            onPressed: () =>
                openTravelTrip(context, api, {..._trip}, heroTag: tag),
            child: const Text('Mở'),
          ),
        ],
      ),
    ),
  ),
);

void main() {
  testWidgets('a feed image flies into the viewer and back', (tester) async {
    _motionOn(tester);
    await tester.pumpWidget(_gallery());
    final tile = find.byKey(const ValueKey('feed-media-0'));
    final hero = tester.widget<Hero>(
      find.descendant(of: tile, matching: find.byType(Hero)),
    );

    await tester.tap(tile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    // Mid-flight: the tile and the viewer share the tag.
    expect(_heroes(hero.tag), findsNWidgets(2));
    await tester.pumpAndSettle();
    expect(find.byType(FeedImageViewer), findsOneWidget);
    expect(_heroes(hero.tag), findsNWidgets(2));

    await tester.tap(find.byTooltip('Đóng'));
    await tester.pumpAndSettle();
    expect(find.byType(FeedImageViewer), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('two posts by one author never share an image tag', (
    tester,
  ) async {
    _motionOn(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              for (var i = 0; i < 2; i++)
                FeedPostMedia(
                  items: const [
                    {'kind': 'image', 'url': 'https://example.test/same.png'},
                  ],
                ),
            ],
          ),
        ),
      ),
    );
    // Localizations load before the first real frame.
    await tester.pump();
    final tags = tester
        .widgetList<Hero>(find.byType(Hero))
        .map((hero) => hero.tag)
        .toList();
    expect(tags, hasLength(2));
    expect(tags.toSet(), hasLength(2));
    await tester.tap(find.byKey(const ValueKey('feed-media-0')).first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('with reduce motion images open without heroes', (tester) async {
    await tester.pumpWidget(_gallery());
    expect(find.byType(Hero), findsNothing);
    await tester.tap(find.byKey(const ValueKey('feed-media-0')));
    await tester.pumpAndSettle();
    expect(find.byType(FeedImageViewer), findsOneWidget);
    expect(find.byType(Hero), findsNothing);
  });

  testWidgets('a trip cover grows into the trip page header', (tester) async {
    _motionOn(tester);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tag = tripCoverHeroTag('card', _trip);
    expect(tag, tripCoverHeroTag('card', {..._trip}));
    expect(tag, isNot(tripCoverHeroTag('banner', _trip)));

    await tester.pumpWidget(_tripHost(DemoApi(), tag));
    await tester.tap(find.byKey(const ValueKey('open-trip')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(_heroes(tag), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Osaka về đêm'), findsWidgets);

    Navigator.of(tester.element(find.text('Osaka về đêm').last)).pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(_heroes(tag), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
