import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:soco/features/story/data/story_music_source.dart';

void main() {
  test(
    'resolves the requested public track without session credentials',
    () async {
      final client = MockClient((request) async {
        expect(request.url.host, 'api.jamendo.com');
        expect(request.url.queryParameters['id'], '123');
        expect(request.headers.containsKey('authorization'), isFalse);
        return http.Response(
          jsonEncode({
            'headers': {'status': 'success'},
            'results': [
              {'id': '123', 'audio': 'https://example.test/track.mp3'},
            ],
          }),
          200,
        );
      });
      final source = StoryMusicSource(client: client, clientId: 'test');
      expect(
        await source.resolve('123'),
        Uri.parse('https://example.test/track.mp3'),
      );
      source.dispose();
    },
  );

  test('rejects invalid IDs and insecure or mismatched tracks', () async {
    var requests = 0;
    final source = StoryMusicSource(
      clientId: 'test',
      client: MockClient((_) async {
        requests++;
        return http.Response(
          jsonEncode({
            'headers': {'status': 'success'},
            'results': [
              {'id': '123', 'audio': 'http://example.test/track.mp3'},
              {'id': '456', 'audio': 'https://example.test/other.mp3'},
            ],
          }),
          200,
        );
      }),
    );
    await expectLater(source.resolve('123+456'), throwsArgumentError);
    expect(requests, 0);
    await expectLater(source.resolve('123'), throwsStateError);
    source.dispose();
  });
}
