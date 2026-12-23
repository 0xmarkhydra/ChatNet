import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soco/feed_post_detail.dart';
import 'package:soco/features/feed/presentation/feed_thread_composer.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/features/feed/presentation/widgets/feed_thread_parts.dart';

/// Fails the first thread-part write, then behaves like the demo server.
class _FlakyPartsApi extends DemoApi {
  int failures = 1;
  final partBodies = <Json>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (path.endsWith('/thread-parts')) {
      partBodies.add({...?body});
      if (failures > 0) {
        failures--;
        throw const ApiError('offline', 503);
      }
    }
    return super.request(method, path, body);
  }
}

Future<Json?> _openComposer(WidgetTester tester, Api api) async {
  Json? posted;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => FeedThreadComposer(
                api: api,
                onPosted: (post) => posted = post,
              ),
            ),
          ),
          child: const Text('compose'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('compose'));
  await tester.pumpAndSettle();
  return posted;
}

/// Demo requests resolve across several microtask turns; pump until the
/// whole post-then-parts sequence has finished.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('TH-02 parts render in order with position badges', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FeedThreadParts(
            fetchProfileImage: false,
            post: {
              'id': 5,
              'author': 'alex',
              'authorDisplayName': 'Alex Trần',
              'threadParts': [
                {'position': 3, 'content': 'Phần ba'},
                {'position': 2, 'content': 'Phần hai'},
                {'position': 4, 'content': '   '},
              ],
            },
          ),
        ),
      ),
    );
    expect(find.text('2/3'), findsOneWidget);
    expect(find.text('3/3'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Phần hai')).dy,
      lessThan(tester.getTopLeft(find.text('Phần ba')).dy),
    );
    expect(find.bySemanticsLabel('Phần 2 trên 3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TH-05 posts the first box, then each part with its position', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _FlakyPartsApi();
    Json? posted;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => FeedThreadComposer(
                  api: api,
                  onPosted: (post) => posted = post,
                ),
              ),
            ),
            child: const Text('compose'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('compose'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('feed-thread-input-0')),
      'Kinh nghiệm đi Kamakura',
    );
    await tester.enterText(
      find.byKey(const ValueKey('feed-thread-input-1')),
      'Tip mua vé Enoden',
    );
    await tester.tap(find.byKey(const ValueKey('feed-thread-add')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('feed-thread-input-2')),
      'Ngắm Phú Sĩ lúc 16h30',
    );
    await tester.pump();
    expect(find.text('Đăng (3)'), findsOneWidget);
    final postButton = find.byKey(const ValueKey('feed-thread-post'));
    expect(tester.getSize(postButton).height, greaterThanOrEqualTo(44));

    await tester.tap(postButton);
    await _settle(tester);
    // The first part failed: the root stays saved and the rest can retry.
    expect(find.byKey(const ValueKey('feed-thread-error')), findsOneWidget);
    expect(find.text('Đăng phần còn lại'), findsOneWidget);
    expect(posted, isNull);
    final rootCount = api.posts
        .where((p) => p['content'] == 'Kinh nghiệm đi Kamakura')
        .length;
    expect(rootCount, 1);

    await tester.tap(postButton);
    await _settle(tester);
    expect(posted, isNotNull);
    expect(
      api.posts.where((p) => p['content'] == 'Kinh nghiệm đi Kamakura').length,
      1,
    );
    expect(api.partBodies.map((body) => body['position']).toList(), [2, 2, 3]);
    expect(FeedThreadParts.partsOf(posted!).map((p) => p['content']), [
      'Tip mua vé Enoden',
      'Ngắm Phú Sĩ lúc 16h30',
    ]);
    expect(find.byKey(const ValueKey('feed-thread-composer')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TH-05 a single box posts as an ordinary post', (tester) async {
    final api = DemoApi();
    Json? posted;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => FeedThreadComposer(
                  api: api,
                  onPosted: (post) => posted = post,
                ),
              ),
            ),
            child: const Text('compose'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('compose'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('feed-thread-input-0')),
      'Chỉ một phần',
    );
    await tester.tap(find.byKey(const ValueKey('feed-thread-remove-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feed-thread-post')));
    await _settle(tester);
    expect(posted?['content'], 'Chỉ một phần');
    expect(FeedThreadParts.partsOf(posted!), isEmpty);
  });

  testWidgets('feed launcher opens the thread composer', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    expect(await _openComposer(tester, DemoApi()), isNull);
    expect(find.byKey(const ValueKey('feed-thread-composer')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TH-04 post detail shows the whole self-thread', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    final root = api.posts.first;
    root['threadParts'] = [
      {'id': 901, 'position': 2, 'content': 'Phần tiếp theo của chuỗi'},
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: FeedPostDetail(
            api: api,
            initialPost: {...root},
            onUpdate: (_) {},
            onShare: (_) async {},
            onPostAction: (_, _) async {},
            onCommentAction: (_, _, _) async => null,
          ),
        ),
      ),
    );
    await _settle(tester);
    expect(find.text('Phần tiếp theo của chuỗi'), findsOneWidget);
    expect(find.text('2/2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
