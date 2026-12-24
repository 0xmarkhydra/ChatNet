import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

class _CommunityFeedApi extends DemoApi {
  final anchors = <String?>[];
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

void main() {
  testWidgets('SOC-010 retry keeps loaded posts and requests the same page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _CommunityFeedApi();
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();

    Future<void> tap(Finder target) async {
      await Scrollable.ensureVisible(tester.element(target), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(target.hitTestable());
      await tester.pumpAndSettle();
    }

    await tap(find.byKey(const ValueKey('nav-feed')));
    await tap(find.byKey(const ValueKey('feed-communities-toggle')));
    await tap(find.byKey(const ValueKey('feed-community-1')));

    final more = find.widgetWithText(TextButton, 'Tải thêm');
    final scroller = find
        .descendant(
          of: find.byKey(const ValueKey('feed-timeline-canvas')),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(more, 500, scrollable: scroller);
    await tap(more);
    expect(api.anchors, [null, '101']);
    expect(find.byKey(const ValueKey('feed-post-101')), findsOneWidget);

    final retry = find.byWidgetPredicate(
      (widget) =>
          widget is Text &&
          (widget.data == 'Không tải được bài viết. Thử lại.' ||
              (widget.data?.contains(_CommunityFeedApi.backendDetail) ??
                  false)),
    );
    await tester.scrollUntilVisible(retry, -500, scrollable: scroller);
    await tap(retry);
    expect(api.anchors, [null, '101', '101']);
    expect(find.textContaining(_CommunityFeedApi.backendDetail), findsNothing);
    final finalPost = find.byKey(const ValueKey('feed-post-100'));
    await tester.scrollUntilVisible(finalPost, 500, scrollable: scroller);
    expect(find.byKey(const ValueKey('feed-post-101')), findsOneWidget);
    expect(finalPost, findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
  });
}
