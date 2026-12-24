import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/feed/presentation/events_screen.dart';
import 'package:soco/features/interpretation/presentation/phrasebook_screen.dart';
import 'package:soco/features/places/presentation/saved_places_screen.dart';
import 'package:soco/features/profile/presentation/screens/travel_badge_detail_screen.dart';
import 'package:soco/features/profile/presentation/travel_badge_models.dart';
import 'package:soco/localization.dart';
import 'package:soco/theme.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Widget wrap(Widget child) => UiTranslations(
    messages: uiSourceMessages,
    locale: 'vi',
    child: MaterialApp(theme: buildSocoTheme(), home: child),
  );

  testWidgets('AI-08 Phrasebook switches language and toggles favorite', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(PhrasebookScreen(api: DemoApi())));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('phrase-fav-greet_hello')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('phrasebook-cat-fav')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('phrase-greet_hello')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('phrasebook-lang-ko')));
    await tester.pumpAndSettle();
    expect(find.textContaining('안녕하세요'), findsOneWidget);
  });

  testWidgets('DC-04 SavedPlacesScreen filters by category', (tester) async {
    await tester.pumpWidget(wrap(SavedPlacesScreen(api: DemoApi())));
    await tester.pumpAndSettle();
    expect(find.text('Cafe Workshop'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('places-cat-food')));
    await tester.pumpAndSettle();
    expect(find.text('Cafe Workshop'), findsNothing);
    expect(find.text('Bún chả Hương Liên'), findsOneWidget);
  });

  testWidgets('FD-09 SocialEventsScreen updates RSVP counts', (tester) async {
    await tester.pumpWidget(wrap(SocialEventsScreen(api: DemoApi())));
    await tester.pumpAndSettle();
    expect(find.textContaining('12 tham gia'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('event-rsvp-1-interested')));
    await tester.pumpAndSettle();
    expect(find.textContaining('11 tham gia'), findsOneWidget);
    expect(find.textContaining('6 quan tâm'), findsOneWidget);
  });

  testWidgets('BG-02/BG-03 TravelBadgeDetailScreen toggles layers and modal', (
    tester,
  ) async {
    final meta = travelBadgeCatalog['all_vietnam']!;
    await tester.pumpWidget(
      wrap(TravelBadgeDetailScreen.catalog(meta: meta, earned: true)),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('badge-layer-aura')),
      120,
    );
    await tester.tap(find.byKey(const ValueKey('badge-layer-aura')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('badge-preview-unlock')),
      120,
    );
    await tester.tap(find.byKey(const ValueKey('badge-preview-unlock')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('badge-unlock-modal')), findsOneWidget);
  });
}
