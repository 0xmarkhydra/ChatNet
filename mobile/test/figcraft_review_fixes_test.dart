import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/auth_copy.dart';
import 'package:soco/demo.dart';
import 'package:soco/explore_screen.dart';
import 'package:soco/localization.dart';

class _SuggestionFailureApi extends DemoApi {
  int suggestionReads = 0;
  bool failSuggestions = true;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path == '/api/users/suggestions') {
      suggestionReads++;
      if (failSuggestions) throw StateError('synthetic suggestions failure');
    }
    return super.request(method, path, body);
  }
}

const _newKeys = [
  'search.hint',
  'search.tab.all',
  'search.tab.messages',
  'search.tab.people',
  'search.tab.posts',
  'search.tab.market',
  'search.empty',
  'search.section.chats',
  'search.section.people',
  'search.section.postsMarket',
  'search.recent',
  'search.clearHistory',
  'search.message',
  'profile.verified',
  'profile.unverified',
  'profile.shop',
  'common.back',
  'common.close',
  'common.clearSearch',
  'contacts.addFriend',
  'contacts.messageFriend',
  'contacts.callFriend',
  'market.addToCart',
  'market.decreaseQuantity',
  'market.increaseQuantity',
  'feed.refreshFailed',
];

void main() {
  for (final locale in ['vi', 'en', 'zh', 'ja', 'ko']) {
    testWidgets('SOCCO-198 new UI keys are bundled for $locale', (
      tester,
    ) async {
      final resolved = <String, String>{};
      await tester.pumpWidget(
        UiTranslations(
          // No runtime bundle: the copy must come from the app itself.
          messages: const {},
          locale: locale,
          child: Builder(
            builder: (context) {
              for (final key in _newKeys) {
                resolved[key] = tr(context, key);
              }
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      for (final key in _newKeys) {
        expect(resolved[key], isNot(key), reason: '$key missing for $locale');
        expect(resolved[key], isNotEmpty);
      }
    });
  }

  test('SOCCO-198 sign-in method copy covers zh, ja and ko', () {
    for (final entry in authMethodCopy.entries) {
      for (final locale in ['zh', 'ja', 'ko']) {
        final value = entry.value[locale];
        expect(value, isNotNull, reason: '${entry.key} missing $locale');
        expect(value!.trim(), isNotEmpty);
        expect(value, isNot(entry.key));
      }
    }
  });

  testWidgets(
    'SOCCO-186 compact Explore exposes the shared search and filters Nearby',
    (tester) async {
      tester.view.physicalSize = const Size(375, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(SocoApp(api: DemoApi()));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-discover')).hitTestable());
      await tester.pumpAndSettle();

      final search = find.byKey(const ValueKey('explore-search'));
      expect(search.hitTestable(), findsOneWidget);
      expect(find.byTooltip('Tìm kiếm'), findsWidgets);
      expect(tester.getSize(search).shortestSide, greaterThanOrEqualTo(44));
      await tester.tap(search);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('header-search-close')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('SOCCO-186 standalone Explore keeps the map-only header', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExploreScreen(api: DemoApi(), query: ''),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('explore-search')), findsNothing);
    expect(find.byKey(const ValueKey('explore-map')), findsOneWidget);
  });

  testWidgets('SOCCO-186 compact suggestions failure offers Retry', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _SuggestionFailureApi();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExploreScreen(api: api, query: ''),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final error = find.byKey(
      const ValueKey('explore-compact-suggestions-error'),
    );
    await tester.scrollUntilVisible(
      error,
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('explore-compact-all')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(error, findsOneWidget);
    final reads = api.suggestionReads;
    api.failSuggestions = false;
    await tester.tap(
      find.descendant(of: error, matching: find.byType(OutlinedButton)),
    );
    await tester.pumpAndSettle();
    expect(api.suggestionReads, reads + 1);
    expect(error, findsNothing);
  });
}
