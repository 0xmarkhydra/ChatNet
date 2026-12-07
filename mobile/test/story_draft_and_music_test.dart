import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:soco/api.dart';
import 'package:soco/features/story/story.dart';

class _SessionApi extends Api {
  _SessionApi(this.scope);
  final String scope;
  @override
  String? get chatStateStorageKey => scope;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('saved text survives reconstruction but not another session', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = _SessionApi('session-a');
    final store = StoryTextDraftStore(api);
    const draft = StoryTextDraft(
      text: 'Hello',
      background: 'berry',
      unconfirmed: true,
    );
    await store.save(draft);
    expect((await StoryTextDraftStore(api).load())?.toJson(), draft.toJson());
    expect(await StoryTextDraftStore(_SessionApi('session-b')).load(), isNull);
    api.generation++;
    expect(await store.load(), isNull);
    await expectLater(store.save(draft), throwsStateError);
  });

  test('invalid text and background are rejected', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = StoryTextDraftStore(_SessionApi('session-a'));
    await expectLater(
      store.save(const StoryTextDraft(text: '', background: 'berry')),
      throwsStateError,
    );
    await expectLater(
      store.save(const StoryTextDraft(text: 'hello', background: 'unknown')),
      throwsStateError,
    );
  });

  test(
    'music search only allows explicitly unrestricted downloadable tracks',
    () async {
      final source = StoryMusicSource(
        clientId: 'test',
        client: MockClient((request) async {
          expect(request.url.queryParameters['search'], 'song');
          expect(request.headers.containsKey('authorization'), isFalse);
          Map<String, Object> track(
            String id,
            String license, {
            bool download = true,
          }) => {
            'id': id,
            'name': 'Song',
            'artist_name': 'Artist',
            'duration': 20,
            'license_ccurl': license,
            'audio': 'https://example.com/audio',
            'audiodownload': 'https://example.com/download',
            'audiodownload_allowed': download,
          };
          return http.Response(
            jsonEncode({
              'headers': {'status': 'success'},
              'results': [
                track(
                  '1',
                  'https://creativecommons.org/publicdomain/zero/1.0/',
                ),
                track('2', 'https://creativecommons.org/licenses/by-nd/4.0/'),
                track(
                  '3',
                  'https://creativecommons.org/publicdomain/mark/1.0/',
                  download: false,
                ),
                track('4', 'https://unknown.example/publicdomain/zero/1.0/'),
              ],
            }),
            200,
          );
        }),
      );
      try {
        final tracks = await source.search('song');
        expect(tracks.map((t) => t.id), ['1']);
        expect(tracks.single.segment(3, 10).playable, isTrue);
      } finally {
        source.dispose();
      }
    },
  );
}
