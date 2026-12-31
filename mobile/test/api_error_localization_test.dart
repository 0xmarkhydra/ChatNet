import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/core/i18n/screen_messages.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/chat/presentation/new_chat_screen.dart';
import 'package:soco/localization.dart';
import 'package:soco/profile_screen.dart';
import 'package:soco/state/app_providers.dart';

class _FailingProfileApi extends DemoApi {
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (path == '/api/profile') {
      throw const ApiError('private server diagnostic', 503);
    }
    return super.request(method, path, body);
  }
}

Dio failingDio(DioExceptionType? type) {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (request, handler) {
        if (type != null) {
          handler.reject(DioException(requestOptions: request, type: type));
        } else {
          handler.resolve(
            Response<String>(
              requestOptions: request,
              statusCode: 503,
              data: '{"error":"private server diagnostic"}',
            ),
          );
        }
      },
    ),
  );
  return dio;
}

void main() {
  for (final locale in ['vi', 'en', 'zh', 'ja', 'ko']) {
    testWidgets('profile hides server diagnostics in $locale', (tester) async {
      final api = _FailingProfileApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [apiProvider.overrideWithValue(api)],
          child: UiTranslations(
            locale: locale,
            messages: const {},
            child: MaterialApp(
              home: Scaffold(
                body: ProfileScreen(
                  api: api,
                  onLogout: () async {},
                  onConnect: (_) {},
                  onLocaleChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(screenMessages[locale]!['api.server']!), findsOneWidget);
      expect(find.textContaining('private server diagnostic'), findsNothing);
    });
  }

  for (final (type, key) in [
    (DioExceptionType.connectionError, 'api.offline'),
    (DioExceptionType.connectionTimeout, 'api.timeout'),
    (DioExceptionType.sendTimeout, 'api.timeout'),
    (DioExceptionType.receiveTimeout, 'api.timeout'),
    (DioExceptionType.cancel, 'api.failed'),
    (null, 'api.server'),
  ]) {
    test('classifies $type without losing server diagnostics', () async {
      final api = Api(dio: failingDio(type));
      addTearDown(api.dispose);
      try {
        await api.request('GET', '/api/friends');
        fail('Expected an API error');
      } on ApiError catch (error) {
        expect(apiErrorKey(error), key);
        if (type == null) expect(error.message, 'private server diagnostic');
      }
    });

    for (final locale in ['vi', 'en', 'zh', 'ja', 'ko']) {
      testWidgets('new chat shows $key in $locale', (tester) async {
        final api = Api(dio: failingDio(type));
        addTearDown(api.dispose);
        await tester.pumpWidget(
          UiTranslations(
            locale: locale,
            messages: const {},
            child: MaterialApp(home: NewChatScreen(api: api)),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(screenMessages[locale]![key]!), findsOneWidget);
        expect(find.textContaining('private server diagnostic'), findsNothing);
      });
    }
  }

  test('maps status codes without displaying server text', () {
    expect(apiErrorKey(const ApiError('diagnostic', 401)), 'api.signIn');
    expect(apiErrorKey(const ApiError('diagnostic', 403)), 'api.denied');
    expect(apiErrorKey(const ApiError('diagnostic', 429)), 'api.rateLimited');
    expect(apiErrorKey(const ApiError('diagnostic', 400)), 'api.failed');
    expect(apiErrorKey(Exception('diagnostic')), 'api.failed');
  });
}
