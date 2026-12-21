import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/data/feed_create_queue.dart';
import 'package:soco/feed_post_detail.dart';
import 'package:soco/state/app_providers.dart';

const rootComment = <String, dynamic>{
  'id': 77,
  'content': 'Root comment',
  'author': '',
  'likes': 0,
  'liked': false,
};
const initialPost = <String, dynamic>{
  'id': 42,
  'author': '',
  'content': '',
  'likes': 0,
  'liked': false,
  'comments': [rootComment],
  'commentCount': 1,
};
final updatedPost = <String, dynamic>{
  ...initialPost,
  'comments': [
    rootComment,
    {'id': 88, 'parentId': 77, 'content': 'Saved reply', 'author': ''},
  ],
  'commentCount': 2,
};

class EditorApi extends Api {
  EditorApi()
    : super(
        feedCreateIdempotency: true,
        feedCreatePersistence: true,
        feedCreateReplay: true,
      ) {
    final claims = base64UrlEncode(
      utf8.encode(jsonEncode({'sid': 'editor-test'})),
    );
    session = {
      'token': 'header.$claims.signature',
      'user': {'id': 7},
    };
  }

  List<FeedCreateIntent> rows = [];
  FeedCreateIntent? sent;
  int recoveries = 0;

  @override
  Future<List<FeedCreateIntent>> pendingFeedCreates() async => List.of(rows);

  @override
  Future<dynamic> submitFeedDraft(
    FeedCreateIntent draft, {
    required Future<void> Function(FeedCreateIntent, dynamic) reconcile,
  }) async {
    sent = draft;
    rows = [
      FeedCreateIntent(
        key: draft.key,
        path: draft.path,
        body: draft.body,
        createdAt: draft.createdAt,
        attempts: 1,
        confirmedId: 42,
      ),
    ];
    await reconcile(rows.single, updatedPost);
    rows = [];
    return updatedPost;
  }

  @override
  Future<dynamic> recoverFeedCreate(
    String key, {
    required Future<void> Function(FeedCreateIntent, dynamic) reconcile,
  }) async {
    recoveries++;
    expect(rows.single.key, key);
    await reconcile(rows.single, updatedPost);
    rows = [];
    return updatedPost;
  }
}

final input = find.byKey(const ValueKey('post-detail-comment-input'));
final send = find.byKey(const ValueKey('post-detail-send-comment'));

Future<void> mount(
  WidgetTester tester,
  EditorApi api,
  ValueChanged<Json> update,
) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(api.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [apiProvider.overrideWithValue(api)],
      child: MaterialApp(
        home: Scaffold(
          body: FeedPostDetail(
            api: api,
            initialPost: initialPost,
            onUpdate: update,
            onShare: (_) async {},
            onPostAction: (_, _) async {},
            onCommentAction: (_, _, _) async => null,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('reply settles only its own draft and preserves root composer', (
    tester,
  ) async {
    final api = EditorApi();
    final updates = <Json>[];
    await mount(tester, api, updates.add);
    await tester.enterText(input, 'Unsent root draft');
    final reply = find.byKey(const ValueKey('post-comment-reply-77'));
    await tester.ensureVisible(reply);
    await tester.tap(reply);
    await tester.pumpAndSettle();
    await tester.enterText(input, 'Saved reply');
    // enterText no longer pumps a frame; rebuild so Send becomes enabled.
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(jsonDecode(api.sent!.body), {
      'content': 'Saved reply',
      'parentId': 77,
    });
    expect(updates.single['commentCount'], 2);
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    await tester.tap(find.byKey(const ValueKey('close-post-detail')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(input).controller!.text,
      'Unsent root draft',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('reopening with ACK blocks new send until explicit sync', (
    tester,
  ) async {
    final api = EditorApi();
    final draft = api.newFeedDraft('/api/posts/42/comments', {
      'content': 'Saved reply',
      'parentId': 77,
    });
    api.rows = [
      FeedCreateIntent(
        key: draft.key,
        path: draft.path,
        body: draft.body,
        createdAt: draft.createdAt,
        attempts: 1,
        confirmedId: 42,
      ),
    ];
    final updates = <Json>[];
    await mount(tester, api, updates.add);
    expect(api.recoveries, 0);
    expect(tester.widget<TextField>(input).enabled, false);
    expect(find.text('Server đã xác nhận · chờ đồng bộ'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('comment-draft-retry')));
    await tester.pumpAndSettle();
    expect(api.recoveries, 1);
    expect(api.sent, isNull);
    expect(updates.single['commentCount'], 2);
    expect(tester.widget<TextField>(input).enabled, true);
    expect(find.byKey(const ValueKey('comment-draft-recovery')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
