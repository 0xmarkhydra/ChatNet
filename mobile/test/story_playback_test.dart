import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:soco/features/story/story.dart';
import 'package:soco/models/models.dart';

const track = StoryMusic(
  provider: 'jamendo',
  trackId: '123',
  title: 'Track',
  artist: 'Artist',
  start: 3.5,
  duration: 12,
);

void main() {
  test('visual duration matches web even if audio is unavailable', () {
    expect(storyVisualDuration(hasMedia: true), const Duration(seconds: 5));
    expect(storyVisualDuration(hasMedia: false), const Duration(seconds: 15));
    expect(
      storyVisualDuration(hasMedia: true, music: track),
      const Duration(seconds: 12),
    );
  });

  test('canonical story link never includes a signed media URL', () {
    expect(
      storyShareUri(42).toString(),
      'https://chat.codelocal.cloud/stories/42',
    );
    expect(
      storyShareUri(42, highlightOwner: 'alice').toString(),
      'https://chat.codelocal.cloud/stories/highlights/alice/42',
    );
    expect(() => storyShareUri(0), throwsArgumentError);
    expect(() => storyShareUri(42, highlightOwner: 'a/b'), throwsArgumentError);
  });

  test(
    'Jamendo source deduplicates, caches and invalidates public track IDs',
    () async {
      var requests = 0;
      final source = StoryMusicSource(
        clientId: 'test',
        client: MockClient((request) async {
          requests++;
          expect(request.url.host, 'api.jamendo.com');
          expect(request.url.queryParameters['audioformat'], 'mp31');
          expect(request.headers.containsKey('authorization'), isFalse);
          return http.Response(
            jsonEncode({
              'headers': {'status': 'success'},
              'results': [
                {'id': '123', 'audio': 'https://example.com/track.mp3'},
              ],
            }),
            200,
          );
        }),
      );
      try {
        final resolved = await Future.wait([
          source.resolve(track),
          source.resolve(track),
        ]);
        expect(resolved.first, resolved.last);
        await source.resolve(track);
        expect(requests, 1);
        source.invalidate(track);
        await source.resolve(track);
        expect(requests, 2);
      } finally {
        source.dispose();
      }
    },
  );

  test('rejects insecure media URL and does not cache failed lookup', () async {
    var requests = 0;
    final source = StoryMusicSource(
      clientId: 'test',
      client: MockClient((_) async {
        requests++;
        return http.Response(
          jsonEncode({
            'headers': {'status': 'success'},
            'results': [
              {'id': '123', 'audio': 'http://example.com/track.mp3'},
            ],
          }),
          200,
        );
      }),
    );
    try {
      await expectLater(source.resolve(track), throwsStateError);
      await expectLater(source.resolve(track), throwsStateError);
      expect(requests, 2);
    } finally {
      source.dispose();
    }
  });
}
