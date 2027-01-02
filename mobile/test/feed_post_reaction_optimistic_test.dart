import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_shad_theme.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_screen.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

class DelayedReactionApi extends DemoApi {
  final response = Completer<Json>();
  int toggles = 0;
  int reads = 0;
  String scope = 'fixture-a';

  @override
  String? get chatStateStorageKey => scope;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' &&
        (path.endsWith('/reactions') || path.endsWith('/like'))) {
      toggles++;
      return response.future;
    }
    if (method == 'GET' && path == '/api/posts/1') reads++;
    return super.request(method, path, body);
  }
}

void main() {
  Future<Finder> open(WidgetTester tester, DelayedReactionApi api) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final post = {
      ...api.posts.first,
      'id': 1,
      'liked': false,
      'myReaction': null,
      'likes': 2,
      'attachments': <Json>[],
      'reactions': <Json>[],
    };
    api.posts
      ..clear()
      ..add(post);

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
    final like = find.byKey(const ValueKey('feed-post-like-1'));
    await tester.ensureVisible(like);
    await tester.pumpAndSettle();
    addTearDown(api.dispose);
    return like;
  }

  testWidgets(
    'post like renders optimistically and rolls back without replay on failure',
    (tester) async {
      final api = DelayedReactionApi();
      final like = await open(tester, api);
      AppIcon icon() => tester.widget<AppIcon>(
        find.descendant(of: like, matching: find.byType(AppIcon)),
      );
      expect(icon().selected, isFalse);
      await tester.tap(like);
      await tester.pump();
      expect(icon().selected, isTrue);
      expect(
        find.descendant(of: like, matching: find.text('3')),
        findsOneWidget,
      );
      expect(api.toggles, 1);
      expect(tester.widget<TextButton>(like).onPressed, isNull);
      api.response.completeError(const ApiError('offline'));
      await tester.pumpAndSettle();
      expect(icon().selected, isFalse);
      expect(
        find.descendant(of: like, matching: find.text('2')),
        findsOneWidget,
      );
      // The reconciliation GET uses the DemoApi clock, even after rollback.
      await tester.pump(const Duration(milliseconds: 160));
      await tester.pumpAndSettle();
      expect(api.toggles, 1);
      expect(api.reads, 1);
    },
  );

  testWidgets(
    'confirmed reaction uses the canonical response without an extra read',
    (tester) async {
      final api = DelayedReactionApi();
      final like = await open(tester, api);
      await tester.tap(like);
      await tester.pump();
      api.response.complete({
        'id': 1,
        'liked': true,
        'likes': 7,
        'myReaction': '👍',
        'reactions': <Json>[],
      });
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: like, matching: find.text('7')),
        findsOneWidget,
      );
      expect(api.toggles, 1);
      expect(api.reads, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a completed previous visit cannot apply its result to a different scope',
    (tester) async {
      final api = DelayedReactionApi();
      final like = await open(tester, api);
      await tester.tap(like);
      await tester.pump();
      api.scope = 'fixture-b';
      api.response.complete({
        'id': 1,
        'liked': true,
        'likes': 7,
        'myReaction': '👍',
        'reactions': <Json>[],
      });
      await tester.pumpAndSettle();
      expect(find.descendant(of: like, matching: find.text('7')), findsNothing);
      expect(api.toggles, 1);
      expect(api.reads, 0);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('feed row keys resolve to their current indices', (tester) async {
    final api = DemoApi();
    addTearDown(api.dispose);
    api.stories.clear();
    final ids = api.posts.map((post) => post['id']).toList();
    for (final post in api.posts) {
      post['attachments'] = <Json>[];
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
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
    final delegates = tester
        .widgetList<SliverList>(find.byType(SliverList))
        .map((list) => list.delegate);
    final rows = delegates.firstWhere(
      (delegate) =>
          delegate.findIndexByKey(ValueKey('feed-row-${ids.first}')) != null,
    );
    for (var i = 0; i < ids.length; i++) {
      expect(rows.findIndexByKey(ValueKey('feed-row-${ids[i]}')), i);
    }
    expect(rows.findIndexByKey(const ValueKey('feed-row-missing')), isNull);
    expect(rows.findIndexByKey(const ValueKey(123)), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
