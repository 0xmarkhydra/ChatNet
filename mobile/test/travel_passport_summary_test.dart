import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/travel/travel.dart' show TravelHubScreen;
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/profile/presentation/travel_passport_summary_screen.dart';

class _TravelApi extends DemoApi {
  _TravelApi(this.response, {this.demo = false});
  final Json response;
  final bool demo;
  final calls = <(String, String)>[];

  @override
  bool get isDemo => demo;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    calls.add((method, path));
    return response;
  }
}

class _RetryTravelApi extends _TravelApi {
  _RetryTravelApi()
    : super({'isOwner': true, 'geographyStatus': 'ready', 'tripsCount': 2});

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final result = await super.request(method, path, body);
    if (calls.length == 1) throw StateError('fixture unavailable');
    return result;
  }
}

void main() {
  for (final (size, scale) in [
    (const Size(568, 320), 2.0),
    (const Size(320, 240), 2.5),
  ]) {
    testWidgets('DM-18 OLED error Retry works at $size, text $scale', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _RetryTravelApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSocoDarkTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: TravelPassportSummaryScreen(
            api: api,
            travelHubBuilder: (_) => TravelHubScreen(api: api),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final retry = find.byType(OutlinedButton);
      expect(retry, findsOneWidget);
      await tester.ensureVisible(retry);
      await tester.pumpAndSettle();
      expect(retry.hitTestable(), findsOneWidget);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(retry, findsNothing);
      final trips = find.byKey(const ValueKey('travel-summary-trips'));
      await tester.scrollUntilVisible(trips, 80);
      expect(tester.widget<Text>(trips).data, '2');
      expect(api.calls, [
        ('GET', '/api/feed/travel/passports/minhanh'),
        ('GET', '/api/feed/travel/passports/minhanh'),
      ]);
    });
  }

  for (final status in [
    'ready',
    'partial',
    'hidden',
    'unavailable',
    'limit_exceeded',
  ]) {
    testWidgets('DM-18 respects passport response status: $status', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _TravelApi({
        'isOwner': true,
        'geographyStatus': status,
        'provincesVisited': 3,
        'provincesTotal': 34,
        'countriesCount': 1,
        'tripsCount': 0,
        'provinces': [
          {'code': 'fixture-private-place'},
        ],
      });
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSocoDarkTheme(),
          home: TravelPassportSummaryScreen(
            api: api,
            travelHubBuilder: (_) => TravelHubScreen(api: api),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final showsGeo = status == 'ready' || status == 'partial';
      expect(find.text('3 / 34'), showsGeo ? findsOneWidget : findsNothing);
      expect(
        find.byKey(const ValueKey('travel-summary-countries')),
        showsGeo ? findsOneWidget : findsNothing,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('travel-summary-trips')))
            .data,
        '0',
      );
      expect(find.text('fixture-private-place'), findsNothing);
      expect(api.calls, [('GET', '/api/feed/travel/passports/minhanh')]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('DM-18 demo and non-owner replies never show summary counts', (
    tester,
  ) async {
    for (final demo in [true, false]) {
      final api = _TravelApi({
        'isOwner': false,
        'geographyStatus': 'ready',
        'provincesVisited': 22,
        'countriesCount': 8,
        'tripsCount': 99,
      }, demo: demo);
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(demo),
          home: TravelPassportSummaryScreen(
            api: api,
            travelHubBuilder: (_) => TravelHubScreen(api: api),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('travel-summary-provinces')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('travel-summary-trips')), findsNothing);
      expect(api.calls, hasLength(demo ? 0 : 1));
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    }
  });

  for (final (mode, theme) in [
    ('light', ThemeData.light()),
    ('dark', buildSocoDarkTheme()),
  ]) {
    testWidgets(
      'DM-18c renders earned badges without duplicate keys at 320px/1.6x in $mode',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final api = _TravelApi({
          'isOwner': true,
          'geographyStatus': 'ready',
          'provincesVisited': 18,
          'provincesTotal': 34,
          'countriesCount': 14,
          'tripsCount': 4,
          'badges': ['first_checkin', 'ten_provinces', 'three_countries'],
        });
        addTearDown(api.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.6)),
              child: child!,
            ),
            home: TravelPassportSummaryScreen(
              api: api,
              travelHubBuilder: (_) => TravelHubScreen(api: api),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final badgeCount = find.byKey(const ValueKey('travel-summary-badges'));
        await tester.scrollUntilVisible(badgeCount, 120);
        expect(badgeCount, findsOneWidget);
        final openBadges = find.byKey(
          const ValueKey('travel-summary-badges-open'),
        );
        await tester.scrollUntilVisible(openBadges, 120);
        expect(openBadges, findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
