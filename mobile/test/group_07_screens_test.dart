import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/profile/presentation/travel_passport_summary_screen.dart';
import 'package:soco/features/settings/presentation/storage_and_account_screen.dart';
import 'package:soco/features/travel/presentation/travel_expenses_screen.dart';
import 'package:soco/features/travel/presentation/travel_hub_screen.dart';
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
    'image cache reports real bytes and clears only after confirmation',
    (tester) async {
      final cache = PaintingBinding.instance.imageCache;
      cache.clear();
      cache.clearLiveImages();
      addTearDown(() {
        cache.clear();
        cache.clearLiveImages();
      });
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder);
      final picture = recorder.endRecording();
      final image = picture.toImageSync(512, 512);
      picture.dispose();
      cache.putIfAbsent(
        'storage-fixture',
        () =>
            OneFrameImageStreamCompleter(Future.value(ImageInfo(image: image))),
      );
      await tester.pump();
      final bytes = cache.currentSizeBytes;
      expect(bytes, 512 * 512 * 4);
      await tester.pumpWidget(_wrap(const StorageAndAccountScreen()));
      await tester.pumpAndSettle();
      final size = find.byKey(const ValueKey('storage-image-size'));
      expect(tester.widget<Text>(size).data, '1,0 MB');
      final clear = find.byKey(const ValueKey('storage-clear'));
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(cache.currentSizeBytes, bytes);
      await tester.tap(find.byKey(const ValueKey('storage-clear-cancel')));
      await tester.pumpAndSettle();
      expect(cache.currentSizeBytes, bytes);
      await tester.tap(clear);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('storage-clear-confirm')));
      await tester.pumpAndSettle();
      expect(cache.currentSizeBytes, 0);
      expect(tester.widget<Text>(size).data, '0,0 MB');
      expect(tester.widget<FilledButton>(clear).enabled, isFalse);
    },
  );

  testWidgets('TravelHub navigates to expenses, utilities and safety', (
    tester,
  ) async {
    final api = _StubTravelApi();
    addTearDown(api.dispose);
    await tester.pumpWidget(_wrap(TravelHubScreen(api: api)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('travel-hub-screen')), findsOneWidget);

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
    await tester.ensureVisible(utilRow);
    await tester.pumpAndSettle();
    await tester.tap(utilRow);
    await tester.pumpAndSettle();
    expect(find.byType(TravelExpensesScreen), findsOneWidget);
    expect(find.text('JPY'), findsOneWidget);
    expect(find.text('VND'), findsOneWidget);
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();

    // Safety opens without a trip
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
    await tester.ensureVisible(safetyRow);
    await tester.pumpAndSettle();
    await tester.tap(safetyRow);
    await tester.pumpAndSettle();
    expect(find.byType(TravelSafetyScreen), findsOneWidget);
    expect(find.text('Chọn nơi bạn đang ở'), findsOneWidget);
  });

  testWidgets('StorageAndAccount shows only what is real', (tester) async {
    await tester.pumpWidget(_wrap(const StorageAndAccountScreen()));
    await tester.pumpAndSettle();
    final clear = find.byKey(const ValueKey('storage-clear'));
    if (tester.widget<FilledButton>(clear).enabled) {
      await tester.tap(clear);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('storage-clear-confirm')));
      await tester.pumpAndSettle();
    }
    expect(find.text('0,0 MB'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);

    await tester.tap(find.byKey(const ValueKey('settings07-tab-1')));
    await tester.pumpAndSettle();
    expect(find.text('Xóa tài khoản'), findsOneWidget);
    expect(find.text('Chưa có'), findsNWidgets(2));
    expect(find.textContaining('Máy chủ chưa mở'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('settings07-tab-2')));
    await tester.pumpAndSettle();
    expect(find.text('Máy ảnh'), findsOneWidget);
    expect(find.text('Micro'), findsOneWidget);
  });

  testWidgets('TravelPassportSummary opens TravelHubScreen', (tester) async {
    final api = _StubTravelApi();
    addTearDown(api.dispose);
    await tester.pumpWidget(
      _wrap(
        TravelPassportSummaryScreen(
          api: api,
          travelHubBuilder: (_) => TravelHubScreen(api: api),
        ),
      ),
    );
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

  testWidgets('TravelHub composes the passport round trip with its API', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _StubTravelApi();
    addTearDown(api.dispose);
    await tester.pumpWidget(_wrap(TravelHubScreen(api: api)));
    await tester.pumpAndSettle();
    final passportRow = find.byKey(const ValueKey('travel-hub-passport'));
    await tester.scrollUntilVisible(
      passportRow,
      120,
      scrollable: find
          .descendant(
            of: find.byType(ListView).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(passportRow);
    await tester.pumpAndSettle();
    expect(passportRow.hitTestable(), findsOneWidget);
    await tester.tap(passportRow);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TravelPassportSummaryScreen>(
            find.byType(TravelPassportSummaryScreen),
          )
          .api,
      same(api),
    );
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
    await tester.ensureVisible(hubRow);
    await tester.pumpAndSettle();
    expect(hubRow.hitTestable(), findsOneWidget);
    await tester.tap(hubRow);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TravelHubScreen>(find.byType(TravelHubScreen)).api,
      same(api),
    );
    expect(tester.takeException(), isNull);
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
      'money.youReceive',
      'money.youSend',
      'safety.start',
      'tripDocs.add',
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
      await tester.pumpAndSettle();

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
