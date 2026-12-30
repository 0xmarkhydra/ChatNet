import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/travel/travel.dart' show TravelHubScreen;
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/profile/presentation/passport_stamps.dart';
import 'package:soco/features/profile/presentation/travel_passport_summary_screen.dart';
import 'package:soco/theme.dart';

String _day(int offset) => DateTime.now()
    .toUtc()
    .add(Duration(days: offset))
    .toIso8601String()
    .substring(0, 10);

final _landing = find.byKey(const ValueKey('passport-stamp-landing'));

List<Map<String, dynamic>> _stages() => [
  {'id': 'a', 'day': _day(-3), 'placeName': 'Hà Nội'},
  {'id': 'b', 'day': _day(-2), 'placeName': 'Seoul'},
  {'id': 'c', 'day': _day(-1), 'placeName': 'seoul'},
  {'id': 'd', 'day': _day(0), 'placeName': 'Osaka'},
  {'id': 'e', 'day': _day(0), 'placeName': ''},
  {'id': 'f', 'day': _day(1), 'placeName': 'Kyoto'},
  {'id': 'g', 'day': _day(2), 'placeName': 'Nara'},
  {'id': 'h', 'day': _day(3), 'placeName': 'Kobe'},
];

List<Object?> _recordHaptics(WidgetTester tester) {
  final haptics = <Object?>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return haptics;
}

void _motionOn(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures();
  addTearDown(
    () => tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true),
  );
}

Future<void> _openPassport(WidgetTester tester, List<Json> stages) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = DemoApi();
  api.session!['user']['demoPassport'] = {
    'isOwner': true,
    'geographyStatus': 'ready',
    'provincesVisited': 3,
    'countriesCount': 3,
    'currentTrip': {
      'id': 'osaka',
      'title': 'Osaka',
      'startDate': _day(-3),
      'endDate': _day(3),
      'stages': stages,
    },
  };
  await tester.pumpWidget(
    MaterialApp(
      theme: buildSocoTheme(),
      home: TravelPassportSummaryScreen(
        api: api,
        travelHubBuilder: (_) => TravelHubScreen(api: api),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  setUp(PassportStampBook.landed.clear);

  test('stamps each named place once, by the day it was first reached', () {
    final today = _day(0);
    final stamps = passportStamps(_stages(), today);
    expect(stamps.map((s) => s.place), ['Hà Nội', 'Seoul', 'Osaka']);
    expect(stamps.last.day, today);
    expect(
      stamps.last.shortDate,
      '${today.substring(8)}·${today.substring(5, 7)}',
    );
    expect(nextPassportStamps(_stages(), today).map((s) => s.place), [
      'Kyoto',
      'Nara',
    ]);
    // A place already stamped is not offered again.
    expect(
      nextPassportStamps(
        [
          ..._stages(),
          {'id': 'i', 'day': _day(4), 'placeName': 'Osaka'},
        ],
        today,
        limit: 5,
      ).map((s) => s.place),
      ['Kyoto', 'Nara', 'Kobe'],
    );
  });

  testWidgets('arriving somewhere new lands a fresh stamp once, with a tap', (
    tester,
  ) async {
    _motionOn(tester);
    final haptics = _recordHaptics(tester);
    await _openPassport(tester, _stages());
    expect(find.text('Chào mừng tới Osaka!'), findsOneWidget);
    expect(find.text('3 con dấu'), findsOneWidget);
    expect(find.text('Con dấu tiếp theo trong lịch trình'), findsOneWidget);
    expect(find.byKey(const ValueKey('passport-next-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('passport-next-1')), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 120));
    expect(_landing, findsOneWidget);
    expect(haptics, isEmpty, reason: 'still in the air');
    await tester.pump(const Duration(milliseconds: 300));
    expect(haptics, ['HapticFeedbackType.mediumImpact']);
    await tester.pump(PassportStampBook.landing);
    expect(_landing, findsNothing);

    // Opening the passport again in the same session does not stamp again.
    await tester.pumpWidget(const SizedBox.shrink());
    await _openPassport(tester, _stages());
    await tester.pump(const Duration(milliseconds: 120));
    expect(_landing, findsNothing);
    expect(haptics, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a sideways drag tilts the book and it springs back', (
    tester,
  ) async {
    _motionOn(tester);
    await _openPassport(tester, _stages());
    await tester.pump(PassportStampBook.landing);
    Matrix4 tilt() => tester
        .widget<Transform>(find.byKey(const ValueKey('passport-tilt')))
        .transform;
    final rest = tilt().clone();
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('passport-book'))),
    );
    for (var i = 0; i < 4; i++) {
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 16));
    expect(tilt(), isNot(rest));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tilt(), rest);
  });

  testWidgets('with reduce motion the stamp is just there, with a tap', (
    tester,
  ) async {
    final haptics = _recordHaptics(tester);
    await _openPassport(tester, _stages());
    await tester.pump(const Duration(milliseconds: 120));
    expect(_landing, findsNothing);
    expect(find.text('Chào mừng tới Osaka!'), findsOneWidget);
    expect(haptics, ['HapticFeedbackType.mediumImpact']);
    final before = tester
        .widget<Transform>(find.byKey(const ValueKey('passport-tilt')))
        .transform
        .clone();
    await tester.drag(
      find.byKey(const ValueKey('passport-book')),
      const Offset(60, 0),
    );
    await tester.pump();
    expect(
      tester
          .widget<Transform>(find.byKey(const ValueKey('passport-tilt')))
          .transform,
      before,
    );
  });

  testWidgets('before the first place, the page keeps room for it', (
    tester,
  ) async {
    await _openPassport(tester, [
      {'id': 'f', 'day': _day(1), 'placeName': 'Kyoto'},
    ]);
    expect(find.text('Con dấu chuyến đi'), findsOneWidget);
    expect(find.text('Chỗ dành cho Kyoto'), findsOneWidget);
    expect(find.text('0 con dấu'), findsOneWidget);
  });

  testWidgets('a trip without named stops shows no stamp book', (tester) async {
    await _openPassport(tester, [
      {'id': 'e', 'day': _day(0), 'placeName': ''},
    ]);
    expect(find.byKey(const ValueKey('passport-book')), findsNothing);
    expect(
      find.byKey(const ValueKey('travel-summary-provinces')),
      findsOneWidget,
    );
  });

  testWidgets('only the newest six stamps share the page', (tester) async {
    await _openPassport(tester, [
      for (var i = 0; i < 8; i++)
        {'id': '$i', 'day': _day(i - 8), 'placeName': 'Place $i'},
    ]);
    expect(find.text('8 con dấu'), findsOneWidget);
    expect(find.text('TRANG 2'), findsOneWidget);
    expect(find.text('PLACE 0'), findsNothing);
    expect(find.text('PLACE 7'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
