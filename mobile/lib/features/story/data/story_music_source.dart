import 'dart:convert';

import 'package:http/http.dart' as http;

class StoryMusicSource {
  StoryMusicSource({
    http.Client? client,
    String clientId = const String.fromEnvironment('JAMENDO_CLIENT_ID'),
  }) : _client = client ?? http.Client(),
       _clientId = clientId.trim();

  final http.Client _client;
  final String _clientId;
  bool _closed = false;
  bool get configured => !_closed && _clientId.isNotEmpty;

  Future<Uri> resolve(String id) async {
    if (!RegExp(r'^\d{1,20}$').hasMatch(id)) throw ArgumentError.value(id);
    if (_closed || _clientId.isEmpty) throw StateError('Music unavailable');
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
      if (track is! Map || track['id']?.toString() != id) continue;
      final uri = Uri.tryParse(track['audio']?.toString() ?? '');
      if (uri != null &&
          uri.scheme == 'https' &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty) {
        return uri;
      }
    }
    throw StateError('Track unavailable');
  }

  void dispose() {
    _closed = true;
    _client.close();
  }
}
