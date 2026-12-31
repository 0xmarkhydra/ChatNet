import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/explore_screen.dart';
import 'package:soco/localization.dart';

class _ExploreFriendFailureApi extends DemoApi {
  _ExploreFriendFailureApi({required this.direction});

  static const marker = 'fixture-friend-technical-detail';
  static const person = <String, dynamic>{
    'id': 701,
    'username': 'fixture_friend',
    'displayName': 'Fixture Friend',
  };
  final String direction;
  final attempts = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path == '/api/users/suggestions') {
      return <Json>[person];
    }
    if (method == 'GET' && path == '/api/friends') {
      return <Json>[];
    }
    if (method == 'GET' && path == '/api/friends/requests') {
      return <Json>[
        if (direction != 'none') {'id': 701, 'direction': direction},
      ];
    }
    if ((method == 'POST' || method == 'DELETE') &&
        Uri.parse(path).path.startsWith('/api/friends/701')) {
      attempts.add('$method $path');
      throw const ApiError(marker, 503);
    }
    return super.request(method, path, body);
  }
}

class _ExploreFriendLabelsApi extends DemoApi {
  static const fixturePeople = <Json>[
    {'id': 701, 'username': 'fixture_new', 'displayName': 'Fixture New'},
    {
      'id': 702,
      'username': 'fixture_incoming',
      'displayName': 'Fixture Incoming',
    },
    {
      'id': 703,
      'username': 'fixture_outgoing',
      'displayName': 'Fixture Outgoing',
    },
  ];
  final writes = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path.startsWith('/api/groups/public?')) {
      return <Json>[];
    }
    if (method == 'GET' && path == '/api/users/suggestions') {
      return fixturePeople;
    }
    if (method == 'GET' && path == '/api/friends') return <Json>[];
    if (method == 'GET' && path == '/api/friends/requests') {
      return <Json>[
        {'id': 702, 'direction': 'incoming'},
        {'id': 703, 'direction': 'outgoing'},
      ];
    }
    if (method != 'GET') {
      writes.add('$method $path');
      throw StateError('Label fixture must not write.');
    }
    return super.request(method, path, body);
  }
}

class _DelayedRelationshipFixture extends DemoApi {
  final first = Completer<List<Json>>();
  int relationshipReads = 0;
  final writes = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path == '/api/users/suggestions') {
      return <Json>[_ExploreFriendFailureApi.person];
    }
    if (method == 'GET' && path == '/api/friends') return <Json>[];
    if (method == 'GET' && path == '/api/friends/requests') {
      relationshipReads++;
      if (relationshipReads == 1) return first.future;
      return <Json>[
        {'id': 701, 'direction': 'outgoing'},
      ];
    }
    if (method == 'POST' && path == '/api/friends/701') {
      writes.add(path);
      return {'status': 'pending'};
    }
    return super.request(method, path, body);
  }
}

void main() {
  const actionLabels = {
    'vi': ['Kết bạn', 'Chấp nhận', 'Hủy lời mời'],
    'en': ['Add friend', 'Accept', 'Cancel request'],
    'zh': ['添加好友', '接受', '取消申请'],
    'ja': ['友だち追加', '承認', 'リクエストを取り消す'],
    'ko': ['친구 추가', '수락', '요청 취소'],
  };
  for (final locale in ['vi', 'en', 'zh', 'ja', 'ko']) {
    testWidgets('Explore friend labels match relationship: $locale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _ExploreFriendLabelsApi();
      addTearDown(api.dispose);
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
      final people = find.byKey(const ValueKey('explore-shortcut-people'));
      await tester.ensureVisible(people);
      await tester.tap(people);
      await tester.pumpAndSettle();

      for (
        var index = 0;
        index < _ExploreFriendLabelsApi.fixturePeople.length;
        index++
      ) {
        final name =
            _ExploreFriendLabelsApi.fixturePeople[index]['displayName']
                as String;
        final tile = find.widgetWithText(ListTile, name);
        expect(
          find.descendant(
            of: tile,
            matching: find.widgetWithText(
              TextButton,
              actionLabels[locale]![index],
            ),
          ),
          findsOneWidget,
        );
      }
      expect(api.writes, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Explore compact Japanese cancel label fits at 320', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
    final api = _ExploreFriendLabelsApi();
    addTearDown(api.dispose);
    await tester.pumpWidget(
      UiTranslations(
        locale: 'ja',
        messages: const {},
        child: MaterialApp(
          home: Scaffold(
            body: ExploreScreen(api: api, query: ''),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final row = find.byKey(const ValueKey('explore-person-703'));
    final all = find.byKey(const ValueKey('explore-compact-all'));
    await tester.scrollUntilVisible(
      row,
      100,
      scrollable: find
          .descendant(of: all, matching: find.byType(Scrollable))
          .first,
    );
    await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
    await tester.pumpAndSettle();
    expect(row.hitTestable(), findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text(actionLabels['ja']![2])),
      findsOneWidget,
    );
    expect(api.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  const cases = {
    'none': ('Add friend', 'POST /api/friends/701'),
    'incoming': ('Accept', 'POST /api/friends/701/accept'),
    'outgoing': (
      'Cancel request',
      'DELETE /api/friends/701?direction=outgoing',
    ),
  };
  for (final entry in cases.entries) {
    testWidgets('Explore friend failure is safe: ${entry.key}', (tester) async {
      tester.view.physicalSize = const Size(900, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _ExploreFriendFailureApi(direction: entry.key);
      addTearDown(api.dispose);
      Json? opened;
      await tester.pumpWidget(
        UiTranslations(
          locale: 'en',
          messages: const {},
          child: MaterialApp(
            home: Scaffold(
              body: ExploreScreen(
                api: api,
                query: '',
                onOpenConversation: (room) => opened = room,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final people = find.byKey(const ValueKey('explore-shortcut-people'));
      await tester.ensureVisible(people);
      await tester.tap(people);
      await tester.pumpAndSettle();
      final tile = find.widgetWithText(ListTile, 'Fixture Friend');
      final (label, request) = entry.value;
      final action = find.descendant(
        of: tile,
        matching: find.widgetWithText(TextButton, label),
      );
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();

      expect(find.text('Could not update the friend request.'), findsOneWidget);
      expect(
        find.textContaining(_ExploreFriendFailureApi.marker),
        findsNothing,
      );
      expect(tester.widget<TextButton>(action).onPressed, isNotNull);
      expect(api.attempts, [request]);
      expect(opened, isNull);
      expect(tester.takeException(), isNull);
    });
  }

  for (final fails in [false, true]) {
    testWidgets(
      'Explore invite reconciles a pre-action relationship read: $fails',
      (tester) async {
        tester.view.physicalSize = const Size(900, 860);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final api = _DelayedRelationshipFixture();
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
        final people = find.byKey(const ValueKey('explore-shortcut-people'));
        await tester.ensureVisible(people);
        await tester.tap(people);
        await tester.pumpAndSettle();
        final tile = find.widgetWithText(ListTile, 'Fixture Friend');
        final invite = find.descendant(
          of: tile,
          matching: find.widgetWithText(TextButton, 'Add friend'),
        );
        expect(api.relationshipReads, 1);
        await tester.ensureVisible(invite);
        await tester.tap(invite);
        await tester.pumpAndSettle();
        expect(api.writes, ['/api/friends/701']);
        // The acknowledged action must not wait for the old directory read.
        expect(api.relationshipReads, 2);
        expect(
          find.descendant(
            of: tile,
            matching: find.widgetWithText(TextButton, 'Cancel request'),
          ),
          findsOneWidget,
        );
        if (fails) {
          api.first.completeError(const ApiError('fixture old read failed'));
        } else {
          api.first.complete(<Json>[]);
        }
        await tester.pumpAndSettle();
        expect(api.relationshipReads, 2);
        expect(
          find.descendant(
            of: tile,
            matching: find.widgetWithText(TextButton, 'Cancel request'),
          ),
          findsOneWidget,
        );
        expect(api.writes, ['/api/friends/701']);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  }
}
