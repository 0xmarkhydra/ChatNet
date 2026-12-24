import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/i18n/travel_badge_messages.dart';
import 'package:soco/features/profile/models/travel_badge_level.dart';
import 'package:soco/features/profile/presentation/travel_badge_gallery.dart';
import 'package:soco/localization.dart';

void main() {
  const goals = [1, 3, 7, 15, 30];
  final codes = travelBadgeMessages['vi']!.keys
      .where((key) => key.startsWith('travel.badge_'))
      .map((key) => key.substring('travel.badge_'.length))
      .toList();

  test('parses known badges and skips malformed or newer ones', () {
    final levels = TravelBadgeLevel.parse([
      {'code': 'hoian', 'level': 3, 'value': 9, 'goals': goals},
      {'code': 'from_a_newer_server', 'level': 1, 'value': 1, 'goals': goals},
      {'code': 'hue', 'level': 6, 'value': 9, 'goals': goals},
      {
        'code': 'hue',
        'level': 1,
        'value': 1,
        'goals': [1],
      },
      'hue',
    ]);
    expect(levels.single.code, 'hoian');
    expect(TravelBadgeLevel.parse(null), isEmpty);
  });

  test('all five languages cover the same badge copy', () {
    expect(codes, hasLength(30));
    for (final locale in ['en', 'zh', 'ja', 'ko']) {
      expect(
        travelBadgeMessages[locale]!.keys.toSet(),
        travelBadgeMessages['vi']!.keys.toSet(),
      );
    }
  });

  for (final locale in ['vi', 'en', 'zh', 'ja', 'ko']) {
    testWidgets('shows levels and conditions on a phone in $locale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final copy = travelBadgeMessages[locale]!;
      await tester.pumpWidget(
        UiTranslations(
          messages: const {},
          locale: locale,
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: TravelBadgeGallery(
                  earned: const {'first_checkin'},
                  preview: false,
                  levels: [
                    for (final code in codes)
                      TravelBadgeLevel(
                        code: code,
                        level: code == 'hoian' ? 3 : 0,
                        value: code == 'hoian' ? 9 : 0,
                        goals: goals,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      for (final code in codes) {
        expect(find.byKey(ValueKey('badge-$code')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('badge-first_checkin')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('badge-hoian')));
      await tester.tap(find.byKey(const ValueKey('badge-hoian')));
      await tester.pumpAndSettle();
      expect(find.text(copy['travel.badgeRule_hoian']!), findsOneWidget);
      expect(find.text(copy['travel.badgeGold']!), findsWidgets);
      expect(find.text('9 / 15'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
