import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/profile/presentation/active_trip.dart';

String _day(int offset) => DateTime.now()
    .toUtc()
    .add(Duration(days: offset))
    .toIso8601String()
    .substring(0, 10);

class _TravelApi extends Fake implements Api {
  _TravelApi(this.trip);
  final Json? trip;
  final requests = <String>[];

  @override
  int get generation => 1;
  @override
  bool get isDemo => false;
  @override
  Json get user => {'username': 'will'};
  @override
  String? get chatStateStorageKey => null;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    requests.add(path);
    if (path.endsWith('/passports/will')) {
      return {'isOwner': true, 'currentTrip': ?trip};
    }
    if (path.endsWith('/trips/active/stages')) {
      return {
        'stages': [
          {'id': 'yesterday', 'day': _day(-1), 'placeName': 'Bến cảng'},
          {'id': 'today', 'day': _day(0), 'placeName': 'Hang Sửng Sốt'},
          {'id': 'tomorrow', 'day': _day(1), 'placeName': 'Đảo Ti Tốp'},
        ],
      };
    }
    return <String, dynamic>{};
  }
}

Json _trip({int start = -1, int end = 3}) => {
  'id': 'active',
  'title': 'Hạ Long',
  'destination': 'Quảng Ninh',
  'startDate': _day(start),
  'endDate': _day(end),
};

Future<DemoApi> _openApp(WidgetTester tester, {Json? trip}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = DemoApi();
  api.session!['user']['demoPassport'] = {
    'isOwner': true,
    'currentTrip': ?trip,
  };
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  return api;
}

/// Unmounts the app and lets the demo API's simulated latency finish.
Future<void> _closeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  test('tripDay counts the day within the trip', () {
    const trip = {'startDate': '2026-12-20', 'endDate': '2026-12-24'};
    expect(tripDay(trip, DateTime.utc(2026, 12, 22)), (3, 5));
    expect(tripDay(trip, DateTime.utc(2026, 12, 20, 23)), (1, 5));
    expect(tripDay(trip, DateTime.utc(2026, 12, 19))?.$1, 0);
    expect(tripDay(trip, DateTime.utc(2026, 12, 30))?.$1, 6);
    expect(
      tripDay({'startDate': '2026-12-20'}, DateTime.utc(2026, 12, 22)),
      isNull,
    );
    expect(
      tripDay({
        'startDate': '2026-12-24',
        'endDate': '2026-12-20',
      }, DateTime.utc(2026, 12, 22)),
      isNull,
    );
  });

  test('loadActiveTrip opens on the first stop planned for today', () async {
    final api = _TravelApi(_trip());
    final active = await loadActiveTrip(api);
    expect(active, isNotNull);
    expect(active!.title, 'Hạ Long');
    expect(active.todayStageId, 'today');
    expect((active.day, active.total), (2, 5));
  });

  test('no banner trip when nothing is in progress', () async {
    expect(await loadActiveTrip(_TravelApi(null)), isNull);
    // The passport still names a trip whose dates have passed.
    expect(await loadActiveTrip(_TravelApi(_trip(start: -9, end: -2))), isNull);
    expect(await loadActiveTrip(_TravelApi(_trip(start: 2, end: 5))), isNull);
  });

  test('a current trip without dates still counts, without a day', () async {
    final active = await loadActiveTrip(
      _TravelApi({'id': 'active', 'title': '', 'destination': 'Đà Lạt'}),
    );
    expect(active!.title, 'Đà Lạt');
    expect(active.day, isNull);
  });

  testWidgets('Travel Mode opens the travel tools without a trip in progress', (
    tester,
  ) async {
    await _openApp(tester);
    expect(find.byKey(const ValueKey('travel-mode-tools')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('travel-mode')));
    await tester.pumpAndSettle();
    expect(find.text('Sovo Travel Hub'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _closeApp(tester);
  });

  testWidgets('Travel Mode shows the trip and today, and opens the trip', (
    tester,
  ) async {
    await _openApp(tester, trip: _trip());
    final banner = find.byKey(const ValueKey('travel-mode'));
    expect(banner, findsOneWidget);
    expect(
      find.descendant(of: banner, matching: find.text('Hạ Long')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('travel-mode-subtitle')))
          .data,
      'Hôm nay · ngày 2/5',
    );

    await tester.tap(find.byKey(const ValueKey('travel-mode-tools')));
    await tester.pumpAndSettle();
    expect(find.text('Sovo Travel Hub'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Đóng'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    final navigator = Navigator.of(tester.element(banner));
    expect(navigator.canPop(), isFalse);
    await tester.tap(banner);
    await tester.pumpAndSettle();
    expect(navigator.canPop(), isTrue);
    expect(find.text('Hạ Long'), findsWidgets);
    expect(tester.takeException(), isNull);
    await _closeApp(tester);
  });
}
