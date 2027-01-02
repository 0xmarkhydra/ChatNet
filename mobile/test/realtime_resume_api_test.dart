import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:soco/api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reconnects after the applied frame and delivers resync', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final requests = <Uri>[];
    final api = Api(
      eventClientFactory: () => MockClient.streaming((request, _) async {
        requests.add(request.url);
        final frame = requests.length == 1
            ? 'id: 123-1\nevent: update\ndata: {"type":"friend.updated"}\n\n'
            : 'id: 124-0\nevent: resync\ndata: {"scope":"all"}\n\n';
        return http.StreamedResponse(Stream.value(utf8.encode(frame)), 200);
      }),
    );
    addTearDown(api.dispose);
    final claims = base64Url.encode(utf8.encode('{"sid":"fixture"}'));
    await api.authenticate({
      'token': 'fixture.$claims.token',
      'refreshToken': 'fixture-refresh',
      'user': {'id': 1},
    });
    final events = await api
        .events()
        .map((_) => api.lastRealtimeEvent)
        .take(4)
        .toList();
    expect(events.map((event) => event['type']), [
      'reconnect',
      'friend.updated',
      'reconnect',
      'reconnect',
    ]);
    expect(events.last['scope'], 'all');
    expect(requests.first.queryParameters, isEmpty);
    expect(requests.last.queryParameters['after'], '123-1');
  });
  test('resumes after the update following an explicit resync', () async {
    final requests = <Uri>[];
    final api = Api(
      client: MockClient((_) async => fail('Unexpected fixture HTTP request')),
      eventClientFactory: () => MockClient.streaming((request, _) async {
        requests.add(request.url);
        final frame = switch (requests.length) {
          1 => 'id: 123-1\nevent: update\ndata: {"type":"friend.updated"}\n\n',
          2 =>
            'id: 124-0\nevent: resync\ndata: {"scope":"all"}\n\n'
                'id: 125-0\nevent: update\ndata: {"type":"privacy.updated"}\n\n',
          3 => '',
          _ => throw StateError('Unexpected fixture reconnect'),
        };
        return http.StreamedResponse(Stream.value(utf8.encode(frame)), 200);
      }),
    );
    addTearDown(api.dispose);
    api.session = {
      'token': 'fixture-token',
      'user': {'id': 1},
    };
    final events = await api
        .events()
        .map((_) => api.lastRealtimeEvent)
        .take(6)
        .toList();
    expect(events.map((event) => event['type']), [
      'reconnect',
      'friend.updated',
      'reconnect',
      'reconnect',
      'privacy.updated',
      'reconnect',
    ]);
    expect(events[3]['scope'], 'all');
    expect(requests, hasLength(3));
    expect(requests.first.queryParameters, isEmpty);
    expect(requests[1].queryParameters['after'], '123-1');
    expect(requests[2].queryParameters['after'], '125-0');
  });

  const complete =
      'id: 123-1\nevent: update\ndata: {"type":"friend.updated"}\n\n';
  const cases = [
    (
      label: 'malformed completed update requests resync',
      tail: 'id: 124-0\nevent: update\ndata: {broken}\n\n',
      after: '0-0',
    ),
    (
      label: 'partial update retains the prior complete frame cursor',
      tail: 'id: 124-0\nevent: update\ndata: {"type":"friend.updated"}\n',
      after: '123-1',
    ),
    (
      label: 'partial resync retains the prior complete frame cursor',
      tail: 'id: 124-0\nevent: resync\ndata: {"scope":"all"}\n',
      after: '123-1',
    ),
  ];
  for (final fixture in cases) {
    test(fixture.label, () async {
      final requests = <Uri>[];
      final api = Api(
        client: MockClient(
          (_) async => fail('Unexpected fixture HTTP request'),
        ),
        eventClientFactory: () => MockClient.streaming((request, _) async {
          requests.add(request.url);
          final frame = requests.length == 1 ? complete + fixture.tail : '';
          return http.StreamedResponse(Stream.value(utf8.encode(frame)), 200);
        }),
      );
      addTearDown(api.dispose);
      api.session = {
        'token': 'fixture-token',
        'user': {'id': 1},
      };

      final received = await api
          .events()
          .map((_) => api.lastRealtimeEvent['type'])
          .take(3)
          .toList();
      expect(received, ['reconnect', 'friend.updated', 'reconnect']);
      expect(requests, hasLength(2));
      expect(requests.first.queryParameters, isEmpty);
      expect(requests.last.queryParameters['after'], fixture.after);
    });
  }
}
