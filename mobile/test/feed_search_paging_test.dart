import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_shad_theme.dart';
import 'package:soco/core/widgets/sovo_refresh.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_screen.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

class _SearchApi extends DemoApi {
  final queries = <(String, String?)>[];
  final pages = <(String, String?), FutureOr<List<Json>>>{};

  List<Json> page(List<int> ids) => [
    for (final id in ids)
      {
        'id': id,
        'author': 'sample',
        'content': 'Fixture search $id',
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
      final query = uri.queryParameters['q'];
      if (query == null) return <Json>[];
      final key = (query, uri.queryParameters['before']);
      queries.add(key);
      return await (pages[key] ?? <Json>[]);
    }
    if (method == 'GET' && uri.path == '/api/stories') return <Json>[];
    return super.request(method, path, body);
  }
}

Widget _screen(_SearchApi api, String query) => ProviderScope(
  overrides: [apiProvider.overrideWithValue(api)],
  child: MaterialApp(
    theme: buildSocoTheme(),
    builder: (_, child) => ShadTheme(
      data: socoShadTheme,
      child: ShadAppBuilder(child: child),
    ),
    home: Scaffold(
      body: FeedScreen(api: api, query: query),
    ),
  ),
);

Future<void> _open(WidgetTester tester, _SearchApi api) async {
  tester.view.physicalSize = const Size(390, 5500);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(api.dispose);
  await tester.pumpWidget(_screen(api, 'beach'));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
}

Finder _row(int id) => find.byKey(ValueKey('feed-row-$id'));
Finder get _more => find.widgetWithText(OutlinedButton, 'Tải thêm bài viết');

Future<void> _loadMore(WidgetTester tester) async {
  expect(_more, findsOneWidget);
  await tester.ensureVisible(_more);
  await tester.tap(_more);
  await tester.pumpAndSettle();
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

Finder get _retry => find.widgetWithText(
  TextButton,
  'Không thể tìm kiếm bài viết. Hãy thử lại.',
);

void main() {
  testWidgets('failed search page retains rows and retries the same cursor', (
    tester,
  ) async {
    final api = _SearchApi();
    final failed = Completer<List<Json>>();
    api.pages[('beach', null)] = api.page([10, 9, 8, 7, 6]);
    api.pages[('beach', '6')] = failed.future;
    await _open(tester, api);
    await tester.ensureVisible(_more);
    await tester.tap(_more);
    await tester.pump();
    expect(api.queries.last, ('beach', '6'));
    failed.completeError(StateError('fixture network failure'));
    await tester.pumpAndSettle();
    expect(_retry, findsOneWidget);
    expect(_row(10), findsOneWidget);
    expect(_row(6), findsOneWidget);
    expect(_more, findsNothing);
    api.pages[('beach', '6')] = api.page([5, 4]);
    await tester.ensureVisible(_retry);
    await tester.tap(_retry);
    await tester.pumpAndSettle();
    expect(api.queries, [('beach', null), ('beach', '6'), ('beach', '6')]);
    for (final id in [10, 9, 8, 7, 6, 5, 4]) {
      expect(_row(id), findsOneWidget);
    }
    expect(_retry, findsNothing);
    expect(_more, findsNothing);
    await _close(tester);
  });

  testWidgets('a new query retries its failed first page, not an old cursor', (
    tester,
  ) async {
    final api = _SearchApi();
    final oldFailure = Completer<List<Json>>();
    final newFailure = Completer<List<Json>>();
    api.pages[('beach', null)] = api.page([10, 9, 8, 7, 6]);
    api.pages[('beach', '6')] = oldFailure.future;
    api.pages[('mountain', null)] = newFailure.future;
    await _open(tester, api);
    await tester.ensureVisible(_more);
    await tester.tap(_more);
    await tester.pump();
    oldFailure.completeError(StateError('fixture network failure'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_screen(api, 'mountain'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(api.queries.last, ('mountain', null));
    newFailure.completeError(StateError('fixture network failure'));
    await tester.pumpAndSettle();
    expect(_row(10), findsNothing);
    expect(_retry, findsOneWidget);
    api.pages[('mountain', null)] = api.page([30, 29]);
    await tester.ensureVisible(_retry);
    await tester.tap(_retry);
    await tester.pumpAndSettle();
    expect(api.queries, [
      ('beach', null),
      ('beach', '6'),
      ('mountain', null),
      ('mountain', null),
    ]);
    expect(_row(30), findsOneWidget);
    expect(_retry, findsNothing);
    await _close(tester);
  });

  testWidgets('search cursor follows the raw last ID, not deduplicated rows', (
    tester,
  ) async {
    final api = _SearchApi();
    api.pages[('beach', null)] = api.page([10, 9, 8, 7, 6]);
    // Synthetic duplicate response: the final raw ID is already in this page.
    api.pages[('beach', '6')] = api.page([5, 4, 3, 2, 3]);
    api.pages[('beach', '3')] = api.page([2, 1]);
    await _open(tester, api);
    await _loadMore(tester);
    expect(_row(3), findsOneWidget);
    await _loadMore(tester);
    expect(api.queries, [('beach', null), ('beach', '6'), ('beach', '3')]);
    expect(_row(1), findsOneWidget);
    expect(_row(2), findsOneWidget);
    expect(_more, findsNothing);
    await _close(tester);
  });

  testWidgets(
    'search keeps a full duplicate-only page if its cursor advances',
    (tester) async {
      final api = _SearchApi();
      // A synthetic overlapping page with a server cursor lower than the last
      // requested ID but no new visible rows.
      api.pages[('beach', null)] = api.page([10, 8, 7, 6, 9]);
      api.pages[('beach', '9')] = api.page([8, 7, 6, 6, 6]);
      api.pages[('beach', '6')] = api.page([5]);
      await _open(tester, api);
      await _loadMore(tester);
      expect(_row(6), findsOneWidget);
      await _loadMore(tester);
      expect(api.queries, [('beach', null), ('beach', '9'), ('beach', '6')]);
      expect(_row(5), findsOneWidget);
      expect(_more, findsNothing);
      await _close(tester);
    },
  );

  testWidgets('search stops a full repeated or non-progressing cursor', (
    tester,
  ) async {
    final api = _SearchApi();
    api.pages[('beach', null)] = api.page([10, 9, 8, 7, 6]);
    api.pages[('beach', '6')] = api.page([5, 5, 5, 5, 6]);
    await _open(tester, api);
    await _loadMore(tester);
    expect(_row(5), findsOneWidget);
    expect(_more, findsNothing);
    expect(api.queries, [('beach', null), ('beach', '6')]);
    await _close(tester);
  });

  testWidgets('refresh replaces the cursor and ignores an old pending page', (
    tester,
  ) async {
    final api = _SearchApi();
    final oldPage = Completer<List<Json>>();
    api.pages[('beach', null)] = api.page([10, 9, 8, 7, 6]);
    api.pages[('beach', '6')] = oldPage.future;
    await _open(tester, api);
    await tester.ensureVisible(_more);
    await tester.tap(_more);
    await tester.pump();
    expect(api.queries.last, ('beach', '6'));
    api.pages[('beach', null)] = api.page([20, 19, 18, 17, 16]);
    api.pages[('beach', '16')] = api.page([15]);
    final refresh = tester
        .widget<SovoRefresh>(find.byType(SovoRefresh))
        .onRefresh();
    await tester.pumpAndSettle();
    await refresh;
    oldPage.complete(api.page([5, 4, 3, 2, 1]));
    await tester.pumpAndSettle();
    expect(_row(5), findsNothing);
    await _loadMore(tester);
    expect(api.queries, [
      ('beach', null),
      ('beach', '6'),
      ('beach', null),
      ('beach', '16'),
    ]);
    expect(_row(15), findsOneWidget);
    await _close(tester);
  });

  testWidgets('query change resets the raw cursor and discards an old page', (
    tester,
  ) async {
    final api = _SearchApi();
    final oldPage = Completer<List<Json>>();
    api.pages[('beach', null)] = api.page([10, 9, 8, 7, 6]);
    api.pages[('beach', '6')] = oldPage.future;
    api.pages[('mountain', null)] = api.page([30, 29, 28, 27, 26]);
    api.pages[('mountain', '26')] = api.page([25]);
    await _open(tester, api);
    await tester.ensureVisible(_more);
    await tester.tap(_more);
    await tester.pump();
    await tester.pumpWidget(_screen(api, 'mountain'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    oldPage.complete(api.page([5, 4, 3, 2, 1]));
    await tester.pumpAndSettle();
    expect(_row(5), findsNothing);
    await _loadMore(tester);
    expect(api.queries, [
      ('beach', null),
      ('beach', '6'),
      ('mountain', null),
      ('mountain', '26'),
    ]);
    expect(_row(25), findsOneWidget);
    await _close(tester);
  });

  testWidgets('search ignores a delayed page after its visit ends', (
    tester,
  ) async {
    final api = _SearchApi();
    final pending = Completer<List<Json>>();
    api.pages[('beach', null)] = api.page([10, 9, 8, 7, 6]);
    api.pages[('beach', '6')] = pending.future;
    await _open(tester, api);
    await tester.ensureVisible(_more);
    await tester.tap(_more);
    await tester.pump();
    expect(api.queries.last, ('beach', '6'));
    api.generation++;
    pending.complete(api.page([5, 4]));
    await tester.pumpAndSettle();
    expect(_row(5), findsNothing);
    expect(_row(6), findsOneWidget);
    api.pages[('mountain', null)] = api.page([30]);
    await tester.pumpWidget(_screen(api, 'mountain'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(_row(30), findsOneWidget);
    await _close(tester);
  });

  testWidgets(
    'search debounce from the previous visit cannot start a request',
    (tester) async {
      final api = _SearchApi();
      addTearDown(api.dispose);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_screen(api, 'beach'));
      api.generation++;
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(api.queries, isEmpty);
      await _close(tester);
    },
  );
}
