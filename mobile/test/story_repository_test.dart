import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/features/story/story.dart';
import 'package:soco/models/models.dart';

class RecordingApi extends Api {
  final calls = <(String, String, Json?)>[];
  Object? response;
  Object? failure;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    calls.add((method, path, body));
    if (failure != null) throw failure!;
    return response;
  }
}

void main() {
  const music = StoryMusic(
    provider: 'jamendo',
    trackId: '123',
    title: 'Title',
    artist: 'Artist',
    start: 2.5,
    duration: 10,
  );
  const attachment = MediaAttachment(
    id: 2,
    storageRef: 'story/object',
    name: 'photo.png',
    contentType: 'image/png',
    sizeBytes: 100,
    kind: MediaKind.image,
    url: 'https://example.com/photo',
  );
  final story = Story(
    id: 4,
    author: 'alice',
    createdAt: '2026-12-07T00:00:00Z',
    expiresAt: '2026-12-08T00:00:00Z',
    attachment: attachment,
    music: music,
    title: 'Highlight',
  );

  test('story metadata survives DTO and nullable copyWith', () {
    final decoded = Story.fromJson(story.toJson());
    expect(decoded.music?.toJson(), music.toJson());
    expect(decoded.music?.playable, isTrue);
    expect(decoded.title, 'Highlight');
    expect(decoded.copyWith(music: null).music, isNull);
    expect(decoded.copyWith(title: null).title, isNull);
    expect(
      Story.fromJson(decoded.copyWith(music: null).toJson()).music,
      isNull,
    );
  });

  test(
    'list, highlights and publishing retain the existing wire contract',
    () async {
      final api = RecordingApi();
      final repo = StoryRepository(api);
      api.response = [story.toJson()];
      expect((await repo.list()).single.music?.trackId, '123');
      expect(api.calls.last.$2, '/api/stories?includeText=true');
      expect((await repo.highlights('a+b')).single.title, 'Highlight');
      expect(api.calls.last.$2, '/api/stories/highlights?username=a%2Bb');
      api.response = story.toJson();
      expect((await repo.publishMedia(attachment, music: music)).id, 4);
      expect(api.calls.last.$1, 'POST');
      expect(api.calls.last.$2, '/api/stories');
      expect(api.calls.last.$3, {
        'attachment': attachment.toUploadRequestJson(),
        'music': music.toJson(),
      });
      await repo.publishText(' hello ', 'berry');
      expect(api.calls.last.$3, {'text': 'hello', 'background': 'berry'});
      await repo.delete(4);
      expect(api.calls.last, ('DELETE', '/api/stories/4', null));
    },
  );

  test('an ambiguous publish is never silently retried', () async {
    final api = RecordingApi()..failure = const ApiError('offline');
    await expectLater(
      StoryRepository(api).publishText('hello', 'berry'),
      throwsA(isA<ApiError>()),
    );
    expect(api.calls, hasLength(1));
  });
}
