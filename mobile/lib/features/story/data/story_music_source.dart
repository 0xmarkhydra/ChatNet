import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../models/feed_models.dart';

class StoryMusicTrack {
  const StoryMusicTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.seconds,
    required this.license,
  });
  final String id, title, artist, license;
  final double seconds;
  StoryMusic segment(double start, double duration) => StoryMusic(
    provider: 'jamendo',
    trackId: id,
    title: title,
    artist: artist,
    start: start,
    duration: duration,
  );
}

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

  Future<List<StoryMusicTrack>> search(String query) async {
    if (_closed || _clientId.isEmpty) throw StateError('Music unavailable');
    final response = await _client
        .get(
          Uri.https('api.jamendo.com', '/v3.0/tracks/', {
            'client_id': _clientId,
            'format': 'json',
            'limit': '20',
            'audioformat': 'mp31',
            'include': 'licenses',
            if (query.trim().isNotEmpty)
              'search': query.trim()
            else
              'order': 'popularity_week',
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
    final tracks = <StoryMusicTrack>[];
    for (final row in data['results'] as List) {
      if (row is! Map ||
          row['id'] is! String ||
          row['name'] is! String ||
          row['duration'] is! num) {
        continue;
      }
      final license = Uri.tryParse(row['license_ccurl']?.toString() ?? '');
      final download = Uri.tryParse(row['audiodownload']?.toString() ?? '');
      final audio = Uri.tryParse(row['audio']?.toString() ?? '');
      if (license == null ||
          license.host != 'creativecommons.org' ||
          license.scheme != 'https' ||
          download == null ||
          download.scheme != 'https' ||
          download.host.isEmpty ||
          download.userInfo.isNotEmpty ||
          audio == null ||
          audio.scheme != 'https' ||
          audio.host.isEmpty ||
          audio.userInfo.isNotEmpty ||
          row['audiodownload_allowed'] != true) {
        continue;
      }
      // Production export follows Web's unrestricted-license policy.
      final code = license.path.startsWith('/publicdomain/zero/')
          ? 'CC0'
          : license.path.startsWith('/publicdomain/mark/')
          ? 'PDM'
          : null;
      if (code == null) continue;
      final track = StoryMusicTrack(
        id: row['id'] as String,
        title: row['name'] as String,
        artist: row['artist_name']?.toString() ?? '',
        seconds: (row['duration'] as num).toDouble(),
        license: code,
      );
      if (!track.seconds.isFinite ||
          track.seconds < 5 ||
          !track.segment(0, 5).playable) {
        continue;
      }
      tracks.add(track);
      _cache[track.id] = (
        uri: audio,
        expires: DateTime.now().add(const Duration(minutes: 2)),
      );
      while (_cache.length > 64) {
        _cache.remove(_cache.keys.first);
      }
    }
    return List.unmodifiable(tracks);
  }

  void invalidate(StoryMusic music) => _cache.remove(music.trackId);

  void dispose() {
    _closed = true;
    _cache.clear();
    _client.close();
  }
}
