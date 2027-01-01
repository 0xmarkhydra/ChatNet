import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_shad_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/data/chatnet_repositories.dart';
import 'package:soco/core/widgets/sovo_refresh.dart';
import 'package:soco/feed_screen.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

Json _post(int id) => {
  'id': id,
  'author': 'sample',
  'content': 'Fixture ranked $id',
  'likes': 0,
  'liked': false,
  'comments': <Json>[],
  'attachments': <Json>[],
  'createdAt': '2026-12-21T01:02:03Z',
};

class _TimelineApi extends DemoApi {
  @override
  bool get isDemo => false;
  final requests = <Uri>[];
  bool legacy = false;
  bool failFirstAppend = false;
  bool _failed = false;
  bool malformedHead = false;
  bool holdAppend = false;
  int headReads = 0;
  final pending = Completer<dynamic>();
  static const first = 'opaque+/=first';
  static const second = 'opaque:second';

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final uri = Uri.parse(path);
    if (method == 'GET' && uri.path == '/api/posts') {
      requests.add(uri);
      final query = uri.queryParameters;
      if (legacy) {
        return query.containsKey('before')
            ? [_post(15), _post(14)]
            : [_post(30), for (var i = 28; i >= 16; i--) _post(i), _post(29)];
      }
      if (query['ranked'] != '1') return [_post(999)];
      final cursor = query['cursor'];
      if (cursor == first) {
        if (holdAppend) return pending.future;
        if (failFirstAppend && !_failed) {
          _failed = true;
          throw const ApiError('fixture page failed');
        }
        return {
          'posts': [_post(6)],
          'nextCursor': second,
        };
      }
      if (cursor == second) {
        return {
          'posts': [_post(4)],
          'nextCursor': second,
        };
      }
      if (cursor == 'fresh') {
        return {
          'posts': [_post(29)],
        };
      }
      if (malformedHead) return {'posts': <Json>[], 'nextCursor': 123};
      if (++headReads > 1 && holdAppend) {
        return {
          'posts': [_post(30)],
          'nextCursor': 'fresh',
        };
      }
      return {
        'posts': [_post(12), _post(6), _post(12)],
        'nextCursor': first,
      };
    }
    if (method == 'GET' && uri.path == '/api/stories') return <Json>[];
    return super.request(method, path, body);
  }
}

Future<void> _open(WidgetTester tester, _TimelineApi api) async {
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

Finder get _more => find.widgetWithText(OutlinedButton, 'Tải thêm bài viết');

Future<void> _loadMore(WidgetTester tester, _TimelineApi api) async {
  final count = api.requests.length;
  expect(_more, findsOneWidget);
  await tester.ensureVisible(_more);
  await tester.pumpAndSettle();
  if (api.requests.length == count) {
    await tester.tap(_more);
    await tester.pumpAndSettle();
  }
  expect(api.requests.length, count + 1);
}

void main() {
  test(
    'timeline head rejects a malformed ranked response without a legacy retry',
    () async {
      final api = _TimelineApi()..malformedHead = true;
      addTearDown(api.dispose);
      await expectLater(
        FeedRepository(api).timelineHead(),
        throwsFormatException,
      );
      expect(api.requests, hasLength(1));
      expect(api.requests.single.queryParameters['ranked'], '1');
    },
  );

  testWidgets(
    'ranked refresh drops a delayed old page and uses the new cursor',
    (tester) async {
      final api = _TimelineApi()..holdAppend = true;
      await _open(tester, api);
      await tester.tap(_more);
      await tester.pump();
      expect(api.requests.last.queryParameters['cursor'], _TimelineApi.first);
      final refresh = tester
          .widget<SovoRefresh>(find.byType(SovoRefresh))
          .onRefresh();
      await tester.pumpAndSettle();
      await refresh;
      api.pending.complete({
        'posts': [_post(99)],
        'nextCursor': _TimelineApi.second,
      });
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('feed-post-99')), findsNothing);
      expect(find.byKey(const ValueKey('feed-post-30')), findsOneWidget);
      await _loadMore(tester, api);
      expect(api.requests.last.queryParameters['cursor'], 'fresh');
      expect(find.byKey(const ValueKey('feed-post-29')), findsOneWidget);
      expect(_more, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'For You uses opaque ranked cursor even for a short head and duplicate-only page',
    (tester) async {
      final api = _TimelineApi();
      await _open(tester, api);
      expect(api.requests.single.queryParameters['ranked'], '1');
      final first = find.byKey(const ValueKey('feed-post-12'));
      final second = find.byKey(const ValueKey('feed-post-6'));
      expect(first, findsOneWidget);
      expect(second, findsOneWidget);
      expect(
        tester.getTopLeft(first).dy,
        lessThan(tester.getTopLeft(second).dy),
      );
      await _loadMore(tester, api);
      expect(api.requests.last.queryParameters['cursor'], _TimelineApi.first);
      expect(api.requests.last.queryParameters.containsKey('before'), isFalse);
      await _loadMore(tester, api);
      expect(api.requests.last.queryParameters['cursor'], _TimelineApi.second);
      expect(_more, findsNothing);
      expect(find.byKey(const ValueKey('feed-post-4')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets('For You retries a failed page with the same opaque cursor', (
    tester,
  ) async {
    final api = _TimelineApi()..failFirstAppend = true;
    await _open(tester, api);
    await _loadMore(tester, api);
    expect(api.requests.last.queryParameters['cursor'], _TimelineApi.first);
    await _loadMore(tester, api);
    expect(api.requests.last.queryParameters['cursor'], _TimelineApi.first);
    expect(find.byKey(const ValueKey('feed-post-12')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
    'For You keeps legacy array compatibility and uses its raw minimum ID',
    (tester) async {
      final api = _TimelineApi()..legacy = true;
      await _open(tester, api);
      expect(api.requests.single.queryParameters['ranked'], '1');
      await _loadMore(tester, api);
      expect(api.requests.last.queryParameters['before'], '16');
      expect(api.requests.last.queryParameters.containsKey('cursor'), isFalse);
      expect(find.byKey(const ValueKey('feed-post-15')), findsOneWidget);
      expect(_more, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
