import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:soco/api.dart';
import 'package:soco/data/chat_local_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Story reply drafts stay in session memory only', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = Api();
    api.session = {
      'token':
          'test.${base64Url.encode(utf8.encode(jsonEncode({'sid': 'draft-story', 'uid': 1})))}.sig',
      'user': {'id': 1},
    };
    final first = ChatLocalState.shared(api);
    first.storyReplyDrafts[7] = (
      text: 'private unsent text',
      clientId: null,
      failed: false,
    );
    expect(
      ChatLocalState.shared(api).storyReplyDrafts[7]?.text,
      'private unsent text',
    );
    await first.persist();
    final restored = ChatLocalState(api);
    await restored.restore();
    expect(restored.storyReplyDrafts, isEmpty);
    expect(
      await api.storage.read(key: api.chatStateStorageKey!),
      isNot(contains('private unsent text')),
    );
    api.generation++;
    expect(ChatLocalState.shared(api).storyReplyDrafts, isEmpty);
    api.dispose();
  });
  test(
    'durable draft and outbox restore only for the original session',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final api = Api();
      String token(String sid) =>
          'test.${base64Url.encode(utf8.encode(jsonEncode({'sid': sid, 'uid': 1})))}.sig';
      api.session = {
        'token': token('session-a'),
        'user': {'id': 1},
      };
      final first = ChatLocalState(api);
      final id = ChatLocalState.clientId();
      first.drafts['2:0'] = {'text': 'direct'};
      first.drafts['2:5'] = {'text': 'channel'};
      first.outbox.add({
        'clientId': id,
        'roomId': 2,
        'channelId': 5,
        'status': 'sending',
        'body': {'clientId': id, 'channelId': 5, 'text': 'pending'},
      });
      await first.persist();
      final restored = ChatLocalState(api);
      await restored.restore();
      expect(restored.drafts['2:0']?['text'], 'direct');
      expect(restored.drafts['2:5']?['text'], 'channel');
      expect(restored.outbox.single['clientId'], id);
      expect(restored.outbox.single['status'], 'queued');
      api.generation++;
      api.session = {
        'token': token('session-b'),
        'user': {'id': 1},
      };
      final other = ChatLocalState(api);
      await other.restore();
      expect(other.drafts, isEmpty);
      expect(other.outbox, isEmpty);
      await expectLater(first.persist(), throwsA(isA<ApiError>()));
      api.dispose();
    },
  );

  test('restores first valid outbox row per client ID without sending', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = _OfflineApi();
    addTearDown(api.dispose);
    api.session = {
      'token':
          'test.${base64Url.encode(utf8.encode(jsonEncode({'sid': 'restore-order', 'uid': 1})))}.sig',
      'user': {'id': 1},
    };
    const id = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    const otherId = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    Json row(String clientId, String text, {int channel = 0}) => {
      'clientId': clientId,
      'roomId': 2,
      'channelId': channel,
      'status': 'queued',
      'body': {'clientId': clientId, 'text': text},
    };
    await api.storage.write(
      key: api.chatStateStorageKey!,
      value: jsonEncode({
        'drafts': <String, Json>{},
        'outbox': [
          row(id, 'invalid channel mismatch', channel: 1),
          row(otherId, 'first restored'),
          row(id, 'first valid'),
          row(id, 'later valid duplicate'),
        ],
      }),
    );

    final restored = ChatLocalState(api);
    await restored.restore();

    expect(restored.outbox.map((entry) => entry['clientId']), [otherId, id]);
    expect(restored.outbox.map((entry) => object(entry['body'])['text']), [
      'first restored',
      'first valid',
    ]);
    expect(api.requestCount, 0);
  });

  test(
    'shared outbox restores unresolved recipient and retries same client ID',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final api = _OfflineApi();
      api.session = {
        'token':
            'test.${base64Url.encode(utf8.encode(jsonEncode({'sid': 'offline-story', 'uid': 1})))}.sig',
        'user': {'id': 1},
      };
      final state = ChatLocalState.shared(api);
      expect(identical(state, ChatLocalState.shared(api)), isTrue);
      final id = ChatLocalState.clientId();
      await state.enqueue({
        'clientId': id,
        'recipient': 'friend',
        'channelId': 0,
        'body': {'text': 'story reply', 'clientId': id},
      });
      await state.drain(foreground: () => true);
      expect(state.outbox.single['status'], 'queued');
      expect(api.sentIds, isEmpty);
      final restored = ChatLocalState(api);
      await restored.restore();
      expect(restored.outbox.single['recipient'], 'friend');
      expect(restored.outbox.single['clientId'], id);
      api.online = true;
      await Future.wait([
        restored.drain(foreground: () => true),
        restored.drain(foreground: () => true),
      ]);
      expect(api.sentIds, [id]);
      expect(restored.outbox, isEmpty);
      api.dispose();
    },
  );
}

class _OfflineApi extends Api {
  bool online = false;
  int requestCount = 0;
  final sentIds = <String>[];
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    requestCount++;
    if (!online) throw const ApiError('offline');
    if (path == '/api/conversations/direct') return {'id': 2};
    if (path == '/api/conversations/2/messages') {
      sentIds.add(body!['clientId'] as String);
      return {'id': 99, 'conversationId': 2};
    }
    throw StateError('Unexpected request: $path');
  }
}
