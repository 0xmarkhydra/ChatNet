import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';

const paths = ['/api/posts', '/api/posts/42/comments', '/api/stories'];

String? keyOf(RequestOptions request) =>
    request.headers['Idempotency-Key'] as String?;

Response<String> answer(
  RequestOptions request,
  int status, {
  String body = '{"id":42}',
  Headers? headers,
}) => Response<String>(
  requestOptions: request,
  statusCode: status,
  data: body,
  headers: headers,
);

Json account(int id, [String token = 'test-token']) => {
  'token': token,
  'user': {'id': id},
};

Api setup(Dio dio, {bool idempotency = true, bool replay = true}) =>
    Api(dio: dio, feedCreateIdempotency: idempotency, feedCreateReplay: replay)
      ..session = account(7);

class RefreshApi extends Api {
  RefreshApi(Dio dio)
    : super(dio: dio, feedCreateIdempotency: true, feedCreateReplay: true);
  int refreshes = 0;

  @override
  Future<void> refreshToken() async {
    refreshes++;
    session = account(7, 'refreshed-token');
  }
}

void main() {
  for (final path in paths) {
    test('same-key replay after lost acknowledgement: $path', () async {
      final dio = Dio();
      final api = setup(dio);
      final requests = <RequestOptions>[];
      final committed = <String>{};
      final payload = <String, dynamic>{
        'content': 'draft',
        'attachments': [
          {'url': 'original'},
        ],
      };
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            requests.add(request);
            final key = keyOf(request)!;
            if (committed.add(key)) {
              payload['content'] = 'edited after first send';
              (payload['attachments'] as List).clear();
              handler.resolve(
                answer(request, 503, body: '{"error":"unconfirmed"}'),
              );
            } else {
              handler.resolve(answer(request, 201));
            }
          },
        ),
      );
      expect(await api.request('POST', path, payload), {'id': 42});
      expect(requests.length, 2);
      expect(committed.length, 1);
      expect(
        keyOf(requests.first),
        matches(RegExp(r'^[A-Za-z0-9_-]{22,100}$')),
      );
      expect(keyOf(requests.last), keyOf(requests.first));
      expect(requests.last.data, requests.first.data);
      expect(
        requests.first.data,
        '{"content":"draft","attachments":[{"url":"original"}]}',
      );
    });
  }

  test('independent identical submissions have separate keys', () async {
    final dio = Dio();
    final keys = <String?>[];
    final api = setup(dio);
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          keys.add(keyOf(request));
          handler.resolve(answer(request, 201));
        },
      ),
    );
    await api.request('POST', '/api/posts', {'content': 'same'});
    await api.request('POST', '/api/posts', {'content': 'same'});
    expect(keys, hasLength(2));
    expect(keys.first, isNotNull);
    expect(keys.last, isNot(keys.first));
  });

  for (final status in [400, 403, 409, 410, 429, 500]) {
    test('does not replay HTTP $status', () async {
      final dio = Dio();
      final api = setup(dio);
      var calls = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            calls++;
            handler.resolve(answer(request, status));
          },
        ),
      );
      await expectLater(
        api.request('POST', '/api/posts', {'content': 'draft'}),
        throwsA(isA<ApiError>().having((e) => e.status, 'status', status)),
      );
      expect(calls, 1);
    });
  }

  test(
    'only Feed create routes can acquire keys; default flags preserve legacy',
    () async {
      final dio = Dio();
      final requests = <RequestOptions>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            requests.add(request);
            handler.resolve(answer(request, 201));
          },
        ),
      );
      final legacy = setup(dio, idempotency: false);
      await legacy.request('POST', '/api/posts', {'content': 'draft'});
      final optedIn = setup(dio);
      await optedIn.request('POST', '/api/posts/42/like', {'emoji': 'x'});
      await optedIn.request('PATCH', '/api/posts/42', {'content': 'edit'});
      await optedIn.request('POST', '/api/media/presign', {'scope': 'story'});
      expect(requests.map(keyOf), everyElement(isNull));
    },
  );

  test(
    'never resends when replay flag is disabled or Retry-After is set',
    () async {
      for (final retryAfter in [false, true]) {
        final dio = Dio();
        final api = setup(dio, replay: retryAfter);
        var calls = 0;
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              calls++;
              handler.resolve(
                answer(
                  request,
                  503,
                  headers: retryAfter
                      ? Headers.fromMap({
                          'retry-after': ['30'],
                        })
                      : null,
                ),
              );
            },
          ),
        );
        await expectLater(
          api.request('POST', '/api/stories', {'text': 'draft'}),
          throwsA(isA<ApiError>().having((e) => e.status, 'status', 503)),
        );
        expect(calls, 1);
      }
    },
  );

  test('a rejected replay preserves the original ambiguous result', () async {
    final dio = Dio();
    final api = setup(dio);
    var calls = 0;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          calls++;
          handler.resolve(
            answer(
              request,
              calls == 1 ? 503 : 409,
              body: calls == 1
                  ? '{"error":"unconfirmed"}'
                  : '{"error":"conflict"}',
            ),
          );
        },
      ),
    );
    await expectLater(
      api.request('POST', '/api/posts', {'content': 'draft'}),
      throwsA(
        isA<ApiError>()
            .having((e) => e.status, 'status', 503)
            .having((e) => e.message, 'message', 'unconfirmed'),
      ),
    );
    expect(calls, 2);
  });

  test('receive timeout reuses the same body and key exactly once', () async {
    final dio = Dio();
    final api = setup(dio);
    final requests = <RequestOptions>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests.add(request);
          if (requests.length == 1) {
            handler.reject(
              DioException(
                requestOptions: request,
                type: DioExceptionType.receiveTimeout,
              ),
            );
          } else {
            handler.resolve(answer(request, 201));
          }
        },
      ),
    );
    expect(await api.request('POST', '/api/stories', {'text': 'draft'}), {
      'id': 42,
    });
    expect(requests, hasLength(2));
    expect(keyOf(requests.first), keyOf(requests.last));
    expect(requests.first.data, requests.last.data);
  });

  test(
    'session generation change rejects stale responses and prevents replay',
    () async {
      for (final status in [201, 503]) {
        final dio = Dio();
        final api = setup(dio);
        var calls = 0;
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              calls++;
              // Even switching away and back to the same account invalidates a visit.
              api.generation++;
              handler.resolve(answer(request, status));
            },
          ),
        );
        await expectLater(
          api.request('POST', '/api/posts', {'content': 'draft'}),
          throwsA(
            isA<ApiError>().having(
              (e) => e.message,
              'message',
              'Phiên đã thay đổi.',
            ),
          ),
        );
        expect(calls, 1);
      }
    },
  );

  test(
    'refresh on 401 preserves the original intent and updates authorization',
    () async {
      final dio = Dio();
      final api = RefreshApi(dio)..session = account(7);
      final requests = <RequestOptions>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            requests.add(request);
            handler.resolve(answer(request, requests.length == 1 ? 401 : 201));
          },
        ),
      );
      expect(await api.request('POST', '/api/posts', {'content': 'draft'}), {
        'id': 42,
      });
      expect(api.refreshes, 1);
      expect(requests, hasLength(2));
      expect(keyOf(requests.first), keyOf(requests.last));
      expect(requests.first.data, requests.last.data);
      expect(requests.last.headers['Authorization'], 'Bearer refreshed-token');
    },
  );
}
