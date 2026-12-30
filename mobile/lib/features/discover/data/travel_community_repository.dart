import 'dart:math';
import '../../../api.dart';

const hubBase = '/api/feed/community';

String hubDraftId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final s = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
}

class HubPage {
  const HubPage(this.items, this.more, [this.topics = const []]);
  final List<Json> items;

  /// Topics of the matching groups, only on their first page.
  final List<String> topics;
  final bool more;
}

class HubOptions {
  const HubOptions(this.places, this.topics, this.trips);
  final List<Json> places, topics, trips;
}

class TravelCommunityRepository {
  const TravelCommunityRepository(this.api);
  final Api api;
  String _path(String path, Map<String, String> query) =>
      Uri(path: path, queryParameters: query).toString();
  Future<HubOptions> options() async {
    final responses = await Future.wait([
      api.request('GET', '/api/feed/places?limit=80'),
      api.request('GET', '/api/feed/topics?suggest=1&limit=100'),
      api.request('GET', '$hubBase/trips'),
    ]);
    return HubOptions(
      objects(responses[0]),
      objects(responses[1]),
      objects(responses[2]),
    );
  }

  Future<HubPage> page(
    String kind,
    Map<String, String> filter,
    int before,
  ) async {
    final query = {...filter, if (before > 0) 'before': '$before'};
    if (kind == 'groups') {
      final raw = object(
        await api.request(
          'GET',
          _path('/api/groups/public', {
            'q': query['q'] ?? '',
            'place': query['place'] ?? '',
            'topic': query['topic'] ?? '',
            'facets': '1',
            'limit': '30',
            if (before > 0) 'before': '$before',
          }),
        ),
      );
      final rows = objects(raw['items']);
      return HubPage(rows, rows.length == 30, [
        ...?(raw['topics'] as List?)?.cast<String>(),
      ]);
    }
    final raw = object(
      await api.request(
        'GET',
        _path(
          kind == 'locals' ? '$hubBase/locals' : '$hubBase/entries',
          kind == 'locals'
              ? {
                  'place': query['place'] ?? '',
                  if (before > 0) 'before': '$before',
                }
              : {...query, 'kind': kind},
        ),
      ),
    );
    return HubPage(objects(raw['items']), raw['hasMore'] == true);
  }

  Future<HubPage> answers(int id, int before) async {
    final raw = object(
      await api.request(
        'GET',
        _path('$hubBase/entry/$id/answers', {
          if (before > 0) 'before': '$before',
        }),
      ),
    );
    return HubPage(objects(raw['items']), raw['hasMore'] == true);
  }

  Future<List<Json>> members(int id) async =>
      objects(await api.request('GET', '$hubBase/entry/$id/members'));
  Future<bool> preference() async =>
      object(
        await api.request('GET', '$hubBase/local-preference'),
      )['enabled'] ==
      true;
  Future<void> setPreference(bool enabled) async {
    await api.request('PUT', '$hubBase/local-preference', {'enabled': enabled});
  }

  Future<dynamic> create(String id, Json body) =>
      api.request('PUT', '$hubBase/entries/$id', body);
  Future<dynamic> createGroup(Json body) => api.request(
    'POST',
    '/api/conversations/groups',
    {...body, 'usernames': <String>[], 'rules': ''},
  );
  Future<Json> joinGroup(int id) async =>
      object(await api.request('POST', '/api/groups/$id/join'));
  Future<Json> chat(String username) async => object(
    await api.request('POST', '/api/conversations/direct', {
      'username': username,
    }),
  );
  Future<Json> conversation(int id) async {
    final rows = objects(await api.request('GET', '/api/conversations?id=$id'));
    return rows.firstWhere((row) => row['id'] == id);
  }

  Future<dynamic> entryAction(
    String method,
    int id, [
    String suffix = '',
    Json? body,
  ]) => api.request(method, '$hubBase/entry/$id$suffix', body);
  Future<dynamic> report(String type, int id, String reason) => api.request(
    'POST',
    '/api/feed/reports',
    {'targetType': type, 'targetId': id, 'reason': reason},
  );
  Future<dynamic> block(int id) => api.request('POST', '/api/users/$id/block');
}
