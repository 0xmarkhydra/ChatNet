import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/data/chatnet_repositories.dart';
import 'package:soco/demo.dart';

class _FeedApi extends DemoApi {
  final requests = <Uri>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    expect(method, 'GET');
    expect(body, isNull);
    final uri = Uri.parse(path);
    expect(uri.path, '/api/posts');
    requests.add(uri);
    return [
      {
        'id': 12,
        'author': 'friend',
        'content': 'From the filtered feed',
        'likes': 0,
        'liked': false,
        'comments': <Json>[],
        'createdAt': '2026-12-21T01:02:03Z',
      },
    ];
  }
}

void main() {
  late _FeedApi api;
  late FeedRepository repository;

  setUp(() {
    api = _FeedApi();
    repository = FeedRepository(api);
    addTearDown(api.dispose);
  });

  test('SOC-001 Friends feed uses the server scope on every page', () async {
    final first = await repository.friendsPosts();
    expect(first.single.author, 'friend');
    await repository.friendsPosts(before: first.single.id, limit: 10);
    expect(api.requests.map((uri) => uri.queryParameters), [
      {'limit': '15', 'scope': 'following'},
      {'limit': '10', 'scope': 'following', 'before': '12'},
    ]);
  });

  test('SOC-001 Friends feed does not change All or Saved scope', () async {
    await repository.friendsPosts();
    await repository.posts();
    await repository.posts(saved: true);
    expect(api.requests.map((uri) => uri.queryParameters['scope']), [
      'following',
      null,
      'saved',
    ]);
  });
}
