import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/profile/presentation/travel_passport_summary_screen.dart';
import 'package:soco/features/settings/presentation/storage_and_account_screen.dart';
import 'package:soco/features/travel/presentation/travel_expenses_screen.dart';
import 'package:soco/features/travel/presentation/travel_hub_screen.dart';
import 'package:soco/features/travel/presentation/travel_itinerary_screen.dart';
import 'package:soco/features/travel/presentation/travel_safety_screen.dart';
import 'package:soco/localization.dart';

class _StubTravelApi extends DemoApi {
  @override
  bool get isDemo => false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async => {
    'isOwner': true,
    'geographyStatus': 'ready',
    'provincesCount': 3,
    'provincesTotal': 34,
    'countriesCount': 2,
    'tripsCount': 2,
    'currentTrip': {
      'title': 'Tokyo — Kamakura 2026',
      'destination': 'Tokyo, JP',
    },
  };
}

Widget _wrap(Widget child, {String locale = 'vi'}) => UiTranslations(
  locale: locale,
  messages: const {},
  child: MaterialApp(
    locale: Locale(locale),
    theme: buildSocoDarkTheme(),
    home: child,
  ),
);

void main() {
  testWidgets(
    'TravelHub navigates to itinerary, expenses, utilities and safety',
    (tester) async {
      final api = _StubTravelApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(_wrap(TravelHubScreen(api: api)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('travel-hub-screen')), findsOneWidget);

      // Itinerary + add stop + toggle done + tabs
      await tester.tap(find.byKey(const ValueKey('travel-hub-itinerary')));
      await tester.pumpAndSettle();
      expect(find.byType(TravelItineraryScreen), findsOneWidget);
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), 'Sensoji Temple');
      await tester.tap(find.widgetWithText(FilledButton, 'Lưu thay đổi'));
      await tester.pumpAndSettle();
      expect(find.text('Sensoji Temple'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('travel-plan-tab-1')));
      await tester.pumpAndSettle();
      expect(find.text('JL-7084A'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('travel-plan-tab-2')));
      await tester.pumpAndSettle();
      expect(find.text('Shibuya Crossing'), findsOneWidget);
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pumpAndSettle();

      // Utilities currency converter
      final utilRow = find.byKey(const ValueKey('travel-hub-utilities'));
      await tester.scrollUntilVisible(
        utilRow,
        120,
        scrollable: find
            .descendant(
              of: find.byType(ListView).last,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(utilRow);
      await tester.pumpAndSettle();
      expect(find.byType(TravelExpensesScreen), findsOneWidget);
      expect(find.text('JPY'), findsOneWidget);
      expect(find.text('VND'), findsOneWidget);
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pumpAndSettle();

      // Safety country switch + 409 conflict resolution
      final safetyRow = find.byKey(const ValueKey('travel-hub-safety'));
      await tester.scrollUntilVisible(
        safetyRow,
        120,
        scrollable: find
            .descendant(
              of: find.byType(ListView).last,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(safetyRow);
      await tester.pumpAndSettle();
      expect(find.byType(TravelSafetyScreen), findsOneWidget);
      await tester.tap(find.text('JP'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('VN').last);
      await tester.pumpAndSettle();
      expect(find.text('113'), findsOneWidget);
      expect(find.text('115'), findsOneWidget);
      final keepLocal = find.text('Giữ bản máy');
      await tester.ensureVisible(keepLocal);
      await tester.pumpAndSettle();
      await tester.tap(keepLocal);
      await tester.pumpAndSettle();
      expect(find.text('Đã chọn giữ bản trên thiết bị.'), findsOneWidget);
    },
  );

  testWidgets('StorageAndAccount handles clear cache, backup and delete', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(const StorageAndAccountScreen()));
    await tester.pumpAndSettle();
    expect(find.text('142.5 MB'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Xóa bộ nhớ đệm'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Xóa bộ nhớ đệm').last);
    await tester.pumpAndSettle();
    expect(find.text('0.0 MB'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('settings07-tab-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Xuất tóm tắt dữ liệu'));
    await tester.pumpAndSettle();
    expect(find.text('Đã tạo bản tóm tắt sao lưu cục bộ.'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Xóa tài khoản'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'DELETE');
    await tester.tap(find.widgetWithText(FilledButton, 'Xóa tài khoản'));
    await tester.pumpAndSettle();
    expect(
      find.text('Chế độ xem trước: chưa xóa tài khoản trên máy chủ.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('settings07-tab-2')));
    await tester.pumpAndSettle();
    expect(find.text('Camera'), findsOneWidget);
    expect(find.text('Microphone'), findsOneWidget);
  });

  testWidgets('TravelPassportSummary opens TravelHubScreen', (tester) async {
    final api = _StubTravelApi();
    addTearDown(api.dispose);
    await tester.pumpWidget(_wrap(TravelPassportSummaryScreen(api: api)));
    await tester.pumpAndSettle();
    final hubRow = find.byKey(const ValueKey('passport-open-travel-hub'));
    await tester.scrollUntilVisible(
        hubRow,
        120,
        scrollable: find
            .descendant(
              of: find.byType(ListView).last,
              matching: find.byType(Scrollable),
            )
            .first,
      );
    await tester.tap(hubRow);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('travel-hub-screen')), findsOneWidget);
  });

  testWidgets('new travelHub and settings07 keys exist in all 5 locales', (
    tester,
  ) async {
    const requiredKeys = [
      'common.cancel',
      'common.save',
      'travelHub.title',
      'travelHub.itinerary',
      'travelHub.docs',
      'travelHub.journal',
      'travelHub.expenses',
      'travelHub.utilities',
      'travelHub.safety',
      'travelHub.addStop',
      'travelHub.addJournal',
      'travelHub.addExpense',
      'travelHub.youGetBack',
      'travelHub.youOwe',
      'travelHub.keptLocal',
      'travelHub.keptServer',
      'settings07.storage',
      'settings07.backup',
      'settings07.permissions',
      'settings07.clearCache',
      'settings07.deleteAccount',
    ];
    for (final lang in ['vi', 'en', 'zh', 'ja', 'ko']) {
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: SingleChildScrollView(
              child: Builder(
                builder: (context) => Column(
                  children: [
                    for (final key in requiredKeys)
                      Text('$lang:$key=${tr(context, key)}'),
                  ],
                ),
              ),
            ),
          ),
          locale: lang,
        ),
      );
      await tester.pump();
      for (final key in requiredKeys) {
        expect(
          find.textContaining('$lang:$key=$key'),
          findsNothing,
          reason: 'Missing $key for $lang',
        );
      }
    }
  });
}
