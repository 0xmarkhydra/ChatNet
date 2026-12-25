import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/explore_screen.dart';
import 'package:soco/localization.dart';

void main() {
  test(
    'Public community demo filters and keeps join state per demo session',
    () async {
      final api = DemoApi();
      final fresh = DemoApi();
      addTearDown(api.dispose);
      addTearDown(fresh.dispose);
      const directory = '/api/groups/public';
      expect(
        objects(await api.request('GET', '$directory?limit=1')),
        hasLength(1),
      );
      final travel = objects(
        await api.request('GET', '$directory?q=travel'),
      ).single;
      expect(travel['name'], 'Weekend Explorers');
      expect(
        object(await api.request('POST', '/api/groups/8102/join'))['status'],
        'pending',
      );
      expect(
        object(await api.request('POST', '/api/groups/8102/join'))['status'],
        'pending',
      );
      expect(objects(await api.request('GET', '$directory?q=travel')), isEmpty);
      expect(
        objects(await fresh.request('GET', '$directory?q=travel')),
        hasLength(1),
      );
      await expectLater(
        api.request('POST', '/api/groups/9999/join'),
        throwsA(isA<ApiError>()),
      );
    },
  );

  testWidgets(
    'P11 Explore loads and joins a public group using the real DemoApi',
    (tester) async {
      tester.view.physicalSize = const Size(900, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = DemoApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        UiTranslations(
          locale: 'en',
          messages: const {},
          child: MaterialApp(
            home: Scaffold(
              body: ExploreScreen(api: api, query: ''),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('explore-shortcut-communities')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Design Studio'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('explore-community-stale-error')),
        findsNothing,
      );
      final join = find.widgetWithText(OutlinedButton, 'Join').first;
      await tester.ensureVisible(join);
      await tester.tap(join);
      await tester.pumpAndSettle();
      expect(find.text('You joined the community.'), findsOneWidget);
      expect(find.text('Design Studio'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
