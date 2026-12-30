import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/presentation/explore_topic_communities.dart';

class _TopicPagingFixture extends DemoApi {
  final offsets = <int>[];
  final before = <String?>[];
  bool failTopics = true;
  bool failPosts = true;
  bool repeatTopicOffset = false;
  bool repeatPostPage = false;

  Json topic(String key, String name) => {
    'key': key,
    'name': name,
    'postCount': 2,
    'authorCount': 1,
  };

  Json post(int id) => {
    'id': id,
    'author': 'fixture-author',
    'content': 'Bài nội dung $id',
  };

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final uri = Uri.parse(path);
    if (method == 'GET' && uri.path == '/api/feed/topics') {
      final offset = int.parse(uri.queryParameters['offset']!);
      offsets.add(offset);
      if (offset == 0) {
        return {
          'items': [topic('travel', 'Nhật ký')],
          'nextOffset': 1,
          'hasMore': true,
        };
      }
      if (repeatTopicOffset) {
        return {
          'items': [topic('travel', 'Nhật ký')],
          'nextOffset': offset,
          'hasMore': true,
        };
      }
      if (failTopics) {
        failTopics = false;
        throw const ApiError('Fixture page failed', 503);
      }
      return {
        'items': [topic('travel', 'Nhật ký'), topic('photo', 'Ảnh đẹp')],
        'nextOffset': 3,
        'hasMore': false,
      };
    }
    if (method == 'GET' && uri.path == '/api/posts') {
      final anchor = uri.queryParameters['before'];
      before.add(anchor);
      if (anchor == null || repeatPostPage) {
        return [for (var id = 100; id <= 114; id++) post(id)];
      }
      if (failPosts) {
        failPosts = false;
        throw const ApiError('Fixture post page failed', 503);
      }
      return [post(114), post(115)];
    }
    throw StateError('Topic fixture only reads the existing routes');
  }
}

class _DelayedTopics extends DemoApi {
  final requests = <Completer<Json>>[];
  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    final gate = Completer<Json>();
    requests.add(gate);
    return gate.future;
  }

  Json page(String name) => {
    'items': [
      {'key': name, 'name': name, 'postCount': 1, 'authorCount': 1},
    ],
    'hasMore': false,
  };
}

void main() {
  for (final switchAccount in [false, true]) {
    testWidgets(
      'late topic response cannot replace new results: account=$switchAccount',
      (tester) async {
        final api = _DelayedTopics();
        Future<void> mount(String query) => tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ExploreTopicCommunities(api: api, query: query),
              ),
            ),
          ),
        );
        await mount('old');
        expect(api.requests.length, 1);
        if (switchAccount) {
          api.session = {
            ...api.session!,
            'user': {...api.user, 'id': 999},
          };
        }
        await mount(switchAccount ? 'old' : 'new');
        expect(api.requests.length, 2);
        api.requests[1].complete(api.page('Fresh fixture'));
        await tester.pumpAndSettle();
        expect(find.text('Fresh fixture'), findsOneWidget);
        api.requests[0].complete(api.page('Stale fixture'));
        await tester.pumpAndSettle();
        expect(find.text('Fresh fixture'), findsOneWidget);
        expect(find.text('Stale fixture'), findsNothing);
      },
    );
  }

  Future<void> mount(
    WidgetTester tester,
    _TopicPagingFixture api, {
    ValueChanged<int>? onOpen,
  }) async {
    tester.view.physicalSize = const Size(390, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ExploreTopicCommunities(
              api: api,
              query: '',
              onOpenPost: onOpen,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.scrollUntilVisible(
      target,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(target.hitTestable());
    await tester.pumpAndSettle();
  }

  testWidgets('DC-06 retry keeps the topic page offset and existing topics', (
    tester,
  ) async {
    final api = _TopicPagingFixture();
    await mount(tester, api);
    await tap(tester, find.text('Tải thêm'));
    expect(find.text('Nhật ký'), findsOneWidget);
    await tap(tester, find.text('Không tải được chủ đề. Thử lại'));
    expect(api.offsets, [0, 1, 1]);
    expect(find.text('Nhật ký'), findsOneWidget);
    expect(find.text('Ảnh đẹp'), findsOneWidget);
  });

  testWidgets('DC-06 retries the same topic post anchor without duplication', (
    tester,
  ) async {
    final api = _TopicPagingFixture();
    var opened = 0;
    await mount(tester, api, onOpen: (id) => opened = id);
    await tap(tester, find.text('Nhật ký'));
    await tap(tester, find.text('Tải thêm'));
    expect(find.text('Bài nội dung 114'), findsOneWidget);
    await tap(tester, find.text('Không tải được chủ đề. Thử lại'));
    expect(api.before, [null, '114', '114']);
    expect(find.text('Bài nội dung 114'), findsOneWidget);
    await tap(tester, find.text('Bài nội dung 115'));
    expect(opened, 115);
  });
  testWidgets('SOC-009 rejects a non-advancing topic offset and can retry', (
    tester,
  ) async {
    final api = _TopicPagingFixture()
      ..failTopics = false
      ..repeatTopicOffset = true;
    await mount(tester, api);
    await tap(tester, find.text('Tải thêm'));
    expect(api.offsets, [0, 1]);
    expect(find.text('Nhật ký'), findsOneWidget);
    expect(find.text('Tải thêm'), findsNothing);

    api.repeatTopicOffset = false;
    await tap(tester, find.text('Không tải được chủ đề. Thử lại'));
    expect(api.offsets, [0, 1, 1]);
    expect(find.text('Ảnh đẹp'), findsOneWidget);
  });

  testWidgets('SOC-009 stops when an older post page is fully duplicated', (
    tester,
  ) async {
    final api = _TopicPagingFixture()..repeatPostPage = true;
    await mount(tester, api);
    await tap(tester, find.text('Nhật ký'));
    await tap(tester, find.text('Tải thêm'));
    expect(api.before, [null, '114']);
    expect(find.text('Bài nội dung 114'), findsOneWidget);
    expect(find.text('Tải thêm'), findsNothing);
  });
}
