import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_shad_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_post_detail.dart';
import 'package:soco/feed_post_share_sheet.dart';
import 'package:soco/feed_screen.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

class _OriginalApi extends DemoApi {
  final pending = Completer<Json>();
  var reads = 0;
  final original = <String, dynamic>{
    'id': 55,
    'author': 'original-author',
    'content': 'Original post fixture',
    'createdAt': DateTime.now().toIso8601String(),
    'likes': 0,
    'liked': false,
    'comments': <Json>[],
    'attachments': <Json>[],
  };

  _OriginalApi() {
    stories.clear();
    posts.first
      ..['attachments'] = <Json>[]
      ..['repostKind'] = 'quote'
      ..['originalPost'] = original;
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'GET' && path == '/api/posts/55') {
      reads++;
      return pending.future;
    }
    return super.request(method, path, body);
  }
}

void main() {
  Future<void> openAndRead(WidgetTester tester, _OriginalApi api) async {
    tester.view.physicalSize = const Size(390, 844);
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
    final preview = find.byKey(const ValueKey('feed-original-post-1'));
    final scroll = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(preview, 200, scrollable: scroll);
    await tester.pumpAndSettle();
    await tester.tap(preview.hitTestable());
    await tester.pump();
    expect(api.reads, 1);
  }

  testWidgets('current original post response opens its detail', (
    tester,
  ) async {
    final api = _OriginalApi();
    await openAndRead(tester, api);
    api.pending.complete(api.original);
    await tester.pumpAndSettle();
    final detail = find.byType(FeedPostDetail);
    expect(detail, findsOneWidget);
    expect(tester.widget<FeedPostDetail>(detail).initialPost['id'], 55);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an old-session original response cannot open a new route', (
    tester,
  ) async {
    final api = _OriginalApi();
    await openAndRead(tester, api);
    api.generation++;
    api.pending.complete(api.original);
    await tester.pumpAndSettle();
    expect(find.byType(FeedPostDetail), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an old-session original failure does not show a snackbar', (
    tester,
  ) async {
    final api = _OriginalApi();
    await openAndRead(tester, api);
    api.generation++;
    api.pending.completeError(StateError('fixture'));
    await tester.pumpAndSettle();
    expect(find.byType(FeedPostDetail), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closing feed ignores a late original failure', (tester) async {
    final api = _OriginalApi();
    await openAndRead(tester, api);
    await tester.pumpWidget(const SizedBox.shrink());
    api.pending.completeError(StateError('fixture'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('current original detail opens its share sheet', (tester) async {
    final api = _OriginalApi();
    await openAndRead(tester, api);
    api.pending.complete(api.original);
    await tester.pumpAndSettle();
    expect(find.byType(FeedPostDetail), findsOneWidget);
    final share = find.byKey(const ValueKey('post-detail-repost'));
    await tester.ensureVisible(share);
    await tester.pumpAndSettle();
    expect(share.hitTestable(), findsOneWidget);
    await tester.tap(share);
    await tester.pumpAndSettle();
    expect(find.byType(FeedPostShareSheet), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a detail opened in the old session cannot open its share sheet',
    (tester) async {
      final api = _OriginalApi();
      await openAndRead(tester, api);
      api.pending.complete(api.original);
      await tester.pumpAndSettle();
      expect(find.byType(FeedPostDetail), findsOneWidget);
      api.generation++;
      final share = find.byKey(const ValueKey('post-detail-repost'));
      await tester.ensureVisible(share);
      await tester.pumpAndSettle();
      expect(share.hitTestable(), findsOneWidget);
      await tester.tap(share);
      await tester.pumpAndSettle();
      expect(find.byType(FeedPostShareSheet), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
