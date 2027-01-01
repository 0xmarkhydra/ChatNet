import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_post_detail.dart';
import 'package:soco/state/app_providers.dart';

class _CommentLikeApi extends DemoApi {
  final pending = Completer<Json>();
  var likeCalls = 0;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (path == '/api/posts/1/comments/71/like') {
      likeCalls++;
      return pending.future;
    }
    return super.request(method, path, body);
  }
}

void main() {
  const comment = <String, dynamic>{
    'id': 71,
    'author': 'minhanh',
    'content': 'Original comment',
    'liked': false,
    'likes': 0,
  };
  const initial = <String, dynamic>{
    'id': 1,
    'author': 'alex',
    'content': 'Post fixture',
    'likes': 0,
    'commentCount': 1,
    'comments': [comment],
  };
  final liked = <String, dynamic>{
    ...initial,
    'comments': [
      {...comment, 'liked': true, 'likes': 1},
    ],
  };

  Future<void> open(
    WidgetTester tester,
    _CommentLikeApi api,
    List<Json> updates, {
    Future<Json?> Function(Json, Json, String)? action,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: Scaffold(
            body: FeedPostDetail(
              api: api,
              initialPost: initial,
              onUpdate: updates.add,
              onShare: (_) async {},
              onPostAction: (_, _) async {},
              onCommentAction: action ?? (_, _, _) async => null,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pumpAndSettle();
  }

  Future<void> tapLike(WidgetTester tester) async {
    final like = find.byKey(const ValueKey('post-comment-like-71'));
    await tester.ensureVisible(like);
    await tester.pumpAndSettle();
    expect(like.hitTestable(), findsOneWidget);
    await tester.tap(like);
    await tester.pump();
  }

  testWidgets('current-session comment like response is applied once', (
    tester,
  ) async {
    final api = _CommentLikeApi();
    final updates = <Json>[];
    await open(tester, api, updates);
    await tapLike(tester);
    expect(api.likeCalls, 1);
    api.pending.complete(liked);
    await tester.pumpAndSettle();
    expect(updates, hasLength(1));
    expect(objects(updates.single['comments']).single['liked'], isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a completed old-session comment like cannot update the view', (
    tester,
  ) async {
    final api = _CommentLikeApi();
    final updates = <Json>[];
    await open(tester, api, updates);
    await tapLike(tester);
    expect(api.likeCalls, 1);
    api.generation++;
    api.pending.complete(liked);
    await tester.pumpAndSettle();
    expect(updates, isEmpty);
    await tapLike(tester);
    expect(api.likeCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'old-session failure does not show an error in the current view',
    (tester) async {
      final api = _CommentLikeApi();
      final updates = <Json>[];
      await open(tester, api, updates);
      await tapLike(tester);
      api.generation++;
      api.pending.completeError(StateError('fixture'));
      await tester.pumpAndSettle();
      expect(updates, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('current-session failure retains normal error feedback', (
    tester,
  ) async {
    final api = _CommentLikeApi();
    final updates = <Json>[];
    await open(tester, api, updates);
    await tapLike(tester);
    api.pending.completeError(StateError('fixture'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(updates, isEmpty);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closed comment detail ignores a late failure', (tester) async {
    final api = _CommentLikeApi();
    final updates = <Json>[];
    await open(tester, api, updates);
    await tapLike(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    api.pending.completeError(StateError('fixture'));
    await tester.pumpAndSettle();
    expect(updates, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'old-session comment action cannot replace the current snapshot',
    (tester) async {
      final api = _CommentLikeApi();
      final updates = <Json>[];
      final pending = Completer<Json?>();
      await open(
        tester,
        api,
        updates,
        action: (_, _, action) {
          expect(action, 'edit');
          return pending.future;
        },
      );
      final menu = find.byKey(const ValueKey('post-comment-menu-71'));
      await tester.ensureVisible(menu);
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sửa bình luận'));
      await tester.pumpAndSettle();
      api.generation++;
      pending.complete({
        ...initial,
        'comments': [
          {...comment, 'content': 'Old action result'},
        ],
      });
      await tester.pumpAndSettle();
      expect(updates, isEmpty);
      expect(find.text('Original comment'), findsOneWidget);
      expect(find.text('Old action result'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
