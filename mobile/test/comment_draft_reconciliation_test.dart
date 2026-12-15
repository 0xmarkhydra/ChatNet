import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/data/feed_create_queue.dart';

const path = '/api/posts/42/comments';
const responseBody =
    '{"id":42,"comments":[{"id":88,"parentId":77,"content":"reply"}]}';

Api createApi(Dio dio, {bool replay = true}) {
  final api = Api(
    dio: dio,
    feedCreateIdempotency: true,
    feedCreatePersistence: true,
    feedCreateReplay: replay,
  );
  final claims = base64UrlEncode(
    utf8.encode(jsonEncode({'sid': 'comment-draft-test'})),
  );
  api.session = {
    'token': 'header.$claims.signature',
    'user': {'id': 7},
  };
  addTearDown(api.dispose);
  return api;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test(
    'initial send persists the editor key and settles before journal removal',
    () async {
      final dio = Dio();
      final api = createApi(dio);
      final payload = <String, dynamic>{'content': 'reply', 'parentId': 77};
      final draft = api.newFeedDraft(path, payload);
      payload['content'] = 'edited';
      var sends = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) async {
            sends++;
            expect(request.method, 'POST');
            expect(request.uri.path, path);
            expect(request.headers['Idempotency-Key'], draft.key);
            expect(jsonDecode(request.data as String), {
              'content': 'reply',
              'parentId': 77,
            });
            expect((await api.pendingFeedCreates()).single.key, draft.key);
            handler.resolve(
              Response<String>(
                requestOptions: request,
                statusCode: 201,
                data: responseBody,
              ),
            );
          },
        ),
      );
      await api.submitFeedDraft(
        draft,
        reconcile: (row, value) async {
          expect(row.key, draft.key);
          expect(row.confirmedId, 42);
          expect((await api.pendingFeedCreates()).single.confirmedId, 42);
          expect(value['comments'].single['parentId'], 77);
        },
      );
      expect(sends, 1);
      expect(await api.pendingFeedCreates(), isEmpty);
      expect(
        api.newFeedDraft(path, {'content': 'reply', 'parentId': 77}).key,
        isNot(draft.key),
      );
    },
  );

  test(
    'closing the editor preserves ACK; reopening uses GET and does not resend',
    () async {
      final dio = Dio();
      final api = createApi(dio);
      final draft = api.newFeedDraft(path, {
        'content': 'reply',
        'parentId': 77,
      });
      final methods = <String>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            methods.add(request.method);
            expect(
              request.uri.path,
              request.method == 'POST' ? path : '/api/posts/42',
            );
            handler.resolve(
              Response<String>(
                requestOptions: request,
                statusCode: request.method == 'POST' ? 201 : 200,
                data: responseBody,
              ),
            );
          },
        ),
      );
      await expectLater(
        api.submitFeedDraft(
          draft,
          reconcile: (_, _) async {
            throw StateError('editor disposed');
          },
        ),
        throwsStateError,
      );
      expect((await api.pendingFeedCreates()).single.confirmedId, 42);
      await expectLater(
        api.submitFeedDraft(
          draft,
          reconcile: (_, _) async => fail('duplicate initial send'),
        ),
        throwsA(isA<FeedQueueError>()),
      );
      expect(methods, ['POST']);
      await api.recoverFeedCreate(
        draft.key,
        reconcile: (row, value) async {
          expect(row.key, draft.key);
          expect(value['comments'].single['id'], 88);
        },
      );
      expect(methods, ['POST', 'GET']);
      expect(await api.pendingFeedCreates(), isEmpty);
    },
  );

  test(
    'a disabled replay flag still permits first send, not automatic replay',
    () async {
      final dio = Dio();
      final api = createApi(dio, replay: false);
      final draft = api.newFeedDraft(path, {'content': 'reply'});
      var sends = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            sends++;
            handler.resolve(
              Response<String>(
                requestOptions: request,
                statusCode: 503,
                data: '{"error":"unconfirmed"}',
              ),
            );
          },
        ),
      );
      await expectLater(
        api.submitFeedDraft(draft, reconcile: (_, _) async => fail('no ACK')),
        throwsA(isA<ApiError>()),
      );
      await expectLater(
        api.recoverFeedCreate(
          draft.key,
          reconcile: (_, _) async => fail('no replay'),
        ),
        throwsA(isA<ApiError>()),
      );
      expect(sends, 1);
      expect((await api.pendingFeedCreates()).single.key, draft.key);
    },
  );
}
