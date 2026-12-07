import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../models/feed_models.dart';

/// Only public provider IDs are sent. Never send ChatNet auth or store media URLs.
class StoryMusicSource {
  StoryMusicSource({
    http.Client? client,
    String clientId = const String.fromEnvironment('JAMENDO_CLIENT_ID'),
  }) : _client = client ?? http.Client(),
       _clientId = clientId.trim();

  final http.Client _client;
  final String _clientId;
  final _cache = <String, ({Uri uri, DateTime expires})>{};
  final _pending = <String, Future<Uri>>{};
  bool _closed = false;

  Future<Uri> resolve(StoryMusic music) {
    if (_closed || _clientId.isEmpty || !music.playable) {
      return Future.error(StateError('Story music unavailable'));
    }
    final id = music.trackId;
    final cached = _cache[id];
    if (cached != null && cached.expires.isAfter(DateTime.now())) {
      return Future.value(cached.uri);
    }
    return _pending.putIfAbsent(id, () async {
      try {
        final response = await _client
            .get(
              Uri.https('api.jamendo.com', '/v3.0/tracks/', {
                'client_id': _clientId,
                'format': 'json',
                'id': id,
                'type': 'single+albumtrack',
                'limit': '1',
                'audioformat': 'mp31',
              }),
            )
            .timeout(const Duration(seconds: 8));
        if (_closed || response.statusCode != 200) {
          throw StateError('Music unavailable');
        }
        final data = jsonDecode(response.body);
        if (data is! Map ||
            data['headers'] is! Map ||
            data['headers']['status'] != 'success' ||
            data['results'] is! List) {
          throw const FormatException('Invalid music response');
        }
        for (final track in data['results'] as List) {
          if (track is! Map || track['id'].toString() != id) continue;
          final url = Uri.tryParse(track['audio']?.toString() ?? '');
          if (url == null ||
              url.scheme != 'https' ||
              url.host.isEmpty ||
              url.userInfo.isNotEmpty) {
            continue;
          }
          _cache[id] = (
            uri: url,
            expires: DateTime.now().add(const Duration(minutes: 2)),
          );
          while (_cache.length > 64) {
            _cache.remove(_cache.keys.first);
          }
          return url;
        }
        throw StateError('Track unavailable');
      } finally {
        _pending.remove(id);
      }
    });
  }

  void invalidate(StoryMusic music) => _cache.remove(music.trackId);

  void dispose() {
    _closed = true;
    _cache.clear();
    _client.close();
  }
}
