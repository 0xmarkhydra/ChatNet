import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/profile/models/travel_badge_models.dart';
import 'package:soco/features/profile/presentation/screens/travel_badges_screen.dart';

/// Records pin writes and can refuse them.
class _PinApi extends DemoApi {
  bool refusePin = false;
  final pins = <Object?>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (path == '/api/feed/travel/me/pinned-badge') {
      pins.add(body?['badge']);
      if (refusePin) throw const ApiError('offline', 503);
    }
    return super.request(method, path, body);
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester, Api api) async {
  await tester.pumpWidget(MaterialApp(home: TravelBadgesScreen(api: api)));
  await _settle(tester);
}

Finder _card(String id) => find.byKey(ValueKey('travel-badge-card-$id'));

void main() {
  test('badge board keeps the six design badges and drops unknown ids', () {
    final board = TravelBadgeBoard.fromPassport({
      'geographyStatus': 'ready',
      'pinnedBadge': 'ten_countries',
      'level': {'xp': 350, 'level': 0, 'levelAt': 0, 'nextLevelAt': 500},
      'badgeProgress': [
        {'id': 'first_checkin', 'unlocked': true},
        {
          'id': 'local_food',
          'rarity': 'rare',
          'unlocked': true,
          'rulePending': true,
        },
        {'id': 'ten_countries', 'rarity': 'epic', 'current': 4, 'target': 10},
        {
          'id': 'departure',
          'rarity': 'common',
          'current': 1,
          'target': 1,
          'unlocked': true,
        },
      ],
    })!;
    expect(board.badges.map((b) => b.id), [
      'departure',
      'ten_countries',
      'local_food',
    ]);
    // A pending rule never unlocks, and a locked badge is never the pin.
    final food = board.badges.last;
    expect(food.unlocked, isFalse);
    expect(food.stateFor(null), TravelBadgeState.comingSoon);
    expect(board.pinned, isNull);
    expect(board.badges[1].stateFor(null), TravelBadgeState.inProgress);
    expect(board.badges[1].progress, closeTo(0.4, 1e-9));
    expect(board.level.progress, closeTo(0.7, 1e-9));
    expect(TravelBadgeBoard.fromPassport({'isOwner': false}), isNull);
  });

  testWidgets('badges tab shows the pinned badge, level and six cards', (
    tester,
  ) async {
    final api = _PinApi();
    await _open(tester, api);
    expect(find.byKey(const ValueKey('travel-badges-hero')), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('travel-badges-hero-name')))
          .data,
      'Đông Á',
    );
    expect(find.text('Lv.1 Đồng'), findsOneWidget);
    expect(find.text('850 / 1200 XP'), findsOneWidget);
    expect(find.text('3 / 6 đã mở'), findsOneWidget);
    for (final id in TravelBadge.knownIds) {
      expect(_card(id), findsOneWidget);
    }
    expect(
      find.byKey(const ValueKey('travel-badge-progress-ten_countries')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('travel-badge-progress-local_food')),
      findsOneWidget,
    );
    expect(find.text('4 / 15'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('travel-badges-filter-unlocked')),
    );
    await tester.pumpAndSettle();
    expect(_card('departure'), findsOneWidget);
    expect(_card('ten_countries'), findsNothing);
    expect(_card('local_food'), findsNothing);
  });

  testWidgets('pinning moves the hero and rolls back when refused', (
    tester,
  ) async {
    final api = _PinApi();
    await _open(tester, api);

    await tester.ensureVisible(_card('ten_countries'));
    await tester.pumpAndSettle();
    await tester.tap(_card('ten_countries'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('travel-badge-pin-locked')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('travel-badge-pin')), findsNothing);
    expect(find.text('7/10'), findsOneWidget);
    await tester.tap(find.byTooltip('Quay lại').last);
    await tester.pumpAndSettle();

    await tester.ensureVisible(_card('departure'));
    await tester.pumpAndSettle();
    await tester.tap(_card('departure'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('travel-badge-pin')));
    await _settle(tester);
    expect(api.pins, ['departure']);
    expect(find.byKey(const ValueKey('travel-badge-unpin')), findsOneWidget);
    await tester.tap(find.byTooltip('Quay lại').last);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('travel-badges-hero-name')))
          .data,
      'Khởi hành',
    );

    api.refusePin = true;
    await tester.ensureVisible(_card('east_asia'));
    await tester.pumpAndSettle();
    await tester.tap(_card('east_asia'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('travel-badge-pin')));
    await _settle(tester);
    await tester.tap(find.byTooltip('Quay lại').last);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('travel-badges-hero-name')))
          .data,
      'Khởi hành',
    );
    expect(find.text('Chưa ghim được. Thử lại sau.'), findsOneWidget);
  });

  testWidgets('badge grid fits a narrow phone at large text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(home: TravelBadgesScreen(api: _PinApi())),
    );
    await _settle(tester);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(_card('global_explorer'), 200);
    expect(tester.takeException(), isNull);
    final card = tester.getSize(_card('global_explorer'));
    expect(card.width, greaterThanOrEqualTo(120));
    expect(
      tester
          .getSize(find.byKey(const ValueKey('travel-badges-filter-all')))
          .height,
      greaterThanOrEqualTo(44),
    );
  });
}
