import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/core/i18n/screen_messages.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/feed/presentation/events_screen.dart';
import 'package:soco/features/feed/presentation/screens/event_detail_screen.dart';
import 'package:soco/language_picker.dart';
import 'package:soco/localization.dart';
import 'package:soco/presentation/chat_rich_media.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

class _EventApi extends DemoApi {
  _EventApi([this.changes = const {}, this.join = 'member']);
  final Json changes;
  final String join;
  String lastMessage = 'Meet at gate 2';
  int senderId = 77;
  bool offline = false;
  final calls = <String>[];

  @override
  bool get isDemo => false;

  Json get event => {
    'id': 42,
    'title': 'Sovo Photo Walk',
    'description': 'Along the river',
    'location': 'Bạch Đằng',
    'city': 'TP.HCM',
    'visibility': 'public',
    'status': 'scheduled',
    'startsAt': DateTime(2026, 12, 26, 16, 30).toUtc().toIso8601String(),
    'endsAt': DateTime(2026, 12, 26, 19, 30).toUtc().toIso8601String(),
    'goingCount': 42,
    'interestedCount': 18,
    'myRsvp': 'going',
    'conversationId': 2,
    'groupMemberCount': 40,
    ...changes,
  }..removeWhere((_, value) => value == null);

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (offline) throw const ApiError('offline');
    calls.add('$method $path ${body?['status'] ?? ''}'.trim());
    switch (path) {
      case '/api/feed/events/42':
        return event;
      case '/api/feed/events':
        return [event..remove('groupMemberCount')];
      case '/api/feed/events/42/rsvp':
        return null;
      case '/api/group-invites/event/42/join':
        return {'conversationId': 2, 'status': join};
      case '/api/conversations':
        return [
          {
            'id': 2,
            'type': 'group',
            'lastMessage': lastMessage,
            'lastMessageSenderId': senderId,
            'lastMessageSender': 'minhanh',
          },
        ];
    }
    return super.request(method, path, body);
  }
}

Future<List<Object?>> _show(
  WidgetTester tester,
  _EventApi api, {
  String locale = 'vi',
  ThemeData? theme,
  Size size = const Size(390, 844),
  double textScale = 1,
  bool list = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(api.dispose);
  final opened = <Object?>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [apiProvider.overrideWithValue(api)],
      child: UiTranslations(
        locale: locale,
        messages: const {},
        child: MaterialApp(
          theme: theme ?? buildSocoTheme(),
          locale: Locale(locale),
          supportedLocales: [Locale(locale)],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: list
              ? SocialEventsScreen(api: api)
              : EventDetailScreen(
                  api: api,
                  eventId: 42,
                  onOpenConversation: (room) => opened.add(room['id']),
                ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return opened;
}

Finder _k(String key) => find.byKey(ValueKey(key));

String _copy(String key, [String locale = 'vi']) =>
    screenMessages[locale]!['events.$key']!;

void main() {
  for (final (locale, day, hours) in [
    ('vi', 'Thứ Bảy, 26/12/2026', '16:30 đến 19:30'),
    ('en', 'Saturday, 12/26/2026', '4:30 PM to 7:30 PM'),
    ('zh', '2026/12/26星期六', '下午 4:30 至 下午 7:30'),
    ('ja', '2026/12/26(土曜日)', '16:30～19:30'),
    ('ko', '2026. 12. 26. (토요일)', '오후 4:30~오후 7:30'),
  ]) {
    testWidgets('shows the event in $locale', (tester) async {
      await _show(tester, _EventApi(), locale: locale);
      for (final text in [
        'Sovo Photo Walk',
        _copy('community', locale),
        day,
        hours,
        'TP.HCM',
        _copy('goingCount', locale).replaceAll('{n}', '42'),
        _copy('interestedCount', locale).replaceAll('{n}', '18'),
        _copy('groupChat', locale),
        _copy('groupCount', locale).replaceAll('{n}', '40'),
        'minhanh: Meet at gate 2',
        _copy('openChat', locale),
        'Along the river',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('fits 320 wide with 200% text, dark', (tester) async {
    await _show(
      tester,
      _EventApi({'title': 'A long event title ' * 8}),
      locale: 'en',
      theme: buildSocoDarkTheme(),
      size: const Size(320, 640),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a response is saved and a second press withdraws it', (
    tester,
  ) async {
    final api = _EventApi();
    await _show(tester, api);
    await tester.tap(_k('event-detail-interested'));
    await tester.pumpAndSettle();
    expect(find.text('41 người tham gia'), findsOneWidget);
    expect(find.text('19 người quan tâm'), findsOneWidget);
    await tester.tap(_k('event-detail-interested'));
    await tester.pumpAndSettle();
    expect(find.text('18 người quan tâm'), findsOneWidget);
    expect(api.calls.where((call) => call.contains('rsvp')), [
      'POST /api/feed/events/42/rsvp interested',
      'POST /api/feed/events/42/rsvp declined',
    ]);
  });

  testWidgets('a member opens the chat without joining', (tester) async {
    final api = _EventApi();
    final opened = await _show(tester, api);
    await tester.tap(_k('event-open-chat'));
    await tester.pumpAndSettle();
    expect(opened, [2]);
    expect(api.calls.where((call) => call.contains('join')), isEmpty);
  });

  testWidgets('someone who is going joins first', (tester) async {
    final opened = await _show(tester, _EventApi({'conversationId': null}));
    expect(_k('event-last-message'), findsNothing);
    await tester.tap(_k('event-open-chat'));
    await tester.pumpAndSettle();
    expect(opened, [2]);
  });

  testWidgets('a request that waits for approval opens nothing', (
    tester,
  ) async {
    final opened = await _show(
      tester,
      _EventApi({'conversationId': null}, 'pending'),
    );
    await tester.tap(_k('event-open-chat'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(find.text(_copy('joinPending')), findsOneWidget);
  });

  for (final (name, changes) in <(String, Json)>[
    ('without a group size', {'groupMemberCount': null}),
    ('for someone who is not going', {'conversationId': null, 'myRsvp': ''}),
  ]) {
    testWidgets('no chat button $name', (tester) async {
      await _show(tester, _EventApi(changes));
      expect(_k('event-open-chat'), findsNothing);
      expect(find.text(_copy('groupChat')), findsNothing);
    });
  }

  for (final (raw, vi, en) in [
    ('[Ảnh]', 'Ảnh', 'Photo'),
    ('[Video]', 'Video', 'Video'),
    ('[Âm thanh]', 'Tin nhắn thoại', 'Voice message'),
    ('[Tệp]', 'Tệp', 'File'),
    ('Contact card', 'Danh thiếp', 'Contact card'),
    ('Trip card', 'Lịch trình', 'Itinerary'),
    ('Location', 'Vị trí', 'Location'),
    ('Live location', 'Vị trí trực tiếp', 'Live location'),
    ('https://media1.giphy.com/media/a/giphy.gif', 'Sticker', 'Sticker'),
  ]) {
    for (final (locale, shown) in [('vi', vi), ('en', en)]) {
      testWidgets('latest message "$raw" in $locale', (tester) async {
        await _show(tester, _EventApi()..lastMessage = raw, locale: locale);
        expect(find.text('minhanh: $shown'), findsOneWidget);
      });
    }
  }

  testWidgets('no media label is left in Vietnamese', (tester) async {
    for (final locale in ['en', 'zh', 'ja', 'ko']) {
      for (final raw in ['[Ảnh]', '[Video]', '[Âm thanh]', '[Tệp]']) {
        await tester.pumpWidget(
          UiTranslations(
            key: ValueKey('$locale$raw'),
            locale: locale,
            messages: const {},
            child: Builder(
              builder: (context) => Text(
                roomMessagePreview(context, raw),
                textDirection: TextDirection.ltr,
              ),
            ),
          ),
        );
        final shown = tester.widget<Text>(find.byType(Text)).data;
        expect(shown, isNot(anyOf(raw, 'Ảnh', 'Tệp', 'Tin nhắn thoại')));
        expect(shown, isNot(contains('.')));
      }
    }
  });

  testWidgets('a recalled message leaves only the chat button', (tester) async {
    await _show(tester, _EventApi()..lastMessage = '');
    expect(_k('event-last-message'), findsNothing);
    expect(_k('event-open-chat'), findsOneWidget);
  });

  for (final (locale, me) in [
    ('vi', 'Bạn'),
    ('en', 'You'),
    ('zh', '你'),
    ('ja', 'あなた'),
    ('ko', '나'),
  ]) {
    testWidgets('my own latest message is marked in $locale', (tester) async {
      final api = _EventApi();
      api.senderId = (api.user['id'] as num).toInt();
      await _show(tester, api, locale: locale);
      expect(find.text('$me: Meet at gate 2'), findsOneWidget);
    });
  }

  testWidgets('every app language can show the date', (tester) async {
    for (final locale in languageCatalog.keys) {
      await _show(tester, _EventApi(), locale: locale);
      expect(tester.takeException(), isNull, reason: locale);
      expect(_k('event-time'), findsOneWidget, reason: locale);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a cancelled event offers no response', (tester) async {
    await _show(tester, _EventApi({'status': 'cancelled'}));
    expect(find.text(_copy('cancelled')), findsOneWidget);
    expect(_k('event-detail-going'), findsNothing);
  });

  testWidgets('a failed load can be retried', (tester) async {
    final api = _EventApi()..offline = true;
    await _show(tester, api);
    api.offline = false;
    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();
    expect(find.text('Sovo Photo Walk'), findsOneWidget);
  });

  testWidgets('the list opens the event and keeps the new response', (
    tester,
  ) async {
    await _show(tester, _EventApi(), list: true);
    await tester.tap(find.text('Sovo Photo Walk'));
    await tester.pumpAndSettle();
    expect(find.byType(EventDetailScreen), findsOneWidget);
    await tester.tap(_k('event-detail-interested'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    expect(find.text('41 tham gia · 19 quan tâm'), findsOneWidget);
  });
}
