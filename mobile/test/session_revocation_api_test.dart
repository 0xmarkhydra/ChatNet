import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/auth_screen.dart';
import 'package:soco/demo.dart';
import 'package:soco/core/storage/session_credentials.dart';

Json _session(int id, String sid, {String version = 'initial'}) {
  final claims = base64Url.encode(utf8.encode(jsonEncode({'sid': sid})));
  return {
    'token': 'fixture.$claims.$version',
    'refreshToken': 'fixture-refresh-$sid-$version',
    'user': {'id': id},
  };
}

Dio _rest(
  FutureOr<({int status, Object body})> Function(RequestOptions) reply,
) => Dio()
  ..interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) async {
        final result = await reply(options);
        handler.resolve(
          Response<String>(
            requestOptions: options,
            statusCode: result.status,
            data: jsonEncode(result.body),
          ),
        );
      },
    ),
  );

http.StreamedResponse _stream(Stream<List<int>> data, {int status = 200}) =>
    http.StreamedResponse(data, status);

const _confirmed = 'event: session-revoked\ndata: {}\n\n';
const _key = SessionCredentialStore.credentialKey;

class _RevokingFixtureApi extends DemoApi {
  void revoke() {
    generation++;
    session = null;
    sessionRevocations.value++;
  }
}

class _UnavailableStorage implements FlutterSecureStorage {
  final calls = <Symbol>[];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls.add(invocation.memberName);
    if (invocation.memberName == #read) {
      return Future<String?>.error(StateError('Storage unavailable'));
    }
    return super.noSuchMethod(invocation);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test(
    'unavailable secure storage leaves startup signed out without deletion',
    () async {
      final storage = _UnavailableStorage();
      final api = Api(storage: storage);
      addTearDown(api.dispose);
      await api.restore();
      expect(api.session, isNull);
      expect(storage.calls, [#read]);
    },
  );

  test(
    'current complete frame fences and quarantines only original session',
    () async {
      const store = FlutterSecureStorage();
      final captures = <String>[];
      final frames =
          'event: session-revoked\ndata: {"extra":true}\n\n'
          'data: {"type":"fixture.updated"}\n\n'
          '$_confirmed$_confirmed';
      final bytes = utf8.encode(frames);
      final api = Api(
        storage: store,
        dio: _rest((request) {
          captures.add(request.path);
          return (status: 500, body: {});
        }),
        eventClientFactory: () => MockClient.streaming(
          (_, _) async => _stream(
            Stream.fromIterable([bytes.sublist(0, 15), bytes.sublist(15)]),
          ),
        ),
      );
      addTearDown(api.dispose);
      await api.authenticate(_session(1, 'A1'));
      const original = 'soco.chat.1.A1';
      const other = 'soco.chat.2.B';
      const newer = 'soco.chat.1.A2';
      await store.write(key: original, value: 'pending A1');
      await store.write(key: other, value: 'pending B');
      await store.write(key: newer, value: 'pending A2');

      final dispatched = await api
          .events()
          .map((_) => api.lastRealtimeEvent['type'])
          .toList();
      expect(dispatched, ['reconnect', 'fixture.updated']);
      expect(api.session, isNull);
      expect(api.sessionRevocations.value, 1);
      expect(captures, isEmpty);
      expect(await store.read(key: _key), isNull);
      expect(await store.read(key: original), 'pending A1');
      expect(await store.read(key: other), 'pending B');
      expect(await store.read(key: newer), 'pending A2');

      await store.write(key: _key, value: jsonEncode(_session(1, 'A1')));
      final restored = Api(storage: store);
      addTearDown(restored.dispose);
      await restored.restore();
      expect(restored.session, isNull);
      await expectLater(
        restored.authenticate(_session(1, 'A1')),
        throwsA(isA<ApiError>()),
      );
      await restored.authenticate(_session(2, 'B'));
      expect(restored.chatStateStorageKey, other);
      await restored.authenticate(_session(1, 'A2'));
      expect(restored.chatStateStorageKey, newer);
      expect(await store.read(key: original), 'pending A1');
    },
  );

  test(
    'offline sign-out clears only its local credential and chat state',
    () async {
      const store = FlutterSecureStorage();
      var calls = 0;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              calls++;
              handler.reject(
                DioException.connectionError(
                  requestOptions: request,
                  reason: 'offline fixture',
                ),
              );
            },
          ),
        );
      final api = Api(storage: store, dio: dio);
      addTearDown(api.dispose);
      await api.authenticate(_session(1, 'A1'));
      await store.write(key: 'soco.chat.1.A1', value: 'original');
      await store.write(key: 'soco.chat.2.B', value: 'other');
      await api.logout();
      expect(calls, 1);
      expect(api.session, isNull);
      expect(await store.read(key: _key), isNull);
      expect(await store.read(key: 'soco.chat.1.A1'), isNull);
      expect(await store.read(key: 'soco.chat.2.B'), 'other');
      final reopened = Api(storage: store, dio: dio);
      addTearDown(reopened.dispose);
      await reopened.restore();
      expect(reopened.session, isNull);
    },
  );

  test('failed sign-out cannot clear a replacement session', () async {
    const store = FlutterSecureStorage();
    final started = Completer<void>();
    final reply = Completer<({int status, Object body})>();
    final api = Api(
      storage: store,
      dio: _rest((request) async {
        started.complete();
        return reply.future;
      }),
    );
    addTearDown(api.dispose);
    await api.authenticate(_session(1, 'A1'));
    final logout = api.logout();
    await started.future.timeout(const Duration(seconds: 3));
    final replacement = _session(2, 'B');
    await api.authenticate(replacement);
    await store.write(key: 'soco.chat.2.B', value: 'replacement');
    reply.complete((status: 503, body: {'error': 'fixture unavailable'}));
    await logout;
    expect(api.session?['token'], replacement['token']);
    expect(
      jsonDecode((await store.read(key: _key))!)['token'],
      replacement['token'],
    );
    expect(await store.read(key: 'soco.chat.2.B'), 'replacement');
  });

  test(
    'delayed frame from previous generation cannot revoke replacement',
    () async {
      final response = StreamController<List<int>>();
      addTearDown(response.close);
      final connected = Completer<void>();
      final closed = Completer<void>();
      final api = Api(
        eventClientFactory: () =>
            MockClient.streaming((_, _) async => _stream(response.stream)),
      );
      addTearDown(api.dispose);
      await api.authenticate(_session(1, 'A1'));
      final subscription = api.events().listen(
        (_) => connected.complete(),
        onDone: closed.complete,
      );
      addTearDown(subscription.cancel);
      await connected.future.timeout(const Duration(seconds: 3));
      await api.authenticate(_session(2, 'B'));
      response.add(utf8.encode(_confirmed));
      await closed.future.timeout(const Duration(seconds: 3));
      expect(api.sessionRevocations.value, 0);
      expect(api.chatStateStorageKey, 'soco.chat.2.B');
    },
  );

  test(
    'inbox read refreshes once and repeats only after successful rotation',
    () async {
      final initial = _session(1, 'inbox');
      final rotated = _session(1, 'inbox', version: 'rotated');
      final calls = <(String, String)>[];
      var reads = 0;
      final api = Api(
        dio: _rest((options) {
          calls.add((options.method, options.uri.path));
          if (options.uri.path.endsWith('/auth/refresh')) {
            expect(options.method, 'POST');
            return (status: 200, body: rotated);
          }
          expect(options.uri.path.endsWith('/conversations'), isTrue);
          expect(options.uri.queryParameters['limit'], '25');
          reads++;
          if (reads == 1) {
            expect(
              options.headers['Authorization'],
              'Bearer ${initial['token']}',
            );
            return (status: 401, body: {'error': 'fixture expired'});
          }
          expect(
            options.headers['Authorization'],
            'Bearer ${rotated['token']}',
          );
          return (
            status: 200,
            body: [
              {'id': 2, 'name': 'Fixture room'},
            ],
          );
        }),
      );
      addTearDown(api.dispose);
      await api.authenticate(initial);
      final result = await api.request('GET', '/api/conversations?limit=25');
      expect(result, [
        {'id': 2, 'name': 'Fixture room'},
      ]);
      expect(calls.map((c) => c.$1), ['GET', 'POST', 'GET']);
      expect(api.session?['token'], rotated['token']);
      expect(api.sessionRevocations.value, 0);
    },
  );

  test(
    'failed refresh does not repeat the inbox read or replace session',
    () async {
      final initial = _session(1, 'inbox');
      final calls = <String>[];
      final api = Api(
        dio: _rest((options) {
          calls.add(options.method);
          return options.uri.path.endsWith('/auth/refresh')
              ? (status: 503, body: {'error': 'fixture unavailable'})
              : (status: 401, body: {'error': 'fixture expired'});
        }),
      );
      addTearDown(api.dispose);
      await api.authenticate(initial);
      await expectLater(
        api.request('GET', '/api/conversations?limit=25'),
        throwsA(isA<ApiError>()),
      );
      expect(calls, ['GET', 'POST']);
      expect(api.session?['token'], initial['token']);
      expect(api.sessionRevocations.value, 0);
    },
  );
  test('verified refresh 401 is terminal; service failure is not', () async {
    var status = 503;
    final api = Api(
      dio: _rest((options) {
        expect(options.uri.pathSegments.last, 'refresh');
        return (status: status, body: {'error': 'fixture'});
      }),
    );
    addTearDown(api.dispose);
    await api.authenticate(_session(1, 'A1'));
    await expectLater(api.refreshToken(), throwsA(isA<ApiError>()));
    expect(api.chatStateStorageKey, 'soco.chat.1.A1');
    expect(api.sessionRevocations.value, 0);
    status = 401;
    await expectLater(api.refreshToken(), throwsA(isA<ApiError>()));
    expect(api.session, isNull);
    expect(api.sessionRevocations.value, 1);
  });

  test(
    'SSE 401 refreshes once then reconnects with rotated access token',
    () async {
      final raw = _session(1, 'A1');
      final rotated = _session(1, 'A1', version: 'rotated');
      final tokens = <String?>[];
      var refreshCalls = 0;
      final api = Api(
        dio: _rest((options) {
          expect(options.uri.pathSegments.last, 'refresh');
          refreshCalls++;
          return (status: 200, body: rotated);
        }),
        eventClientFactory: () => MockClient.streaming((request, _) async {
          tokens.add(request.headers['authorization']);
          if (tokens.length == 1) {
            return _stream(const Stream.empty(), status: 401);
          }
          return _stream(Stream.value(utf8.encode(_confirmed)));
        }),
      );
      addTearDown(api.dispose);
      await api.authenticate(raw);
      expect(await api.events().toList().timeout(const Duration(seconds: 3)), [
        null,
      ]);
      expect(refreshCalls, 1);
      expect(tokens, ['Bearer ${raw['token']}', 'Bearer ${rotated['token']}']);
      expect(api.sessionRevocations.value, 1);
    },
  );

  testWidgets('confirmed revocation mounts sign-in and one localized notice', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'auth.locale': 'en'});
    final api = _RevokingFixtureApi();
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pump();
    expect(find.byType(AuthScreen), findsNothing);
    api.revoke();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AuthScreen), findsOneWidget);
    expect(
      find.text('Your session ended. Please sign in again.'),
      findsOneWidget,
    );
  });

  test(
    'a refresh response for another scope does not replace current credentials',
    () async {
      const store = FlutterSecureStorage();
      final api = Api(
        storage: store,
        dio: _rest((_) => (status: 200, body: _session(2, 'B'))),
      );
      addTearDown(api.dispose);
      final initial = _session(1, 'A1');
      await api.authenticate(initial);
      await expectLater(api.refreshToken(), throwsFormatException);
      expect(api.chatStateStorageKey, 'soco.chat.1.A1');
      expect(api.sessionRevocations.value, 0);
      expect(await store.read(key: _key), jsonEncode(initial));
    },
  );

  test(
    'late refresh from A1 cannot overwrite A2 after an intervening B',
    () async {
      const store = FlutterSecureStorage();
      final requesting = Completer<void>();
      final delayed = Completer<({int status, Object body})>();
      final api = Api(
        storage: store,
        dio: _rest((_) {
          requesting.complete();
          return delayed.future;
        }),
      );
      addTearDown(api.dispose);
      await api.authenticate(_session(1, 'A1'));
      final stale = api.refreshToken();
      final rejected = expectLater(stale, throwsA(isA<ApiError>()));
      await requesting.future;
      await api.authenticate(_session(2, 'B'));
      final a2 = _session(1, 'A2');
      await api.authenticate(a2);
      delayed.complete((status: 200, body: _session(1, 'A1', version: 'late')));
      await rejected;
      expect(await store.read(key: _key), jsonEncode(a2));
      expect(api.chatStateStorageKey, 'soco.chat.1.A2');
      expect(api.sessionRevocations.value, 0);
    },
  );
}
