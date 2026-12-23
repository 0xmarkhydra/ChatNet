import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/travel/presentation/travel_hub_screen.dart';
import 'package:soco/features/travel/presentation/travel_itinerary_screen.dart';
import 'package:soco/localization.dart';

String _day(int offset) => DateTime.now()
    .add(Duration(days: offset))
    .toIso8601String()
    .substring(0, 10);

class _TripApi extends DemoApi {
  List<Json> trips = [
    {
      'id': 'trip-1',
      'title': 'Đà Lạt cuối năm',
      'destination': 'Đà Lạt',
      'startDate': _day(-1),
      'endDate': _day(1),
      'current': true,
    },
  ];
  List<Json> stages = [
    {'id': 's2', 'day': _day(0), 'note': '14:30 Đồi chè', 'version': 1},
    {
      'id': 's1',
      'day': _day(0),
      'note': '9:15 Hồ Xuân Hương\nĐi bộ quanh hồ',
      'version': 3,
    },
  ];
  List<Json> notes = [
    {'id': 'n1', 'day': _day(0), 'note': 'Sương mù', 'updatedAt': 'v1'},
    {'id': 'n2', 'day': '2001-01-01', 'note': 'Chuyến khác'},
  ];
  final writes = <(String, String, Json?)>[];
  bool offline = false;
  int? writeStatus;

  @override
  bool get isDemo => false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (offline) throw const ApiError('offline');
    if (method != 'GET') {
      writes.add((method, path, body));
      if (writeStatus != null) throw ApiError('rejected', writeStatus);
      final id = path.split('/').last.split('?').first;
      if (method == 'DELETE') stages.removeWhere((s) => s['id'] == id);
      if (method == 'PUT' && path.contains('/stages/')) {
        stages.removeWhere((s) => s['id'] == id);
        stages.add({...?body, 'id': id, 'version': 9});
      }
      return null;
    }
    if (path.endsWith('/trips')) return {'trips': trips, 'nextCursor': null};
    if (path.endsWith('/journal')) return {'notes': notes};
    if (path.endsWith('/stages')) {
      return {'stages': stages.take(1).toList(), 'nextCursor': 'next'};
    }
    if (path.endsWith('/stages?after=next')) {
      return {'stages': stages.skip(1).toList()};
    }
    return const <Json>[];
  }
}

Widget _wrap(Widget child) => UiTranslations(
  locale: 'vi',
  messages: const {},
  child: MaterialApp(
    locale: const Locale('vi'),
    theme: buildSocoDarkTheme(),
    home: child,
  ),
);

void main() {
  Future<_TripApi> openPlan(WidgetTester tester, {int tab = 0}) async {
    final api = _TripApi();
    addTearDown(api.dispose);
    await tester.pumpWidget(
      _wrap(
        TravelItineraryScreen(api: api, trip: api.trips.first, initialTab: tab),
      ),
    );
    await tester.pumpAndSettle();
    return api;
  }

  test('hub picks the trip under way, then the nearest upcoming one', () {
    Json trip(String id, String start, String end, [bool current = false]) => {
      'id': id,
      'startDate': start,
      'endDate': end,
      'current': current,
    };
    final past = trip('past', '2026-01-01', '2026-01-02', true);
    final later = trip('later', '2026-09-01', '2026-09-02');
    final soon = trip('soon', '2026-07-01', '2026-07-02');
    final a = trip('a', '2026-05-30', '2026-06-02');
    final b = trip('b', '2026-05-20', '2026-06-02', true);
    const today = '2026-06-01';
    expect(travelHubTrip([past, later, soon, a, b], today)!['id'], 'b');
    expect(travelHubTrip([past, later, soon], today)!['id'], 'soon');
    expect(travelHubTrip([past], today), isNull);
  });

  test('stop text comes from the note or the linked place', () {
    expect(travelStopText({'note': '9:15 Hồ\nĐi bộ'}), (
      time: '09:15',
      title: 'Hồ',
      detail: 'Đi bộ',
    ));
    expect(travelStopText({'note': '08:00', 'placeName': 'Chợ'}), (
      time: '08:00',
      title: 'Chợ',
      detail: '',
    ));
    expect(travelStopText({'note': '25:00 người'}).time, '');
  });

  testWidgets('hub shows the real trip and opens its itinerary', (
    tester,
  ) async {
    final api = _TripApi();
    addTearDown(api.dispose);
    await tester.pumpWidget(_wrap(TravelHubScreen(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Đà Lạt'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('travel-hub-itinerary')));
    await tester.pumpAndSettle();
    expect(find.text('Hồ Xuân Hương'), findsOneWidget);
  });

  testWidgets('hub without a trip offers to create one', (tester) async {
    final api = _TripApi()..trips = [];
    addTearDown(api.dispose);
    await tester.pumpWidget(_wrap(TravelHubScreen(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Chưa có chuyến đi'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('travel-hub-itinerary')));
    await tester.pumpAndSettle();
    expect(find.text('Tên chuyến đi'), findsOneWidget);
  });

  testWidgets('hub retries after a failed load', (tester) async {
    final api = _TripApi()..offline = true;
    addTearDown(api.dispose);
    await tester.pumpWidget(_wrap(TravelHubScreen(api: api)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Chưa tải được chuyến đi'), findsWidgets);
    expect(find.text('Chưa có chuyến đi'), findsNothing);
    api.offline = false;
    await tester.tap(find.byKey(const ValueKey('travel-hub-itinerary')));
    await tester.pumpAndSettle();
    expect(find.text('Đà Lạt'), findsOneWidget);
  });

  testWidgets('itinerary loads every page, sorts by time and switches days', (
    tester,
  ) async {
    await openPlan(tester);
    expect(find.textContaining('2 điểm'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Hồ Xuân Hương')).dy,
      lessThan(tester.getTopLeft(find.text('Đồi chè')).dy),
    );
    await tester.tap(find.byKey(ValueKey('travel-day-${_day(1)}')));
    await tester.pumpAndSettle();
    expect(find.text('Đồi chè'), findsNothing);
    expect(find.text('Chưa có điểm dừng nào cho ngày này.'), findsOneWidget);
  });

  testWidgets('adding a stop writes it to the chosen day', (tester) async {
    final api = await openPlan(tester);
    await tester.tap(find.byKey(ValueKey('travel-day-${_day(1)}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('travel-plan-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '10:00 Ga Đà Lạt');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton).last);
    await tester.pumpAndSettle();
    final (method, path, body) = api.writes.single;
    expect(method, 'PUT');
    expect(path, startsWith('/api/feed/travel/me/trips/trip-1/stages/'));
    expect(body!['day'], _day(1));
    expect(body['version'], 0);
    expect(find.text('Ga Đà Lạt'), findsOneWidget);
  });

  testWidgets('a stop changed elsewhere reloads and says so', (tester) async {
    final api = await openPlan(tester);
    api.writeStatus = 409;
    await tester.tap(find.byKey(const ValueKey('travel-stop-s1')));
    await tester.pumpAndSettle();
    api.stages.last['note'] = '09:15 Bản mới';
    await tester.tap(find.byType(FilledButton).last);
    await tester.pumpAndSettle();
    expect(api.writes.single.$3!['version'], 3);
    Navigator.of(tester.element(find.byType(TextField).last)).pop();
    await tester.pumpAndSettle();
    expect(find.text('Bản mới'), findsOneWidget);
    expect(find.textContaining('vừa được sửa ở nơi khác'), findsOneWidget);
  });

  testWidgets('deleting a stop asks first and keeps it on failure', (
    tester,
  ) async {
    final api = await openPlan(tester);
    Future<void> remove(Finder answer) async {
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('travel-stop-s2')),
          matching: find.byType(IconButton),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(answer);
      await tester.pumpAndSettle();
    }

    final confirm = find.widgetWithText(FilledButton, 'Xóa điểm dừng');
    await remove(find.text('Hủy'));
    expect(api.writes, isEmpty);
    api.writeStatus = 503;
    await remove(confirm);
    expect(find.text('Đồi chè'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
    api.writeStatus = null;
    await remove(confirm);
    expect(find.text('Đồi chè'), findsNothing);
  });

  testWidgets('a failed refresh keeps the stops and can be retried', (
    tester,
  ) async {
    final api = await openPlan(tester);
    api.offline = true;
    await tester.fling(find.text('Hồ Xuân Hương'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Hồ Xuân Hương'), findsOneWidget);
    api.offline = false;
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Thử lại'), findsNothing);
  });

  testWidgets('journal keeps to the trip and sends the note version', (
    tester,
  ) async {
    final api = await openPlan(tester, tab: 2);
    expect(find.text('Sương mù'), findsOneWidget);
    expect(find.text('Chuyến khác'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('travel-note-n1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton).last);
    await tester.pumpAndSettle();
    expect(api.writes.single.$2, '/api/feed/travel/me/journal/n1?version=v1');
  });
}
