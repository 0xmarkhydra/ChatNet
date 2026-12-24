import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/features/profile/presentation/travel_screen.dart';
import 'package:soco/features/profile/presentation/trip_route_map.dart';
import 'package:soco/theme.dart';

String _day(int offset) => DateTime.now()
    .toUtc()
    .add(Duration(days: offset))
    .toIso8601String()
    .substring(0, 10);

final _map = find.byKey(const ValueKey('trip-route-map'));
final _plane = find.byKey(const ValueKey('trip-route-plane'));

void _motionOn(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures();
  addTearDown(
    () => tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true),
  );
}

Widget _host(Widget child) => MaterialApp(
  theme: buildSocoTheme(),
  home: Scaffold(
    body: Center(child: SizedBox(width: 358, child: child)),
  ),
);

/// Serves a trip in progress and its stops, nothing else.
class _TripApi extends Fake implements Api {
  _TripApi(this.stages);
  final List<Json> stages;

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
    if (path.contains('/stages')) return {'stages': stages};
    return <String, dynamic>{};
  }
}

Json _trip() => {
  'id': 'live',
  'title': 'Kyoto',
  'current': true,
  'startDate': _day(-2),
  'endDate': _day(3),
};

Future<void> _openTrip(WidgetTester tester, List<Json> stages) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _TripApi(stages);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildSocoTheme(),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => openTravelTrip(context, api, _trip()),
          child: const Text('Mở'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Mở'));
  await tester.pumpAndSettle();
}

void main() {
  test('stops sit left to right and the plane waits at the next one', () {
    final points = routePoints(4, const Size(400, 160));
    expect(points.map((p) => p.dx.round()), [56, 152, 248, 344]);
    expect(points[0].dy, lessThan(points[1].dy));
    expect(routeFraction(points, 0), 0);
    final half = routeFraction(points, 2);
    expect(half, inExclusiveRange(.55, .75));
    expect(routeFraction(points, 3), 1);
    expect(routeFraction(points, 9), 1);
    expect(routeFraction(points.take(1).toList(), 0), 0);
  });

  testWidgets('the route draws itself and the plane flies ahead', (
    tester,
  ) async {
    _motionOn(tester);
    await tester.pumpWidget(
      _host(
        const TripRouteMap(
          stops: ['Fushimi', 'Gion', 'Kinkaku-ji', 'Arashiyama'],
          reached: 2,
        ),
      ),
    );
    final start = tester.getCenter(_plane);
    await tester.pump(TripRouteMap.drawing ~/ 2);
    final middle = tester.getCenter(_plane);
    expect(middle.dx, greaterThan(start.dx));
    await tester.pump(TripRouteMap.drawing);
    final end = tester.getCenter(_plane);
    expect(end.dx, greaterThan(middle.dx));
    // It rests just short of the third stop, the next one to visit.
    final nextDot = tester.getCenter(
      find.byKey(const ValueKey('trip-route-stop-2')),
    );
    expect(end.dx, inInclusiveRange(nextDot.dx - 32, nextDot.dx - 12));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('with reduce motion the finished route is just there', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(const TripRouteMap(stops: ['A', 'B', 'C'], reached: 1)),
    );
    final plane = tester.getCenter(_plane);
    final next = tester.getCenter(
      find.byKey(const ValueKey('trip-route-stop-1')),
    );
    expect(plane.dx, inInclusiveRange(next.dx - 32, next.dx - 12));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getCenter(_plane), plane, reason: 'nothing moves');
  });

  testWidgets('a trip in progress shows the route around today', (
    tester,
  ) async {
    await _openTrip(tester, [
      {'id': '1', 'day': _day(-2), 'placeName': 'Kansai'},
      {'id': '2', 'day': _day(-1), 'placeName': 'Fushimi'},
      {'id': '3', 'day': _day(-1), 'placeName': 'Gion'},
      {'id': '4', 'day': _day(0), 'placeName': 'Kinkaku-ji'},
      {'id': '5', 'day': _day(1), 'placeName': 'Arashiyama'},
      {'id': '6', 'day': _day(2), 'placeName': 'Nara'},
      {'id': '7', 'day': _day(3), 'placeName': 'Osaka'},
    ]);
    expect(_map, findsOneWidget);
    final map = tester.widget<TripRouteMap>(find.byType(TripRouteMap));
    // Two stops behind, then three ahead.
    expect(map.stops, ['Fushimi', 'Gion', 'Kinkaku-ji', 'Arashiyama', 'Nara']);
    expect(map.reached, 2);
    expect(
      find.bySemanticsLabel(
        'Lộ trình: Fushimi, Gion, Kinkaku-ji, Arashiyama, Nara. Đã qua 2 điểm.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('one stop is no route', (tester) async {
    await _openTrip(tester, [
      {'id': '4', 'day': _day(0), 'placeName': 'Kinkaku-ji'},
    ]);
    expect(_map, findsNothing);
  });
}
