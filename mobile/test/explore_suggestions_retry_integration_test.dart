import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/explore_screen.dart';
import 'package:soco/localization.dart';

class _SuggestionsRetryApi extends DemoApi {
  static const marker = 'fixture-suggestions-technical-detail';
  int suggestionReads = 0;
  final retryResponse = Completer<List<Json>>();

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path == '/api/users/suggestions') {
      suggestionReads++;
      if (suggestionReads == 1) throw const ApiError(marker, 503);
      return retryResponse.future;
    }
    return super.request(method, path, body);
  }
}

class _SuggestionsMetadataApi extends DemoApi {
  int suggestionReads = 0;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path == '/api/users/suggestions') {
      suggestionReads++;
      return <Json>[
        {
          'id': 81,
          'username': 'shared_groups_fixture',
          'displayName': 'Group Fixture',
          'online': false,
          'mutualGroups': 2,
          'reason': '2 nhóm chung',
        },
        {
          'id': 82,
          'username': 'mutual_friends_fixture',
          'displayName': 'Friend Fixture',
          'mutualFriendsCount': 3,
        },
        {
          'id': 83,
          'username': 'no_connection_metadata_fixture',
          'displayName': 'No Metadata Fixture',
          'mutualGroups': 0,
        },
      ];
    }
    return super.request(method, path, body);
  }
}

void main() {
  for (final compact in [false, true]) {
    testWidgets(
      'Explore distinguishes shared groups and mutual friends: compact=$compact',
      (tester) async {
        tester.view.physicalSize = compact
            ? const Size(320, 730)
            : const Size(900, 860);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final api = _SuggestionsMetadataApi();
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
        if (compact) {
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('explore-compact-people-card')),
            200,
            scrollable: find
                .descendant(
                  of: find.byKey(const ValueKey('explore-compact-all')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
        } else {
          final people = find.byKey(const ValueKey('explore-shortcut-people'));
          await tester.ensureVisible(people);
          await tester.tap(people);
          await tester.pumpAndSettle();
        }
        expect(find.textContaining('Shared groups: 2'), findsOneWidget);
        expect(find.textContaining('Mutual friends: 3'), findsOneWidget);
        expect(find.textContaining('Mutual friends: 2'), findsNothing);
        expect(find.textContaining('Shared groups: 0'), findsNothing);
        expect(find.textContaining('2 nhóm chung'), findsNothing);
        expect(api.suggestionReads, 1);
        final screenState = tester.state(find.byType(ExploreScreen));
        for (final (locale, groups, friends) in [
          ('vi', '2 nhóm chung', '3 bạn chung'),
          ('zh', '共同群组：2', '共同好友：3'),
          ('ja', '共通のグループ：2', '共通の友だち：3'),
          ('ko', '공통 그룹 2개', '공통 친구 3명'),
          ('en', 'Shared groups: 2', 'Mutual friends: 3'),
        ]) {
          await tester.pumpWidget(
            UiTranslations(
              locale: locale,
              messages: const {},
              child: MaterialApp(
                home: Scaffold(
                  body: ExploreScreen(api: api, query: ''),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.state(find.byType(ExploreScreen)), same(screenState));
          expect(find.textContaining(groups), findsOneWidget);
          expect(find.textContaining(friends), findsOneWidget);
          expect(
            find.textContaining(friends.replaceFirst('3', '2')),
            findsNothing,
          );
          expect(
            find.textContaining(groups.replaceFirst('2', '0')),
            findsNothing,
          );
          expect(api.suggestionReads, 1);
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Explore suggestion failure needs explicit retry: compact=$compact',
      (tester) async {
        tester.view.physicalSize = compact
            ? const Size(320, 730)
            : const Size(900, 860);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final api = _SuggestionsRetryApi();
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

        if (compact) {
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('explore-compact-suggestions-error')),
            200,
            scrollable: find
                .descendant(
                  of: find.byKey(const ValueKey('explore-compact-all')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
        } else {
          final people = find.byKey(const ValueKey('explore-shortcut-people'));
          await tester.ensureVisible(people);
          await tester.tap(people);
          await tester.pumpAndSettle();
        }

        final error = find.text('Could not load connection suggestions.');
        final empty = find.text(
          compact
              ? 'No connection suggestions yet. Try scanning in Nearby.'
              : 'No suggestions yet',
        );
        expect(api.suggestionReads, 1);
        expect(error, findsOneWidget);
        expect(empty, findsNothing);
        expect(find.textContaining(_SuggestionsRetryApi.marker), findsNothing);
        final retry = find.widgetWithText(OutlinedButton, 'Try again');
        await tester.ensureVisible(retry);
        await tester.pumpAndSettle();
        await tester.tap(retry);
        await tester.tap(retry);
        final readsWhilePending = api.suggestionReads;
        api.retryResponse.complete(<Json>[]);
        await tester.pumpAndSettle();

        expect(readsWhilePending, 2);
        expect(error, findsNothing);
        expect(retry, findsNothing);
        expect(empty, findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
