import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/features/profile/presentation/travel_screen.dart';
import 'package:soco/features/profile/presentation/trip_story_recap.dart';
import 'package:soco/theme.dart';

String _day(int offset) => DateTime.now()
    .toUtc()
    .add(Duration(days: offset))
    .toIso8601String()
    .substring(0, 10);

List<Json> _stages() => [
  {'id': '1', 'day': '2026-11-01', 'placeName': 'Osaka'},
  {
    'id': '2',
    'day': '2026-11-02',
    'placeName': 'Kyoto',
    'photos': [
      {'url': 'https://example.test/a.jpg', 'kind': 'image'},
    ],
  },
  {
    'id': '3',
    'day': '2026-11-02',
    'placeName': 'Fushimi',
    'photos': [
      {'url': 'https://example.test/b.jpg', 'kind': 'image'},
      {'url': 'https://example.test/c.jpg', 'kind': 'image'},
    ],
  },
  {'id': '4', 'day': '2026-11-02', 'placeName': 'kyoto'},
  {'id': '5', 'day': '2026-11-03', 'placeName': ''},
];

TripStory _story() => TripStory.from(
  {'title': 'Kansai', 'startDate': '2026-11-01', 'endDate': '2026-11-05'},
  _stages(),
  range: '1 – 5 thg 11',
  dayLabel: (day) => 'Ngày $day',
);

void _motionOn(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures();
  addTearDown(
    () => tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true),
  );
}

Finder _frame(TripStoryFrame frame) =>
    find.byKey(ValueKey('trip-story-frame-${frame.name}'));

Future<void> _show(
  WidgetTester tester, {
  Future<void> Function(Uint8List)? share,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildSocoTheme(),
      home: TripStoryRecap(story: _story(), share: share),
    ),
  );
  await tester.pump();
}

/// Serves a finished trip's stops.
class _TripApi extends Fake implements Api {
  @override
  int get generation => 1;
  @override
  bool get isDemo => false;
  @override
  Json get user => {'id': 1, 'username': 'will'};
  @override
  String? get chatStateStorageKey => null;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (path.contains('/stages')) {
      return {
        'stages': [
          {'id': '1', 'day': _day(-6), 'placeName': 'Osaka'},
          {'id': '2', 'day': _day(-5), 'placeName': 'Kyoto'},
        ],
      };
    }
    return <String, dynamic>{};
  }
}

void main() {
  test('a story is made of the stops the traveller planned', () {
    final story = _story();
    expect(story.title, 'Kansai');
    expect(story.days, 5);
    expect(story.stops, 5);
    expect(story.places, ['Osaka', 'Kyoto', 'Fushimi']);
    expect(story.photo, 'https://example.test/b.jpg');
    expect(story.photoPlace, 'Fushimi');
    expect(story.busiestDay, 'Ngày 2026-11-02');
    expect(story.busiestStops, 3);
    expect(story.frames, TripStoryFrame.values);

    final bare = TripStory.from(
      {'title': 'Quick'},
      const [],
      range: '',
      dayLabel: (d) => d,
    );
    // Nothing to tell beyond a hello and a goodbye.
    expect(bare.frames, [TripStoryFrame.intro, TripStoryFrame.outro]);
  });

  testWidgets('frames move on by themselves and taps move between them', (
    tester,
  ) async {
    _motionOn(tester);
    await _show(tester);
    expect(_frame(TripStoryFrame.intro), findsOneWidget);
    expect(find.text('Kansai'), findsWidgets);

    await tester.pump(TripStoryRecap.frameTime);
    await tester.pump(const Duration(milliseconds: 800));
    expect(_frame(TripStoryFrame.numbers), findsOneWidget);
    expect(find.text('5 ngày'), findsOneWidget);

    await tester.tapAt(const Offset(300, 400));
    await tester.pump(const Duration(milliseconds: 800));
    expect(_frame(TripStoryFrame.places), findsOneWidget);
    expect(find.text('3 nơi'), findsOneWidget);

    await tester.tapAt(const Offset(40, 400));
    await tester.pump(const Duration(milliseconds: 800));
    expect(_frame(TripStoryFrame.numbers), findsOneWidget);

    for (var i = 0; i < 6; i++) {
      await tester.tapAt(const Offset(300, 400));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(_frame(TripStoryFrame.outro), findsOneWidget);
    // The last frame waits for the traveller.
    await tester.pump(TripStoryRecap.frameTime * 2);
    expect(_frame(TripStoryFrame.outro), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with reduce motion each frame waits for a tap', (tester) async {
    await _show(tester);
    await tester.pump(TripStoryRecap.frameTime * 2);
    expect(_frame(TripStoryFrame.intro), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byKey(const ValueKey('trip-story-bar-0')),
    );
    expect(bar.value, 1);
    await tester.tapAt(const Offset(300, 400));
    await tester.pump();
    expect(_frame(TripStoryFrame.numbers), findsOneWidget);
    expect(find.bySemanticsLabel('Khung 2 trên 6'), findsOneWidget);
  });

  testWidgets('the frame on screen is shared as a picture', (tester) async {
    Uint8List? shared;
    await _show(tester, share: (png) async => shared = png);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('trip-story-share')));
      for (var i = 0; i < 20 && shared == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pump();
    expect(shared, isNotNull);
    // A PNG starts with its signature.
    expect(shared!.sublist(1, 4), 'PNG'.codeUnits);
  });

  testWidgets('a finished trip offers its story from the header', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _TripApi();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSocoTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => openTravelTrip(context, api, {
              'id': 'done',
              'title': 'Kansai',
              'startDate': _day(-6),
              'endDate': _day(-2),
            }),
            child: const Text('Mở'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mở'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-story-open')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('trip-story')), findsOneWidget);
    expect(_frame(TripStoryFrame.intro), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('trip-story-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('trip-story')), findsNothing);
  });

  testWidgets('a trip still under way has no story yet', (tester) async {
    final api = _TripApi();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSocoTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => openTravelTrip(context, api, {
              'id': 'live',
              'title': 'Kansai',
              'startDate': _day(-6),
              'endDate': _day(2),
            }),
            child: const Text('Mở'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mở'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('trip-story-open')), findsNothing);
  });
}
