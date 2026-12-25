import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/data/chatnet_repositories.dart';
import 'package:soco/demo.dart';

Json _post(int id) => {
  'id': id,
  'author': 'sample',
  'content': 'Post $id',
  'likes': 0,
  'liked': false,
  'comments': <Json>[],
  'createdAt': '2026-12-21T00:01:00Z',
};

class _RankedFeedApi extends DemoApi {
  final requests = <Uri>[];
  Object? response;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    expect(method, 'GET');
    expect(body, isNull);
    final uri = Uri.parse(path);
    expect(uri.path, '/api/posts');
    requests.add(uri);
    return response;
  }
}

void main() {
  late _RankedFeedApi api;
  late FeedRepository repository;

  setUp(() {
    api = _RankedFeedApi();
    repository = FeedRepository(api);
    addTearDown(api.dispose);
  });

  test('keeps the server order and forwards the opaque cursor', () async {
    const token = 'opaque+/=token';
    api.response = {
      'posts': [_post(6), _post(12)],
      'nextCursor': token,
    };
    final first = await repository.rankedPosts(limit: 2);
    expect(first.posts.map((item) => item.id), [6, 12]);
    expect(first.nextCursor, token);

    api.response = {
      'posts': [_post(4)],
    };
    final next = await repository.rankedPosts(
      limit: 2,
      cursor: first.nextCursor,
    );
    expect(next.posts.single.id, 4);
    expect(next.nextCursor, isNull);
    expect(api.requests.map((it) => it.queryParameters), [
      {'ranked': '1', 'limit': '2'},
      {'ranked': '1', 'limit': '2', 'cursor': token},
    ]);
  });

  test('accepts a final empty page', () async {
    api.response = {'posts': <Json>[]};
    final page = await repository.rankedPosts();
    expect(page.posts, isEmpty);
    expect(page.nextCursor, isNull);
  });

  test(
    'does not mistake an older server array response for ranked data',
    () async {
      api.response = [_post(1)];
      await expectLater(repository.rankedPosts(), throwsFormatException);
    },
  );

  test('rejects invalid ranked cursors and response shapes', () async {
    for (final value in [
      {'nextCursor': 'token'},
      {'posts': <Json>[], 'nextCursor': 12},
      {'posts': <Json>[], 'nextCursor': ''},
    ]) {
      api.response = value;
      await expectLater(repository.rankedPosts(), throwsFormatException);
    }
  });
}
