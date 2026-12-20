import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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

void main() {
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
          home: TravelPassportSummaryScreen(api: api),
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
          home: TravelPassportSummaryScreen(api: api),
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
}
