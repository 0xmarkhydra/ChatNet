import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:soco/api.dart';
import 'package:soco/data/chat_local_state.dart';

class _MediaApi extends Api {
  final discarded = <String>[];

  /// What the device had saved when the discard request left.
  String? savedAtDiscard;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    expect('$method $path', 'POST /api/media/discard');
    savedAtDiscard = await storage.read(key: chatStateStorageKey!);
    discarded.addAll(List<String>.from(body!['storageRefs'] as List));
  }
}

void main() {
  test('concurrent drains send queued messages once and in order', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = _DelayedSendApi();
    addTearDown(api.dispose);
    final state = ChatLocalState(api);
    final first = ChatLocalState.clientId(), second = ChatLocalState.clientId();
    for (final (id, text) in [(first, 'first'), (second, 'second')]) {
      await state.enqueue({
        'clientId': id,
        'roomId': 2,
        'channelId': 0,
        'body': {'clientId': id, 'text': text},
      });
    }
    final draining = state.drain(foreground: () => true);
    await api.started.future;
    await state.drain(foreground: () => true);
    expect(api.bodies, [
      {'clientId': first, 'text': 'first'},
    ]);
    expect(state.outbox.first['status'], 'sending');
    api.release.complete();
    await draining;
    expect(api.bodies, [
      {'clientId': first, 'text': 'first'},
      {'clientId': second, 'text': 'second'},
    ]);
    expect(state.outbox, isEmpty);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  group('removed composer file', () {
    const file = {'storageRef': 'removed'};
    late _MediaApi api;
    late ChatLocalState state;
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      api = _MediaApi()
        ..session = {
          'token':
              'test.${base64Url.encode(utf8.encode(jsonEncode({'sid': 'removed-file', 'uid': 1})))}.sig',
          'user': {'id': 1},
        };
      state = ChatLocalState(api);
    });
    tearDown(() => api.dispose());

    test('is discarded only after the saved draft dropped it', () async {
      state.drafts['2:0'] = {
        'text': 'draft',
        'attachments': [
          file,
          {'storageRef': 'kept'},
        ],
      };
      await state.persist();
      state.drafts['2:0'] = {
        'text': 'draft',
        'attachments': [
          {'storageRef': 'kept'},
        ],
      };
      await state.discardRemovedMedia('removed');
      expect(api.discarded, ['removed']);
      expect(api.savedAtDiscard, contains('kept'));
      expect(api.savedAtDiscard, isNot(contains('removed"')));
    });

    test('stays while another draft uses it', () async {
      state.drafts['3:0'] = {
        'text': '',
        'attachments': [file],
      };
      await state.discardRemovedMedia('removed');
      expect(api.discarded, isEmpty);
    });

    for (final status in ['saving', 'queued', 'sending', 'failed']) {
      test('stays while a $status message uses it', () async {
        state.outbox.add({
          'clientId': 'a',
          'status': status,
          'body': {
            'attachments': [file],
          },
        });
        await state.discardRemovedMedia('removed');
        expect(api.discarded, isEmpty);
      });
    }

    test('stays when the draft cannot be saved', () async {
      api.session = {'token': 'unreadable'};
      await ChatLocalState(api).discardRemovedMedia('removed');
      expect(api.discarded, isEmpty);
    });

    test('stays after the account changed', () async {
      final done = state.discardRemovedMedia('removed');
      api.generation++;
      await done;
      expect(api.discarded, isEmpty);
    });
  });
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

  test(
    'lost acknowledgement resumes the same message after reconnect',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final api = _ReconnectApi();
      addTearDown(api.dispose);
      final state = ChatLocalState(api);
      final id = ChatLocalState.clientId();
      await state.enqueue({
        'clientId': id,
        'roomId': 2,
        'channelId': 5,
        'body': {'clientId': id, 'channelId': 5, 'text': 'pending'},
      });
      await state.drain(foreground: () => false);
      expect(api.attempts, isEmpty);
      await state.drain(foreground: () => true);
      expect(state.outbox.single['status'], 'queued');
      expect(api.messages.keys, [id]);

      final restored = ChatLocalState(api);
      await restored.restore();
      await Future.wait([
        restored.drain(foreground: () => true),
        restored.drain(foreground: () => true),
      ]);
      expect(api.attempts, [id, id]);
      expect(api.messages.length, 1);
      expect(restored.outbox, isEmpty);
      final reloaded = ChatLocalState(api);
      await reloaded.restore();
      expect(reloaded.outbox, isEmpty);
    },
  );

  test(
    'mismatched or incomplete acknowledgements keep the message queued',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final api = _ReconnectApi()..loseFirstAck = false;
      addTearDown(api.dispose);
      final state = ChatLocalState(api);
      final id = ChatLocalState.clientId();
      await state.enqueue({
        'clientId': id,
        'roomId': 2,
        'channelId': 5,
        'body': {'clientId': id, 'channelId': 5, 'text': 'pending'},
      });
      for (final receipt in [
        {'id': 9, 'conversationId': 2, 'channelId': 5},
        {'id': 9, 'clientId': id, 'channelId': 5},
        {'id': 9, 'clientId': 'other', 'conversationId': 2, 'channelId': 5},
        {'id': 9, 'clientId': id, 'conversationId': 3, 'channelId': 5},
        {'id': 9, 'clientId': id, 'conversationId': 2, 'channelId': 6},
        {'id': 0, 'clientId': id, 'conversationId': 2, 'channelId': 5},
      ]) {
        api.receipt = receipt;
        await state.drain(foreground: () => true);
        expect(state.outbox.single['status'], 'queued');
        expect(state.outbox.single['clientId'], id);
      }
      api.receipt = null;
      await state.drain(foreground: () => true);
      expect(state.outbox, isEmpty);
      expect(api.messages.length, 1);
    },
  );

  for (final status in [400, 403, 409, 408, 429, 500, 503]) {
    test('HTTP $status preserves the outgoing message for recovery', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final api = _ReconnectApi()
        ..loseFirstAck = false
        ..responseStatus = status;
      addTearDown(api.dispose);
      final state = ChatLocalState(api);
      final id = ChatLocalState.clientId();
      await state.enqueue({
        'clientId': id,
        'roomId': 2,
        'channelId': 5,
        'body': {'clientId': id, 'channelId': 5, 'text': 'pending'},
      });
      await state.drain(foreground: () => true);
      final permanent = status < 500 && status != 408 && status != 429;
      final row = state.outbox.single;
      expect(row['status'], permanent ? 'failed' : 'queued');
      expect(api.attempts, [id]);
      if (permanent) {
        await state.drain(foreground: () => true);
        expect(api.attempts, [id]);
        await state.retry(row);
      }
      api.responseStatus = null;
      await state.drain(foreground: () => true);
      expect(api.attempts, [id, id]);
      expect(state.outbox, isEmpty);
    });
  }

  test('a late send cannot acknowledge a different session', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = _DelayedSendApi();
    addTearDown(api.dispose);
    final state = ChatLocalState.shared(api);
    final events = <Json?>[];
    final subscription = state.changes.stream.listen(events.add);
    addTearDown(subscription.cancel);
    final id = ChatLocalState.clientId();
    await state.enqueue({
      'clientId': id,
      'roomId': 2,
      'channelId': 0,
      'body': {'clientId': id, 'text': 'private'},
    });
    final draining = state.drain(foreground: () => true);
    await api.started.future;
    api.generation++;
    api.session = {
      'token':
          'test.${base64Url.encode(utf8.encode(jsonEncode({'sid': 'other', 'uid': 2})))}.sig',
      'user': {'id': 2},
    };
    final other = ChatLocalState.shared(api);
    await other.restore();
    api.release.complete();
    await draining;
    await Future<void>.delayed(Duration.zero);
    expect(other.outbox, isEmpty);
    expect(other.drafts, isEmpty);
    expect(events.whereType<Json>(), isEmpty);
    expect(api.bodies, hasLength(1));
  });
  test(
    'unversioned local data survives restore and a failed read can retry',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final api = Api();
      addTearDown(api.dispose);
      api.session = {
        'token':
            'test.${base64Url.encode(utf8.encode(jsonEncode({'sid': 'upgrade', 'uid': 1})))}.sig',
        'user': {'id': 1},
      };
      final key = api.chatStateStorageKey!;
      await api.storage.write(key: key, value: '{interrupted');
      final state = ChatLocalState(api);
      await expectLater(state.restore(), throwsFormatException);
      expect(await api.storage.read(key: key), '{interrupted');

      const id = '0123456789abcdef0123456789abcdef';
      final saved = jsonEncode({
        'drafts': {
          '2:0': {'text': 'unsent draft'},
        },
        'outbox': [
          {
            'clientId': id,
            'roomId': 2,
            'channelId': 0,
            'status': 'sending',
            'futureField': true,
            'body': {'clientId': id, 'text': 'pending'},
          },
        ],
      });
      await api.storage.write(key: key, value: saved);
      await state.restore();
      expect(state.drafts['2:0']?['text'], 'unsent draft');
      expect(state.outbox.single['clientId'], id);
      expect(state.outbox.single['status'], 'queued');
      expect(state.outbox.single['futureField'], isTrue);
      expect(await api.storage.read(key: key), saved);
    },
  );
}

class _DelayedSendApi extends Api {
  _DelayedSendApi() {
    session = {
      'token':
          'test.${base64Url.encode(utf8.encode(jsonEncode({'sid': 'delayed-send', 'uid': 1})))}.sig',
      'user': {'id': 1},
    };
  }

  final started = Completer<void>(), release = Completer<void>();
  final bodies = <Json>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    expect('$method $path', 'POST /api/conversations/2/messages');
    bodies.add({...body!});
    if (bodies.length == 1) {
      started.complete();
      await release.future;
    }
    return {
      'id': bodies.length,
      'conversationId': 2,
      'clientId': body['clientId'],
    };
  }
}

class _OfflineApi extends Api {
  bool online = false;
  final sentIds = <String>[];
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (!online) throw const ApiError('offline');
    if (path == '/api/conversations/direct') return {'id': 2};
    if (path == '/api/conversations/2/messages') {
      sentIds.add(body!['clientId'] as String);
      return {'id': 99, 'conversationId': 2, 'clientId': body['clientId']};
    }
    throw StateError('Unexpected request: $path');
  }
}

class _ReconnectApi extends Api {
  _ReconnectApi() {
    session = {
      'token':
          'test.${base64Url.encode(utf8.encode(jsonEncode({'sid': 'reconnect', 'uid': 1})))}.sig',
      'user': {'id': 1},
    };
  }

  bool loseFirstAck = true;
  int? responseStatus;
  Json? receipt;
  final attempts = <String>[];
  final messages = <String, Json>{};

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method != 'POST' || path != '/api/conversations/2/messages') {
      throw StateError('Unexpected request: $method $path');
    }
    final id = body!['clientId'] as String;
    attempts.add(id);
    if (responseStatus != null) {
      throw ApiError('Synthetic send failure', responseStatus);
    }
    final message = messages.putIfAbsent(
      id,
      () => {'id': 9, 'clientId': id, 'conversationId': 2, 'channelId': 5},
    );
    if (loseFirstAck) {
      loseFirstAck = false;
      throw const ApiError('Connection lost after server commit');
    }
    return receipt ?? message;
  }
}
