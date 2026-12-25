import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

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
}
