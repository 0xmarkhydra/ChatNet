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
  'travel.overview',
  'travel.unlocked',
  'travel.locked',
  'travel.all',
  'travel.badgeDetails',
  'travel.first_checkin',
  'travel.ten_provinces',
  'travel.three_countries',
  'travel.all_vietnam',
  'travel.five_shared_trips',
  'travel.east_asia',
  'travel.ten_countries',
  'travel.food',
  'travel.global',
  'travel.share',
  'travel.emptyBadges',
  'travel.shareFailed',
  'travel.mode',
  'travel.badges',
  'travel.current',
  'travel.stop',
  'travel.hub',
  'travel.destination',
  'travel.open',
  'travel.tools',
  'travel.explore',
  'travel.filter',
  'feed.followingTab',
  'feed.forYouTab',
  'chat.savedTitle',
  'chat.localNote',
  'chat.removeNote',
  'chat.saveText',
  'chat.localError',
  'travel.tripsCount',
  'travel.today',
  'travel.todayPlan',
  'travel.passportTitle',
];

void main() {
  testWidgets('Travel Mode banner, saved notes and feed filters at 390', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    api.posts.first['content'] = '#travel';
    api.session!['user']['demoPassport'] = {
      'isOwner': true,
      'geographyStatus': 'ready',
      'provincesVisited': 18,
      'provincesTotal': 34,
      'countriesCount': 14,
      'badges': ['first_checkin', 'ten_provinces'],
      'tripsCount': 4,
      'currentTrip': {
        'id': 'osaka',
        'title': 'Osaka',
        'startDate': DateTime.now().toUtc().toIso8601String().substring(0, 10),
        'endDate': DateTime.now()
            .toUtc()
            .add(const Duration(days: 2))
            .toIso8601String()
            .substring(0, 10),
      },
    };
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    Finder key(String id) => find.byKey(ValueKey(id));
    Future<void> tap(Finder item) async {
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    expect(find.textContaining('Osaka'), findsOneWidget);
    await tap(key('travel-mode-tools'));
    expect(find.text('Sovo Travel Hub'), findsOneWidget);
    await tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextButton),
      ),
    );
    await tap(key('saved-messages'));
    await tester.enterText(find.byType(TextField).last, 'pass 123');
    await tap(key('saved-add'));
    expect(find.text('pass 123'), findsWidgets);
    await tap(find.byType(CloseButton).last);
    expect(find.text('pass 123'), findsOneWidget);
    await tap(key('saved-messages'));
    await tap(find.byTooltip('Xóa ghi chú'));
    await tap(find.byType(CloseButton).last);
    expect(find.text('pass 123'), findsNothing);
    await tap(key('nav-feed'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(key('feed-timeline-canvas'), findsOneWidget);
    expect(key('filter-feed.forYouTab'), findsOneWidget);
    await tester.drag(key('filter-feed.forYouTab'), const Offset(-600, 0));
    await tester.pumpAndSettle();
    await tester.ensureVisible(key('filter-travel.filter'));
    await tester.pumpAndSettle();
    await tap(key('filter-travel.filter'));
    expect(key('feed-row-1'), findsOneWidget);
    expect(key('feed-row-2'), findsNothing);
    await tester.drag(key('filter-travel.filter'), const Offset(600, 0));
    await tester.pumpAndSettle();
    await tester.ensureVisible(key('filter-feed.followingTab'));
    await tester.pumpAndSettle();
    await tap(key('filter-feed.followingTab'));
    expect(key('feed-row-1'), findsOneWidget);
    await tap(key('nav-profile'));
    expect(find.text('18 / 34'), findsOneWidget);
    await tap(key('profile-passport-open'));
    expect(key('travel-summary-provinces'), findsOneWidget);
    await tap(key('passport-badges'));
    await tap(key('badge-first_checkin'));
    expect(find.text('Chi tiết Huy hiệu'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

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
      await tester.tap(find.byKey(const ValueKey('nav-discover')));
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

  testWidgets('SOCCO-186 standalone Explore opens search inside the header', (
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
    final search = find.byKey(const ValueKey('explore-search'));
    expect(search.hitTestable(), findsOneWidget);
    expect(find.byKey(const ValueKey('explore-map')), findsOneWidget);
    expect(find.byKey(const ValueKey('explore-compact-search')), findsNothing);
    await tester.tap(search);
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('explore-compact-search'));
    expect(input, findsOneWidget);
    expect(find.byKey(const ValueKey('explore-map')), findsNothing);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(of: input, matching: find.byType(EditableText)),
          )
          .focusNode
          .hasFocus,
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('header-search-close')));
    await tester.pumpAndSettle();
    expect(input, findsNothing);
    expect(search.hitTestable(), findsOneWidget);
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
