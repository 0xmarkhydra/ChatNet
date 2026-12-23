import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_post_detail.dart';
import 'package:soco/state/app_providers.dart';

void main() {
  Future<List<String?>> openDetail(
    WidgetTester tester, {
    Map<String, Object?> extra = const {},
  }) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    final routes = <String?>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          onGenerateRoute: (settings) {
            routes.add(settings.name);
            return MaterialPageRoute<void>(builder: (_) => const Scaffold());
          },
          home: FeedPostDetail(
            api: api,
            initialPost: {
              'id': 1,
              'author': 'minhanh',
              'authorDisplayName': 'Minh Anh',
              'content': 'Đà Lạt',
              'background': 'blue',
              'topics': ['Du lịch'],
              'visibility': 'public',
              'photoSource': 'camera',
              'cameraCapturedAt': '2026-12-01T08:00:00Z',
              'createdAt': '2026-12-01T08:00:05Z',
              'attachments': [
                {'id': 1, 'kind': 'image', 'url': '/uploads/a.jpg'},
              ],
              'comments': [
                {'id': 1, 'author': 'a', 'content': 'liked most', 'likes': 5},
                {'id': 2, 'author': 'b', 'content': 'newest one', 'likes': 0},
              ],
              ...extra,
            },
            onUpdate: (_) {},
            onReaction: (_, _) async => {},
            onShare: (_) async {},
            onPostAction: (_, _) async {},
            onCommentAction: (_, _, _) async => null,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    return routes;
  }

  testWidgets('detail shows SNAP, topics and the text background', (
    tester,
  ) async {
    final routes = await openDetail(tester);
    expect(find.byKey(const ValueKey('post-snap-badge')), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).gradient != null,
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('# Du lịch'));
    await tester.pumpAndSettle();
    expect(routes.single, '/discover?tab=topics&topic=Du+l%E1%BB%8Bch');
  });

  testWidgets('public GPS post shows the check-in as a tag, not as text', (
    tester,
  ) async {
    await openDetail(
      tester,
      extra: {
        'content': '📍 Quán Ngon\nĂn tối',
        'publishLocation': {
          'latitude': 21.0,
          'longitude': 105.8,
          'accuracy': 20,
          'placeName': 'Cầu Giấy',
        },
      },
    );
    expect(find.textContaining('📍'), findsNothing);
    expect(
      find.textContaining('tại Quán Ngon', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Cầu Giấy'), findsOneWidget);
  });

  testWidgets('comments can be sorted by engagement', (tester) async {
    await openDetail(tester);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('newest one'), lessThan(top('liked most')));
    final sort = find.byKey(const ValueKey('post-comment-sort'));
    await tester.tap(sort);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tương tác nhiều nhất').last);
    await tester.pumpAndSettle();
    expect(top('liked most'), lessThan(top('newest one')));
  });
}
