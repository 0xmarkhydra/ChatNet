import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:soco/api.dart';

class _EventClient extends http.BaseClient {
  _EventClient(this.wire, {required this.disconnect});

  final String wire;
  final bool disconnect;
  final requests = <http.BaseRequest>[];
  final closed = Completer<void>();

  Stream<List<int>> _frames() async* {
    final bytes = utf8.encode(wire);
    final split = bytes.length ~/ 2;
    yield bytes.sublist(0, split);
    yield bytes.sublist(split);
    if (disconnect) throw const SocketException('fixture disconnect');
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    return http.StreamedResponse(_frames(), 200);
  }

  @override
  void close() => closed.complete();
}

void main() {
  final fixture =
      jsonDecode(File('../testdata/sse/phase1.json').readAsStringSync())
          as Map<String, dynamic>;

  test('closes the transport when the consumer cancels on connect', () async {
    final api = Api(
      client: MockClient((_) async {
        fail('A wire fixture must never issue a real HTTP request.');
      }),
    );
    addTearDown(api.dispose);
    api.session = {'token': 'fixture-token'};
    final client = _EventClient('data: {}\n\n', disconnect: false);
    await http.runWithClient(
      () => api.events().take(1).drain<void>(),
      () => client,
    );
    expect(client.requests, hasLength(1));
    expect(client.closed.isCompleted, isTrue);
  });
  for (final entry in (fixture['cases'] as List).cast<Map<String, dynamic>>()) {
    test('observes SSE wire case ${entry['id']}', () async {
      final api = Api(
        client: MockClient((_) async {
          fail('A wire fixture must never issue a real HTTP request.');
        }),
      );
      final session = <String, dynamic>{'token': 'fixture-token'};
      api.session = session;
      final clients = <_EventClient>[];
      final firstConnection = Completer<_EventClient>();
      final secondConnectionClosed = Completer<void>();
      final received = <String>[];
      final sub = http.runWithClient(
        () => api.events().listen(
          (_) => received.add(api.lastRealtimeEvent['type'] as String),
        ),
        () {
          final client = _EventClient(
            entry['wire'] as String,
            disconnect: entry['finish'] == 'disconnect',
          );
          clients.add(client);
          if (clients.length == 1) {
            firstConnection.complete(client);
          } else if (clients.length == 2) {
            unawaited(
              client.closed.future.then(secondConnectionClosed.complete),
            );
          }
          return client;
        },
      );
      try {
        final first = await firstConnection.future.timeout(
          const Duration(seconds: 10),
        );
        await first.closed.future.timeout(const Duration(seconds: 10));
        final observed = entry['observed']['flutter'] as Map<String, dynamic>;
        final request = first.requests.single;
        expect(request.method, 'GET');
        expect(request.url.path, '/api/events');
        expect(request.headers['Authorization'], 'Bearer fixture-token');
        expect(request.headers['Accept'], 'text/event-stream');
        expect(received, ['reconnect', ...observed['updateTypes'] as List]);
        expect(
          received.where((type) => type == 'session-revoked').length,
          observed['revoked'],
        );
        expect(api.session, same(session));
        expect(api.generation, 0);
        expect(first.closed.isCompleted, isTrue);

        if (entry['finish'] == 'disconnect') {
          expect(clients, hasLength(1));
          await secondConnectionClosed.future.timeout(
            const Duration(seconds: 10),
          );
          expect(clients, hasLength(2));
          expect(clients.last, isNot(same(first)));
          expect(clients.last.closed.isCompleted, isTrue);
          expect(received.where((type) => type == 'reconnect'), hasLength(2));
          expect(api.session, same(session));
        }
      } finally {
        api.dispose();
        await sub.cancel().timeout(const Duration(seconds: 10));
      }
    });
  }
}
