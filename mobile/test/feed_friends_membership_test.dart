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

void main() {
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
}
