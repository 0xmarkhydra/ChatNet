import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_post_share_sheet.dart';

class _ShareApi extends DemoApi {
  _ShareApi({
    this.deferRecent = false,
    this.deferPicker = false,
    this.deferSend = false,
    this.deferRepost = false,
  });

  final bool deferRecent;
  final bool deferPicker;
  final bool deferSend;
  final bool deferRepost;
  final recent = Completer<List<Json>>();
  final picker = Completer<List<Json>>();
  final pendingSend = Completer<Json>();
  final pendingRepost = Completer<Json>();
  var reads = 0;
  var sends = 0;
  var reposts = 0;
  static const room = <String, dynamic>{
    'id': 81,
    'name': 'Fixture room',
    'type': 'direct',
  };

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'GET' && path == '/api/conversations?limit=100') {
      reads++;
      if (reads == 1 && deferRecent) return recent.future;
      if (reads == 2 && deferPicker) return picker.future;
      return Future.value(<Json>[room]);
    }
    if (method == 'POST' && path == '/api/conversations/81/messages') {
      sends++;
      return deferSend ? pendingSend.future : Future.value({'id': 91});
    }
    if (method == 'POST' && path == '/api/posts/1/repost') {
      reposts++;
      return deferRepost ? pendingRepost.future : Future.value({'id': 1});
    }
    return super.request(method, path, body);
  }
}

void main() {
  const post = <String, dynamic>{
    'id': 1,
    'author': 'fixture-author',
    'content': 'Fixture post',
    'visibility': 'public',
  };
  final sheet = find.byType(FeedPostShareSheet);
  final recent = find.byKey(const ValueKey('feed-share-recent-81'));
  final picker = find.byKey(const ValueKey('feed-share-to-chat'));
  final room = find.byKey(const ValueKey('feed-share-chat-81'));
  final repost = find.byKey(const ValueKey('feed-repost-quick'));

  Future<void> open(
    WidgetTester tester,
    _ShareApi api,
    List<Json> updates,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => SingleChildScrollView(
                  child: FeedPostShareSheet(
                    api: api,
                    post: post,
                    onRepostChanged: (value) async => updates.add(value),
                  ),
                ),
              ),
              child: const Text('open fixture'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open fixture'));
    await tester.pumpAndSettle();
    expect(api.reads, 1);
  }

  Future<void> start(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
    await tester.tap(target);
    await tester.pump();
  }

  testWidgets('current share sheet sends once to a synthetic room', (
    tester,
  ) async {
    final api = _ShareApi();
    await open(tester, api, []);
    await start(tester, recent);
    await tester.pumpAndSettle();
    expect(api.sends, 1);
    expect(sheet, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('old recent response does not populate the share sheet', (
    tester,
  ) async {
    final api = _ShareApi(deferRecent: true);
    await open(tester, api, []);
    api.generation++;
    api.recent.complete([_ShareApi.room]);
    await tester.pumpAndSettle();
    expect(recent, findsNothing);
  });

  testWidgets('old share sheet cannot send to its previously loaded room', (
    tester,
  ) async {
    final api = _ShareApi();
    await open(tester, api, []);
    api.generation++;
    await start(tester, recent);
    await tester.pumpAndSettle();
    expect(api.sends, 0);
    expect(sheet, findsOneWidget);
  });

  testWidgets('old picker response cannot populate conversation search', (
    tester,
  ) async {
    final api = _ShareApi(deferPicker: true);
    await open(tester, api, []);
    await start(tester, picker);
    expect(api.reads, 2);
    api.generation++;
    api.picker.complete([_ShareApi.room]);
    await tester.pumpAndSettle();
    expect(room, findsNothing);
  });

  testWidgets('late send success cannot close an old session sheet', (
    tester,
  ) async {
    final api = _ShareApi(deferSend: true);
    await open(tester, api, []);
    await start(tester, recent);
    expect(api.sends, 1);
    api.generation++;
    api.pendingSend.complete({'id': 91});
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
    expect(api.sends, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'late repost response cannot notify parent after session change',
    (tester) async {
      final api = _ShareApi(deferRepost: true);
      final updates = <Json>[];
      await open(tester, api, updates);
      await start(tester, repost);
      expect(api.reposts, 1);
      api.generation++;
      api.pendingRepost.complete({'id': 1});
      await tester.pumpAndSettle();
      expect(updates, isEmpty);
      expect(sheet, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('overlapping recent and picker reads share one request', (
    tester,
  ) async {
    final api = _ShareApi(deferRecent: true);
    await open(tester, api, []);
    await start(tester, picker);
    final reads = api.reads;
    api.recent.complete([_ShareApi.room]);
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(api.reads, 1);
    expect(room, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed shared read releases the flight for an explicit retry', (
    tester,
  ) async {
    final api = _ShareApi(deferRecent: true);
    await open(tester, api, []);
    await start(tester, picker);
    final reads = api.reads;
    api.recent.completeError(StateError('fixture'));
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(room, findsNothing);
    await start(tester, picker);
    await tester.pumpAndSettle();
    expect(api.reads, 2);
    expect(room, findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
