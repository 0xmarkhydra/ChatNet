import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

class _CommunityFeedApi extends DemoApi {
  final anchors = <String?>[];
  final pages = <String?, List<int>>{};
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

void main() {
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
}
