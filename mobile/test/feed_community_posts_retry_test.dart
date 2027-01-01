import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:soco/core/theme/soco_shad_theme.dart';
import 'package:soco/feed_screen.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

class _CommunityFeedApi extends DemoApi {
  final anchors = <String?>[];
  final pages = <String?, List<int>>{};
  Completer<List<Json>>? delayedPage;
  static const backendDetail = 'fixture-community-internal';

  Json _post(int id) => {
    'id': id,
    'author': 'linhnguyen',
    'content': 'Fixture group post $id',
    'likes': 0,
    'liked': false,
    'comments': <Json>[],
    'createdAt': '2026-12-21T01:02:03Z',
  };

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final uri = Uri.parse(path);
    if (method == 'GET' &&
        uri.path == '/api/posts' &&
        uri.queryParameters['communityId'] == '1') {
      final before = uri.queryParameters['before'];
      anchors.add(before);
      if (before != null && delayedPage != null) return delayedPage!.future;
      if (pages.isNotEmpty) {
        return (pages[before] ?? const <int>[]).map(_post).toList();
      }
      if (before == null) {
        return [for (var id = 115; id > 100; id--) _post(id)];
      }
      if (anchors.length == 2) {
        throw const ApiError(backendDetail, 503);
      }
      return [_post(101), _post(100)];
    }
    return super.request(method, path, body);
  }
}

Finder get _more => find.widgetWithText(TextButton, 'Tải thêm');

Finder get _scroller => find
    .descendant(
      of: find.byKey(const ValueKey('feed-timeline-canvas')),
      matching: find.byType(Scrollable),
    )
    .first;

Future<void> _tap(WidgetTester tester, Finder target) async {
  await Scrollable.ensureVisible(tester.element(target), alignment: .5);
  await tester.pumpAndSettle();
  await tester.tap(target.hitTestable());
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester, _CommunityFeedApi api) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(api.dispose);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await _tap(tester, find.byKey(const ValueKey('nav-feed')));
  await _tap(tester, find.byKey(const ValueKey('feed-communities-toggle')));
  await _tap(tester, find.byKey(const ValueKey('feed-community-1')));
}

Future<void> _next(WidgetTester tester) async {
  await tester.scrollUntilVisible(_more, 500, scrollable: _scroller);
  await _tap(tester, _more);
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 300));
}

class _DirectoryApi extends DemoApi {
  final offsets = <int>[];
  final pages = <int, FutureOr<List<Json>>>{};

  List<Json> page(List<int> ids) => [
    for (final id in ids)
      {
        'id': id,
        'name': id == 1 || id > 100 ? 'Fixture group $id' : 'Group $id',
        'type': 'group',
        'memberCount': 2,
      },
  ];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final uri = Uri.parse(path);
    if (method == 'GET' &&
        uri.path == '/api/conversations' &&
        uri.queryParameters['type'] == 'group' &&
        uri.queryParameters['limit'] == '100') {
      final offset = int.parse(uri.queryParameters['offset']!);
      offsets.add(offset);
      return await (pages[offset] ?? <Json>[]);
    }
    return super.request(method, path, body);
  }
}

Widget _directoryScreen(_DirectoryApi api, bool show) => ProviderScope(
  overrides: [apiProvider.overrideWithValue(api)],
  child: MaterialApp(
    theme: buildSocoTheme(),
    builder: (_, child) => ShadTheme(
      data: socoShadTheme,
      child: ShadAppBuilder(child: child),
    ),
    home: Scaffold(
      body: FeedScreen(api: api, query: 'fixture', showCommunities: show),
    ),
  ),
);

Finder get _directoryMore =>
    find.byKey(const ValueKey('feed-communities-load-more'));
Finder _group(int id) => find.byKey(ValueKey('feed-community-$id'));

Future<void> _openDirectory(
  WidgetTester tester,
  _DirectoryApi api, {
  bool initiallyOpen = false,
}) async {
  tester.view.physicalSize = const Size(390, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(api.dispose);
  if (!initiallyOpen) await tester.pumpWidget(_directoryScreen(api, false));
  await tester.pumpWidget(_directoryScreen(api, true));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('initial community directory loads and deduplicates first page', (
    tester,
  ) async {
    final api = _DirectoryApi();
    api.pages[0] = api.page([1, 1, 101]);
    await _openDirectory(tester, api, initiallyOpen: true);
    expect(api.offsets, [0]);
    expect(_group(1), findsOneWidget);
    expect(_group(101), findsOneWidget);
    expect(_directoryMore, findsNothing);
    await _close(tester);
  });

  testWidgets('community directory advances by raw rows, not unique IDs', (
    tester,
  ) async {
    final api = _DirectoryApi();
    api.pages[0] = api.page(List.generate(100, (i) => i + 1));
    // Simulates shifting offset pages where prior groups appear again.
    api.pages[100] = api.page([...List.generate(99, (i) => i + 1), 101]);
    api.pages[200] = api.page([102]);
    await _openDirectory(tester, api);
    await _tap(tester, _directoryMore);
    expect(_group(1), findsOneWidget);
    expect(_group(101), findsOneWidget);
    await _tap(tester, _directoryMore);
    expect(api.offsets, [0, 100, 200]);
    expect(_group(102), findsOneWidget);
    expect(_directoryMore, findsNothing);
    await _close(tester);
  });

  testWidgets('community directory retry preserves rows and failed offset', (
    tester,
  ) async {
    final api = _DirectoryApi();
    final failed = Completer<List<Json>>();
    api.pages[0] = api.page(List.generate(100, (i) => i + 1));
    api.pages[100] = failed.future;
    await _openDirectory(tester, api);
    await tester.tap(_directoryMore);
    await tester.pump();
    failed.completeError(StateError('fixture directory unavailable'));
    await tester.pumpAndSettle();
    expect(_group(1), findsOneWidget);
    expect(api.offsets, [0, 100]);
    api.pages[100] = api.page([101]);
    await _tap(tester, find.widgetWithText(TextButton, 'Thử lại'));
    expect(api.offsets, [0, 100, 100]);
    expect(_group(1), findsOneWidget);
    expect(_group(101), findsOneWidget);
    expect(_directoryMore, findsNothing);
    await _close(tester);
  });

  testWidgets('reopening directory invalidates an old pending page', (
    tester,
  ) async {
    final api = _DirectoryApi();
    final oldPage = Completer<List<Json>>();
    api.pages[0] = api.page(List.generate(100, (i) => i + 1));
    api.pages[100] = oldPage.future;
    await _openDirectory(tester, api);
    await tester.tap(_directoryMore);
    await tester.pump();
    await tester.pumpWidget(_directoryScreen(api, false));
    api.pages[0] = api.page([201]);
    await tester.pumpWidget(_directoryScreen(api, true));
    await tester.pump();
    oldPage.complete(api.page([101]));
    await tester.pumpAndSettle();
    expect(api.offsets, [0, 100, 0]);
    expect(_group(201), findsOneWidget);
    expect(_group(101), findsNothing);
    expect(_group(1), findsNothing);
    await _close(tester);
  });

  testWidgets(
    'community cursor follows raw page and advances through duplicates',
    (tester) async {
      final api = _CommunityFeedApi();
      // Synthetic overlapping response: raw final ID differs from visible tail.
      api.pages[null] = [...List.generate(14, (i) => 115 - i), 105];
      api.pages['105'] = [...List.filled(14, 104), 102];
      api.pages['102'] = [101, 100];
      await _open(tester, api);
      await _next(tester);
      expect(api.anchors, [null, '105']);
      await _next(tester);
      expect(api.anchors, [null, '105', '102']);
      final row = find.byKey(const ValueKey('feed-post-100'));
      await tester.scrollUntilVisible(row, 500, scrollable: _scroller);
      expect(row, findsOneWidget);
      expect(find.byKey(const ValueKey('feed-post-101')), findsOneWidget);
      expect(_more, findsNothing);
      await _close(tester);
    },
  );

  testWidgets('community stops when a full response repeats its cursor', (
    tester,
  ) async {
    final api = _CommunityFeedApi();
    api.pages[null] = List.generate(15, (i) => 115 - i);
    api.pages['101'] = [100, ...List.filled(14, 101)];
    await _open(tester, api);
    await _next(tester);
    expect(api.anchors, [null, '101']);
    final row = find.byKey(const ValueKey('feed-post-100'));
    await tester.scrollUntilVisible(row, 500, scrollable: _scroller);
    expect(row, findsOneWidget);
    final position = tester.state<ScrollableState>(_scroller).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(TextButton, 'Tải thêm', skipOffstage: false),
      findsNothing,
    );
    await _close(tester);
  });

  testWidgets('SOC-010 retry keeps loaded posts and requests the same page', (
    tester,
  ) async {
    final api = _CommunityFeedApi();
    await _open(tester, api);
    await _next(tester);
    expect(api.anchors, [null, '101']);
    expect(find.byKey(const ValueKey('feed-post-101')), findsOneWidget);

    final retry = find.byWidgetPredicate(
      (widget) =>
          widget is Text &&
          (widget.data == 'Không tải được bài viết. Thử lại.' ||
              (widget.data?.contains(_CommunityFeedApi.backendDetail) ??
                  false)),
    );
    await tester.scrollUntilVisible(retry, -500, scrollable: _scroller);
    await _tap(tester, retry);
    expect(api.anchors, [null, '101', '101']);
    expect(find.textContaining(_CommunityFeedApi.backendDetail), findsNothing);
    final finalPost = find.byKey(const ValueKey('feed-post-100'));
    await tester.scrollUntilVisible(finalPost, 500, scrollable: _scroller);
    expect(find.byKey(const ValueKey('feed-post-101')), findsOneWidget);
    expect(finalPost, findsOneWidget);
    expect(tester.takeException(), isNull);
    await _close(tester);
  });

  testWidgets(
    'directory visit ignores a delayed page after refresh scope changes',
    (tester) async {
      final api = _DirectoryApi();
      final oldPage = Completer<List<Json>>();
      api.pages[0] = api.page(List.generate(100, (i) => i + 1));
      api.pages[100] = oldPage.future;
      await _openDirectory(tester, api);
      await tester.tap(_directoryMore);
      await tester.pump();
      expect(api.offsets, [0, 100]);
      api.generation++;
      oldPage.complete(api.page([101]));
      await tester.pumpAndSettle();
      expect(_group(101), findsNothing);
      expect(_group(1), findsOneWidget);
      await tester.pumpWidget(_directoryScreen(api, false));
      api.pages[0] = api.page([201]);
      await tester.pumpWidget(_directoryScreen(api, true));
      await tester.pumpAndSettle();
      expect(_group(201), findsOneWidget);
      expect(api.offsets, [0, 100, 0]);
      await _close(tester);
    },
  );

  testWidgets('community timeline ignores delayed page after its visit ends', (
    tester,
  ) async {
    final api = _CommunityFeedApi();
    final pending = Completer<List<Json>>();
    api.delayedPage = pending;
    await _open(tester, api);
    await tester.scrollUntilVisible(_more, 500, scrollable: _scroller);
    await Scrollable.ensureVisible(tester.element(_more), alignment: .5);
    await tester.pumpAndSettle();
    expect(_more.hitTestable(), findsOneWidget);
    await tester.tap(_more.hitTestable());
    await tester.pump();
    expect(api.anchors, [null, '101']);
    api.generation++;
    pending.complete([api._post(100)]);
    await tester.pumpAndSettle();
    final position = tester.state<ScrollableState>(_scroller).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('feed-post-100')), findsNothing);
    expect(tester.takeException(), isNull);
    await _close(tester);
  });
}
