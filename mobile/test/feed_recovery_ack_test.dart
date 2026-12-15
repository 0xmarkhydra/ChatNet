import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/data/feed_create_queue.dart';

const intentKey = 'intent_aaaaaaaaaaaaaaaaaaaa';
const draftBody = '{"content":"original"}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final scenario in [
    (
      path: '/api/posts',
      read: '/api/posts/42',
      response: '{"id":42,"content":"authoritative"}',
      readBody: '{"id":42,"content":"updated"}',
    ),
    (
      path: '/api/posts/42/comments',
      read: '/api/posts/42',
      response: '{"id":42,"comments":[{"id":77}]}',
      readBody: '{"id":42,"comments":[{"id":77},{"id":78}]}',
    ),
    (
      path: '/api/stories',
      read: '/api/stories',
      response: '{"id":42,"text":"original","background":"teal"}',
      readBody:
          '[{"id":41,"text":"other","background":"teal"},{"id":42,"text":"original","background":"teal"}]',
    ),
  ]) {
    test(
      'durable ACK recovery uses read-only transport: ${scenario.path}',
      () async {
        FlutterSecureStorage.setMockInitialValues({});
        final dio = Dio();
        final api = Api(
          dio: dio,
          feedCreateIdempotency: true,
          feedCreateReplay: true,
          feedCreatePersistence: true,
        );
        addTearDown(api.dispose);
        final claims = base64UrlEncode(
          utf8.encode(jsonEncode({'sid': 'ack-test'})),
        );
        api.session = {
          'token': 'header.$claims.signature',
          'user': {'id': 7},
        };
        final queue = FeedCreateQueue(
          scope: '${Api.baseUrl}:${api.chatStateStorageKey}',
          read: (key) => api.storage.read(key: key),
          write: (key, value) => api.storage.write(key: key, value: value),
          isCurrent: () => true,
        );
        await queue.enqueue(
          FeedCreateIntent(
            key: intentKey,
            path: scenario.path,
            body: draftBody,
            createdAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
        final requests = <RequestOptions>[];
        var missing = false;
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              requests.add(request);
              final post = request.method == 'POST';
              handler.resolve(
                Response<String>(
                  requestOptions: request,
                  statusCode: post
                      ? 201
                      : missing
                      ? 404
                      : 200,
                  data: post
                      ? scenario.response
                      : missing
                      ? '{"error":"missing"}'
                      : scenario.readBody,
                ),
              );
            },
          ),
        );
        await expectLater(
          api.recoverFeedCreate(
            intentKey,
            reconcile: (row, value) async {
              expect(row.confirmedId, 42);
              expect(value['id'], 42);
              expect((await api.pendingFeedCreates()).single.confirmedId, 42);
              throw StateError('local reconciliation failed');
            },
          ),
          throwsStateError,
        );
        expect(requests, hasLength(1));
        expect(requests.first.method, 'POST');
        expect(requests.first.uri.path, scenario.path);
        expect(requests.first.headers['Idempotency-Key'], intentKey);
        expect(requests.first.data, draftBody);

        missing = true;
        await expectLater(
          api.recoverFeedCreate(
            intentKey,
            reconcile: (_, _) async => fail('missing ACK must not be cleared'),
          ),
          throwsA(isA<ApiError>()),
        );
        expect((await api.pendingFeedCreates()).single.confirmedId, 42);
        missing = false;
        final result = await api.recoverFeedCreate(
          intentKey,
          reconcile: (row, value) async {
            expect(row.confirmedId, 42);
            expect(value['id'], 42);
          },
        );
        expect(result['id'], 42);
        expect(requests.map((r) => r.method), ['POST', 'GET', 'GET']);
        for (final request in requests.skip(1)) {
          expect(request.uri.path, scenario.read);
          expect(request.headers['Idempotency-Key'], isNull);
          expect(request.data, isNull);
        }
        expect(await api.pendingFeedCreates(), isEmpty);
      },
    );
  }
}
