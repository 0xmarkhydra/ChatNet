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
