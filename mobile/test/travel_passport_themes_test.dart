import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/profile/data/travel_passport_themes.dart';
import 'package:soco/features/profile/presentation/travel_passport_summary_screen.dart';

class _StubPassportApi extends DemoApi {
  @override
  bool get isDemo => true;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async => {
    'isOwner': true,
    'geographyStatus': 'ready',
    'provincesCount': 18,
    'provincesTotal': 34,
    'countriesCount': 14,
    'badgesCount': 4,
    'currentTrip': {'title': 'Tokyo 2026', 'destination': 'Tokyo, JP'},
  };
}

void main() {
  tearDown(() => passportThemeNotifier.value = 'obsidian');

  test('all 34 Vietnam province themes have bundled JPG assets', () {
    expect(kTravelPassportThemes.length, 35);
    for (final theme in kTravelPassportThemes) {
      if (theme.assetPath == null) continue;
      final file = File(theme.assetPath!);
      expect(file.existsSync(), isTrue, reason: 'Missing ${theme.assetPath}');
      expect(file.lengthSync(), greaterThan(4000));
    }
  });

  testWidgets(
    'passport theme sheet filters regions and switches active theme',
    (tester) async {
      final api = _StubPassportApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSocoDarkTheme(),
          home: Scaffold(
            body: TravelPassportCard(api: api, onOpen: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('VN EDITION · 2026'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('profile-passport-theme-open')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('passport-theme-grid')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('passport-theme-option-01')));
      await tester.pumpAndSettle();
      expect(passportThemeNotifier.value, '01');
      expect(find.text('HÀ NỘI EDITION · 2026'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('passport-theme-region-central')),
      );
      await tester.pumpAndSettle();
      final option48 = find.byKey(const ValueKey('passport-theme-option-48'));
      await tester.scrollUntilVisible(
        option48,
        180,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('passport-theme-grid')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(option48);
      await tester.pumpAndSettle();
      await tester.tap(option48);
      await tester.pumpAndSettle();
      expect(passportThemeNotifier.value, '48');
      expect(find.text('ĐÀ NẴNG EDITION · 2026'), findsOneWidget);
    },
  );
}
