import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:soco/api.dart';
import 'package:soco/data/chat_local_state.dart';

const _credentials = 'soco.session';
const _fixtureRefresh = '0123456789012345678901234567890123456789012';
const _sid = 'abd8e8e7-b2b1-4516-a58a-bea490168d84';

Json _fixtureSession(
  int id, {
  int? claimUid,
  String? sid,
  String refreshToken = _fixtureRefresh,
}) {
  final claims = base64Url.encode(
    utf8.encode(jsonEncode({'uid': claimUid ?? id, 'sub': '$id', 'sid': ?sid})),
  );
  return {
    'token': 'fixture-header.$claims.fixture-signature',
    'refreshToken': refreshToken,
    'user': {'id': id},
  };
}

Dio _rest(
  FutureOr<({int status, Object body})> Function(RequestOptions) reply,
) => Dio()
  ..interceptors.add(
    InterceptorsWrapper(
      onRequest: (request, handler) async {
        final result = await reply(request);
        handler.resolve(
          Response<String>(
            requestOptions: request,
            statusCode: result.status,
            data: jsonEncode(result.body),
          ),
        );
      },
    ),
  );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'online restore binds legacy credentials before callers use scoped data',
    () async {
      const storage = FlutterSecureStorage();
      final initial = _fixtureSession(1);
      final renewed = _fixtureSession(1, sid: _sid);
      const otherKey = 'soco.chat.1.prior-scope';
      FlutterSecureStorage.setMockInitialValues({
        _credentials: jsonEncode(initial),
        otherKey: 'quarantined data',
      });
      final paths = <String>[];
      final api = Api(
        storage: storage,
        dio: _rest((request) {
          paths.add(request.uri.path);
          return (status: 200, body: renewed);
        }),
      );
      addTearDown(api.dispose);

      await api.restore().timeout(const Duration(seconds: 5));
      expect(paths, ['/api/auth/refresh']);
      expect(api.session, renewed);
      expect(ChatLocalState.shared(api).key, 'soco.chat.1.$_sid');
      expect(await storage.read(key: _credentials), jsonEncode(renewed));
      expect(await storage.read(key: otherKey), 'quarantined data');
      expect(await storage.read(key: 'soco.chat.1.$_sid'), isNull);
    },
  );

  test(
    'timed out startup leaves legacy data unbound and ignores the late reply',
    () async {
      const storage = FlutterSecureStorage();
      final initial = _fixtureSession(1);
      final renewed = _fixtureSession(1, sid: _sid);
      FlutterSecureStorage.setMockInitialValues({
        _credentials: jsonEncode(initial),
      });
      final lateReply = Completer<({int status, Object body})>();
      final requests = <String>[];
      final api = Api(
        storage: storage,
        dio: _rest((request) {
          requests.add(request.uri.path);
          return lateReply.future;
        }),
      );
      addTearDown(api.dispose);
      addTearDown(() {
        if (!lateReply.isCompleted) lateReply.complete((status: 503, body: {}));
      });

      await api.restore().timeout(const Duration(seconds: 5));
      expect(requests, ['/api/auth/refresh']);
      expect(api.session, initial);
      expect(api.sessionRevocations.value, 0);
      final unbound = ChatLocalState.shared(api);
      expect(unbound.key, isNull);
      await expectLater(unbound.persist(), throwsA(isA<ApiError>()));

      lateReply.complete((status: 200, body: renewed));
      await Future<void>.delayed(Duration.zero);
      expect(api.session, initial);
      expect(await storage.read(key: _credentials), jsonEncode(initial));
      expect(await storage.read(key: 'soco.chat.1.$_sid'), isNull);
    },
  );

  test(
    'legacy SSE 401 renews once and honors confirmed revoke on new scope',
    () async {
      const storage = FlutterSecureStorage();
      final initial = _fixtureSession(1);
      final renewed = _fixtureSession(1, sid: _sid);
      const otherScopeKey = 'soco.chat.1.other-session';
      const renewedScopeKey = 'soco.chat.1.$_sid';
      FlutterSecureStorage.setMockInitialValues({
        _credentials: jsonEncode(initial),
        otherScopeKey: 'unrelated opaque fixture',
      });
      final paths = <String>[];
      final tokens = <String?>[];
      var restoring = true;
      late final Api api;
      api = Api(
        storage: storage,
        dio: _rest((request) {
          if (restoring) return (status: 503, body: {'error': 'offline'});
          paths.add(request.uri.path);
          expect(jsonDecode(request.data as String), {
            'refreshToken': _fixtureRefresh,
          });
          return (status: 200, body: renewed);
        }),
        eventClientFactory: () => MockClient.streaming((request, _) async {
          expect(request.url.path, '/api/events');
          tokens.add(request.headers['authorization']);
          if (tokens.length == 1) {
            return http.StreamedResponse(const Stream.empty(), 401);
          }
          expect(tokens, hasLength(2));
          expect(api.chatStateStorageKey, renewedScopeKey);
          expect(await storage.read(key: _credentials), jsonEncode(renewed));
          expect(await storage.read(key: renewedScopeKey), isNull);
          return http.StreamedResponse(
            Stream.value(utf8.encode('event: session-revoked\ndata: {}\n\n')),
            200,
          );
        }),
      );
      addTearDown(api.dispose);
      await api.restore();
      restoring = false;
      expect(api.session, initial);
      expect(api.chatStateStorageKey, isNull);

      expect(await api.events().toList().timeout(const Duration(seconds: 5)), [
        null,
      ]);
      expect(tokens, [
        'Bearer ${initial['token']}',
        'Bearer ${renewed['token']}',
      ]);
      expect(paths, ['/api/auth/refresh']);
      expect(api.session, isNull);
      expect(api.sessionRevocations.value, 1);
      expect(await storage.read(key: _credentials), isNull);
      expect(await storage.read(key: renewedScopeKey), isNull);
      expect(
        await storage.read(key: otherScopeKey),
        'unrelated opaque fixture',
      );
    },
  );

  for (final (label, response) in [
    ('other account', _fixtureSession(2, sid: _sid)),
    (
      'changed refresh credential',
      _fixtureSession(
        1,
        sid: _sid,
        refreshToken: '1123456789012345678901234567890123456789012',
      ),
    ),
    ('mismatched token account', _fixtureSession(1, claimUid: 2, sid: _sid)),
    ('missing scope', _fixtureSession(1)),
    ('invalid scope', _fixtureSession(1, sid: 'not-a-uuid')),
  ]) {
    test(
      'legacy refresh rejects $label before persisting or retrying',
      () async {
        const storage = FlutterSecureStorage();
        final initial = _fixtureSession(1);
        FlutterSecureStorage.setMockInitialValues({
          _credentials: jsonEncode(initial),
        });
        final requests = <String>[];
        var restoring = true;
        final api = Api(
          storage: storage,
          dio: _rest((request) {
            if (restoring) return (status: 503, body: {'error': 'offline'});
            requests.add(request.uri.path);
            return request.uri.path == '/api/auth/refresh'
                ? (status: 200, body: response)
                : (status: 401, body: {'error': 'fixture requires refresh'});
          }),
        );
        addTearDown(api.dispose);
        await api.restore();
        restoring = false;

        await expectLater(
          api.request('GET', '/api/preferences'),
          throwsFormatException,
        );
        expect(requests, ['/api/preferences', '/api/auth/refresh']);
        expect(api.session, initial);
        expect(api.chatStateStorageKey, isNull);
        expect(api.sessionRevocations.value, 0);
        expect(await storage.read(key: _credentials), jsonEncode(initial));
      },
    );
  }
}
