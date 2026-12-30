import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/core/i18n/screen_messages.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/feed/presentation/events_screen.dart';
import 'package:soco/localization.dart';

class _EventsApi extends DemoApi {
  _EventsApi(this.failure);
  final ApiError failure;
  int reads = 0;

  @override
  bool get isDemo => false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (path == '/api/feed/events/42/rsvp') throw failure;
    if (path == '/api/feed/events') {
      reads++;
      return [
        {
          'id': 42,
          'title': 'Sovo Meetup',
          'startsAt': '2026-12-26T08:30:00Z',
          'goingCount': 3,
          'interestedCount': 1,
          'myRsvp': '',
        },
      ];
    }
    return super.request(method, path, body);
  }
}

void main() {
  _createEventTests();
  for (final (failure, key) in [
    (const ApiError('event already started', 409), 'events.rsvpStarted'),
    (const ApiError('event cancelled', 409), 'events.rsvpFailed'),
    (const ApiError('offline'), 'events.rsvpFailed'),
  ]) {
    for (final locale in ['vi', 'en', 'zh', 'ja', 'ko']) {
      testWidgets('"${failure.message}" is reported in $locale', (
        tester,
      ) async {
        final api = _EventsApi(failure);
        addTearDown(api.dispose);
        await tester.pumpWidget(
          UiTranslations(
            locale: locale,
            messages: const {},
            child: MaterialApp(home: SocialEventsScreen(api: api)),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('event-rsvp-42-going')));
        await tester.pumpAndSettle();
        expect(find.text(screenMessages[locale]![key]!), findsOneWidget);
        // The list is read again, so the optimistic count is undone.
        expect(api.reads, 2);
      });
    }
  }
}

class _EventApi extends Api {
  final writes = <({String path, Json body})>[];
  bool confirmPrivate = true;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path == '/api/feed/events') return <Json>[];
    if (method == 'GET' && path == '/api/v1/entities/friends') {
      return [
        {
          'id': 2,
          'username': 'friend',
          'displayName': 'Friend',
          'online': false,
          'status': 'accepted',
        },
      ];
    }
    if (method == 'POST') {
      writes.add((path: path, body: body!));
      return {
        'id': 1,
        ...body,
        'visibility': confirmPrivate ? body['visibility'] : 'public',
      };
    }
    throw StateError('Unexpected request: $method $path');
  }
}

void _createEventTests() {
  Future<void> open(WidgetTester tester, _EventApi api) async {
    await tester.pumpWidget(
      UiTranslations(
        locale: 'en',
        messages: const {},
        child: MaterialApp(home: SocialEventsScreen(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('events-create-btn')));
    await tester.pumpAndSettle();
  }

  Future<void> pickFuture(WidgetTester tester) async {
    await tester.tap(find.text('Choose date and time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  testWidgets('cancel and missing date do not create an event', (tester) async {
    final api = _EventApi();
    addTearDown(api.dispose);
    await open(tester, api);
    await tester.enterText(find.byType(TextField).first, 'Meetup');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a future date and time.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.writes, isEmpty);
  });

  testWidgets('private creation uses the private route and UTC time', (
    tester,
  ) async {
    final api = _EventApi();
    addTearDown(api.dispose);
    await open(tester, api);
    await tester.enterText(find.byType(TextField).first, 'Meetup');
    await pickFuture(tester);
    await tester.tap(find.text('Private · Invited only'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(find.text('Select at least one invitee.'), findsOneWidget);
    expect(api.writes, isEmpty);
    await tester.ensureVisible(find.text('Friend'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Friend'));
    await tester.ensureVisible(find.text('Create'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(api.writes.single.path, '/api/feed/events/private');
    expect(api.writes.single.body['inviteeIds'], [2]);
    final time = DateTime.parse(api.writes.single.body['startsAt'] as String);
    expect(time.isUtc, isTrue);
    expect(time.isAfter(DateTime.now()), isTrue);
  });
}
