import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:soco/api.dart';

class _EventClient extends http.BaseClient {
  _EventClient(this.wire, {required this.disconnect, this.status = 200});

  final String wire;
  final bool disconnect;
  final int status;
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
    return http.StreamedResponse(_frames(), status);
  }

  @override
  void close() => closed.complete();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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
  test(
    'refreshes after a rejected SSE handshake and reconnects with the new token',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      const oldToken = 'fixture-expired-token';
      const newToken = 'fixture-refreshed-token';
      const refreshToken = 'fixture-refresh-token';
      final refreshedSession = {
        'token': newToken,
        'refreshToken': 'fixture-rotated-refresh-token',
        'user': {'id': 1},
      };
      final refreshRequests = <RequestOptions>[];
      final refreshStarted = Completer<void>();
      final releaseRefresh = Completer<void>();
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) async {
              refreshRequests.add(request);
              if (!refreshStarted.isCompleted) refreshStarted.complete();
              await releaseRefresh.future;
              handler.resolve(
                Response<String>(
                  requestOptions: request,
                  statusCode: 200,
                  data: jsonEncode(refreshedSession),
                ),
              );
            },
          ),
        );
      final api = Api(
        dio: dio,
        client: MockClient((_) async {
          fail('A wire fixture must never issue a real HTTP request.');
        }),
      );
      api.session = {'token': oldToken, 'refreshToken': refreshToken};

      final rejected = _EventClient(
        'data: {"type":"ignored"}\n\n',
        disconnect: false,
        status: 401,
      );
      final accepted = _EventClient('', disconnect: false);
      var connections = 0;
      final received = <String>[];
      final sub = http.runWithClient(
        () => api
            .events()
            .take(1)
            .listen(
              (_) => received.add(api.lastRealtimeEvent['type'] as String),
            ),
        () => switch (++connections) {
          1 => rejected,
          2 => accepted,
          _ => throw StateError('unexpected retry in SSE fixture'),
        },
      );
      final done = sub.asFuture<void>();
      const deadline = Duration(seconds: 12);
      try {
        await refreshStarted.future.timeout(deadline);
        expect(rejected.requests.single.url.path, '/api/events');
        expect(
          rejected.requests.single.headers['Authorization'],
          'Bearer $oldToken',
        );
        expect(rejected.requests.single.headers['Accept'], 'text/event-stream');
        expect(refreshRequests.single.method, 'POST');
        expect(refreshRequests.single.uri.path, '/api/auth/refresh');
        expect(jsonDecode(refreshRequests.single.data as String), {
          'refreshToken': refreshToken,
        });
        expect(received, isEmpty);
        expect(accepted.requests, isEmpty);
        releaseRefresh.complete();

        await rejected.closed.future.timeout(deadline);
        await done.timeout(deadline);
        await accepted.closed.future.timeout(deadline);
        expect(connections, 2);
        expect(refreshRequests, hasLength(1));
        expect(accepted.requests.single.url.path, '/api/events');
        expect(
          accepted.requests.single.headers['Authorization'],
          'Bearer $newToken',
        );
        expect(accepted.requests.single.headers['Accept'], 'text/event-stream');
        expect(received, ['reconnect']);
        expect(api.session, refreshedSession);
      } finally {
        if (!releaseRefresh.isCompleted) releaseRefresh.complete();
        api.dispose();
        await sub.cancel().timeout(deadline);
      }
    },
  );

  for (final entry in (fixture['cases'] as List).cast<Map<String, dynamic>>()) {
    test('observes SSE wire case ${entry['id']}', () async {
      FlutterSecureStorage.setMockInitialValues({});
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
      final streamDone = Completer<void>();
      final received = <String>[];
      final sub = http.runWithClient(
        () => api.events().listen(
          (_) => received.add(api.lastRealtimeEvent['type'] as String),
          onDone: streamDone.complete,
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
        final revocations = observed['revoked'] as int;
        expect(api.sessionRevocations.value, revocations);
        expect(api.generation, revocations);
        expect(first.closed.isCompleted, isTrue);
        if (revocations != 0) {
          await streamDone.future.timeout(const Duration(seconds: 10));
          expect(api.session, isNull);
          expect(clients, hasLength(1));
        } else {
          expect(api.session, same(session));
        }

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
