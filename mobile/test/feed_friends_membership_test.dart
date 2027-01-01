import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/core/theme/soco_shad_theme.dart';
import 'package:soco/core/widgets/sovo_refresh.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_screen.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

class _FeedApi extends DemoApi {
  var friendsReads = 0;
  List<Json>? olderEntries;
  final olderRequests = <Uri>[];

  final entries = <Json>[
    for (final (id, author) in [
      (401, 'linhnguyen'),
      (402, 'minhanh'),
      (403, 'topicfan'),
    ])
      {
        'id': id,
        'author': author,
        'content': 'Fixture $id',
        'likes': 0,
        'liked': false,
        'comments': <Json>[],
        'createdAt': '2026-12-21T01:02:03Z',
      },
  ];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path == '/api/friends') friendsReads++;
    final uri = Uri.parse(path);
    if (method == 'GET' && uri.path == '/api/posts') {
      if (uri.queryParameters.containsKey('before')) {
        olderRequests.add(uri);
        return olderEntries ?? [];
      }
      return entries;
    }
    return super.request(method, path, body);
  }
}

class _FeedPagingApi extends DemoApi {
  int firstReads = 0;
  final pageCursors = <String>[];
  final oldPage = Completer<List<Json>>();
  Completer<List<Json>>? pendingRefresh;

  List<Json> page(int top, int length) => [
    for (var i = 0; i < length; i++)
      {
        'id': top - i,
        'author': 'sample',
        'content': 'Fixture post ${top - i}',
        'likes': 0,
        'liked': false,
        'comments': <Json>[],
        'attachments': <Json>[],
        'createdAt': '2026-12-21T01:02:03Z',
      },
  ];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final uri = Uri.parse(path);
    if (method == 'GET' && uri.path == '/api/posts') {
      final before = uri.queryParameters['before'];
      if (before != null) {
        pageCursors.add(before);
        if (before == '16') return oldPage.future;
        return page(30, 1);
      }
      firstReads++;
      if (firstReads > 1 && pendingRefresh != null) {
        return pendingRefresh!.future;
      }
      return page(firstReads == 1 ? 30 : 45, 15);
    }
    if (method == 'GET' && uri.path == '/api/stories') return <Json>[];
    return super.request(method, path, body);
  }
}

class _FollowingCursorApi extends _FeedPagingApi {
  final followingCursors = <String?>[];
  int homeReads = 0;
  int storyReads = 0;
  bool failHome = false;
  bool failStories = false;
  bool failFirstPage = false;
  bool _failed = false;
  bool simpleHead = false;
  bool ownPosts = false;
  final deletedIds = <int>[];

  @override
  List<Json> page(int top, int length) => [
    for (final item in super.page(top, length))
      {...item, if (ownPosts) 'author': user['username']},
  ];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final uri = Uri.parse(path);
    if (method == 'DELETE' && uri.pathSegments.length == 3 &&
        uri.pathSegments[0] == 'api' && uri.pathSegments[1] == 'posts') {
      deletedIds.add(int.parse(uri.pathSegments[2]));
      return <String, dynamic>{};
    }
    if (method == 'GET' && uri.path == '/api/posts') {
      if (uri.queryParameters['scope'] != 'following') {
        homeReads++;
        if (failHome) throw const ApiError('fixture home unavailable');
        return page(100, 1);
      }
      final before = uri.queryParameters['before'];
      followingCursors.add(before);
      if (before == null) {
        return simpleHead ? page(30, 15) : [...page(30, 14), page(20, 1).single];
      }
      if (failFirstPage && !_failed) {
        _failed = true;
        throw const ApiError('fixture following page failed');
      }
      if (simpleHead) return page(15, 2);
      if (before == '20') {
        return [...List.generate(14, (_) => page(18, 1).single), page(17, 1).single];
      }
      if (before == '17') {
        return [...List.generate(14, (_) => page(16, 1).single), page(17, 1).single];
      }
      return <Json>[];
    }
    if (method == 'GET' && uri.path == '/api/stories') {
      storyReads++;
      if (failStories) throw const ApiError('fixture stories unavailable');
      return <Json>[];
    }
    return super.request(method, path, body);
  }
}

Future<void> _open(WidgetTester tester, _FeedPagingApi api) async {
  tester.view.physicalSize = const Size(390, 5500);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(api.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [apiProvider.overrideWithValue(api)],
      child: MaterialApp(
        theme: buildSocoTheme(),
        builder: (_, child) => ShadTheme(
          data: socoShadTheme,
          child: ShadAppBuilder(child: child),
        ),
        home: Scaffold(
          body: FeedScreen(api: api, query: ''),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _startPage(WidgetTester tester, _FeedPagingApi api) async {
  final button = find.byType(OutlinedButton).last;
  await tester.ensureVisible(button);
  await tester.pump();
  if (api.pageCursors.isEmpty) {
    await tester.tap(button);
    await tester.pump();
  }
  expect(api.pageCursors, ['16']);
}

Future<void> _refresh(WidgetTester tester) async {
  final refresh = tester
      .widget<SovoRefresh>(find.byType(SovoRefresh))
      .onRefresh();
  await tester.pumpAndSettle();
  await refresh;
}

Future<void> _openFollowing(WidgetTester tester, _FollowingCursorApi api) async {
  await _open(tester, api);
  final following = find.byKey(const ValueKey('filter-feed.followingTab'));
  await tester.ensureVisible(following);
  await tester.tap(following);
  await tester.pumpAndSettle();
}

Future<void> _followingMore(WidgetTester tester, _FollowingCursorApi api) async {
  final count = api.followingCursors.length;
  final button = find.widgetWithText(OutlinedButton, 'Tải thêm bài viết');
  expect(button, findsOneWidget);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  if (api.followingCursors.length == count) {
    await tester.tap(button);
    await tester.pumpAndSettle();
  }
  expect(api.followingCursors.length, count + 1);
}

void main() {
  testWidgets('Following does not need a second home feed request', (tester) async {
    final api = _FollowingCursorApi()..simpleHead = true;
    await _open(tester, api);
    expect(api.homeReads, 1);
    expect(api.storyReads, 1);
    api.failHome = true;
    final following = find.byKey(const ValueKey('filter-feed.followingTab'));
    await tester.ensureVisible(following);
    await tester.tap(following);
    await tester.pumpAndSettle();
    expect(api.homeReads, 1);
    expect(api.followingCursors, [null]);
    expect(api.storyReads, 2);
    expect(find.byKey(const ValueKey('feed-post-30')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('Following posts remain visible when optional stories fail', (tester) async {
    final api = _FollowingCursorApi()..simpleHead = true;
    await _open(tester, api);
    api.failStories = true;
    final following = find.byKey(const ValueKey('filter-feed.followingTab'));
    await tester.ensureVisible(following);
    await tester.tap(following);
    await tester.pumpAndSettle();
    expect(api.homeReads, 1);
    expect(api.followingCursors, [null]);
    expect(api.storyReads, 2);
    expect(find.byKey(const ValueKey('feed-post-30')), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Tải thêm bài viết'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('Following deduplicates raw pages and stops a repeated cursor', (tester) async {
    final api = _FollowingCursorApi();
    await _openFollowing(tester, api);
    expect(api.followingCursors, [null]);
    expect(find.byKey(const ValueKey('feed-post-20')), findsOneWidget);
    await _followingMore(tester, api);
    expect(api.followingCursors, [null, '20']);
    await _followingMore(tester, api);
    expect(api.followingCursors, [null, '20', '17']);
    expect(find.widgetWithText(OutlinedButton, 'Tải thêm bài viết'), findsNothing);
    expect(find.byKey(const ValueKey('feed-post-16')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('Following keeps the raw cursor after deleting the last accepted post', (tester) async {
    final api = _FollowingCursorApi()
      ..simpleHead = true
      ..ownPosts = true;
    await _openFollowing(tester, api);
    final options = find.byKey(const ValueKey('feed-post-options-16'));
    await tester.ensureVisible(options);
    await tester.tap(options);
    await tester.pumpAndSettle();
    final sheet = find.byKey(const ValueKey('feed-post-options-sheet'));
    await tester.tap(find.descendant(of: sheet, matching: find.byType(ListTile)).last);
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.tap(find.descendant(of: dialog, matching: find.byType(FilledButton)));
    await tester.pumpAndSettle();
    expect(api.deletedIds, [16]);
    expect(find.byKey(const ValueKey('feed-post-16')), findsNothing);
    await _followingMore(tester, api);
    expect(api.followingCursors, [null, '16']);
    expect(find.byKey(const ValueKey('feed-post-15')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('Following retries the accepted cursor after a failed page', (tester) async {
    final api = _FollowingCursorApi()..simpleHead = true..failFirstPage = true;
    await _openFollowing(tester, api);
    await _followingMore(tester, api);
    expect(api.followingCursors, [null, '16']);
    await _followingMore(tester, api);
    expect(api.followingCursors, [null, '16', '16']);
    expect(find.byKey(const ValueKey('feed-post-15')), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Tải thêm bài viết'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('Friends hides own and followed-topic posts, unlike Following', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _FeedApi();
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();

    Finder key(String id) => find.byKey(ValueKey(id));
    Future<void> tap(String id) async {
      final finder = key(id);
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap('nav-feed');
    final initialFriendsReads = api.friendsReads;
    await tap('filter-feed.postCompose.friends');
    expect(key('feed-row-401'), findsOneWidget);
    expect(key('feed-row-402'), findsNothing);
    expect(key('feed-row-403'), findsNothing);
    expect(api.friendsReads, initialFriendsReads + 1);

    await tap('filter-feed.followingTab');
    expect(key('feed-row-401'), findsOneWidget);
    expect(key('feed-row-402'), findsOneWidget);
    expect(key('feed-row-403'), findsOneWidget);
    expect(api.friendsReads, initialFriendsReads + 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('Friends can load older posts after an empty filtered page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _FeedApi();
    final friend = api.entries.first;
    final topic = api.entries.last;
    api.olderEntries = [friend, topic];
    api.entries
      ..clear()
      ..addAll([
        for (var id = 515; id > 500; id--) {...topic, 'id': id},
      ]);
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();

    Finder key(String id) => find.byKey(ValueKey(id));
    await tester.tap(key('nav-feed'));
    await tester.pumpAndSettle();
    final friends = key('filter-feed.postCompose.friends');
    await tester.ensureVisible(friends);
    await tester.tap(friends);
    await tester.pumpAndSettle();
    expect(key('feed-row-515'), findsNothing);
    expect(key('feed-row-401'), findsNothing);

    final more = find.widgetWithText(OutlinedButton, 'Tải thêm bài viết');
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(api.olderRequests.single.queryParameters['before'], '501');
    expect(api.olderRequests.single.queryParameters['scope'], 'following');
    expect(key('feed-row-401'), findsOneWidget);
    expect(key('feed-row-403'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  for (final fails in [false, true]) {
    testWidgets(
      'refresh releases superseded page state when old response ${fails ? 'fails' : 'succeeds'}',
      (tester) async {
        final api = _FeedPagingApi();
        await _open(tester, api);
        expect(api.firstReads, 1);
        await _startPage(tester, api);
        await _refresh(tester);
        expect(api.firstReads, 2);
        if (fails) {
          api.oldPage.completeError(const ApiError('fixture old page failed'));
        } else {
          api.oldPage.complete(api.page(15, 15));
        }
        await tester.pumpAndSettle();

        // The fresh timeline has its own cursor and must remain pageable.
        final button = find.byType(OutlinedButton).last;
        await tester.ensureVisible(button);
        await tester.pump();
        if (api.pageCursors.length == 1) {
          expect(tester.widget<OutlinedButton>(button).onPressed, isNotNull);
          await tester.tap(button);
          await tester.pumpAndSettle();
        }
        expect(api.pageCursors, ['16', '31']);
        expect(find.byKey(const ValueKey('feed-post-15')), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  }
  testWidgets('pagination waits for the current refresh cursor', (
    tester,
  ) async {
    final api = _FeedPagingApi();
    await _open(tester, api);
    await _startPage(tester, api);
    api.pendingRefresh = Completer<List<Json>>();
    final refresh = tester
        .widget<SovoRefresh>(find.byType(SovoRefresh))
        .onRefresh();
    await tester.pump();
    expect(api.firstReads, 2);
    api.oldPage.complete(api.page(15, 15));
    await tester.pumpAndSettle();
    final button = find.byType(OutlinedButton).last;
    expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
    expect(api.pageCursors, ['16']);

    api.pendingRefresh!.complete(api.page(45, 15));
    await tester.pumpAndSettle();
    await refresh;
    expect(tester.widget<OutlinedButton>(button).onPressed, isNotNull);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(api.pageCursors, ['16', '31']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
  testWidgets('failed refresh keeps the last timeline and permits a retry', (
    tester,
  ) async {
    final api = _FeedPagingApi();
    await _open(tester, api);
    await _startPage(tester, api);
    api.pendingRefresh = Completer<List<Json>>();
    final refresh = tester
        .widget<SovoRefresh>(find.byType(SovoRefresh))
        .onRefresh();
    await tester.pump();
    api.oldPage.complete(api.page(15, 15));
    api.pendingRefresh!.completeError(const ApiError('fixture refresh failed'));
    await tester.pumpAndSettle();
    await refresh;

    // The last row of the visible old page is still present. PostExtrasView
    // renders text spans; use the same stable post key as other feed tests.
    expect(find.byKey(const ValueKey('feed-post-16')), findsOneWidget);
    expect(find.byKey(const ValueKey('feed-post-15')), findsNothing);
    final button = find.byType(OutlinedButton).last;
    expect(tester.widget<OutlinedButton>(button).onPressed, isNotNull);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(api.pageCursors, ['16', '16']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('timeline ignores a late page after its visit ends', (
    tester,
  ) async {
    final api = _FeedPagingApi();
    await _open(tester, api);
    await _startPage(tester, api);
    api.generation++;
    api.oldPage.complete(api.page(15, 15));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('feed-post-15')), findsNothing);
    expect(find.byKey(const ValueKey('feed-post-16')), findsOneWidget);
    await _refresh(tester);
    expect(find.byKey(const ValueKey('feed-post-45')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('timeline ignores a late refresh after its visit ends', (
    tester,
  ) async {
    final api = _FeedPagingApi();
    await _open(tester, api);
    api.pendingRefresh = Completer<List<Json>>();
    final refresh = tester
        .widget<SovoRefresh>(find.byType(SovoRefresh))
        .onRefresh();
    await tester.pump();
    expect(api.firstReads, 2);
    api.generation++;
    api.pendingRefresh!.complete(api.page(45, 15));
    await tester.pumpAndSettle();
    await refresh;
    expect(find.byKey(const ValueKey('feed-post-45')), findsNothing);
    expect(find.byKey(const ValueKey('feed-post-30')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
