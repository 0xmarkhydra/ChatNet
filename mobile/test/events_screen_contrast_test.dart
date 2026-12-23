import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/feed/presentation/events_screen.dart';
import 'package:soco/localization.dart';
import 'package:soco/theme.dart';

class _EventsApi extends DemoApi {
  @override
  bool get isDemo => false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path == '/api/feed/events') {
      return [
        {
          'id': 42,
          'title': 'Sovo Meetup',
          'location': 'District 1',
          'description': 'Coffee and chat.',
          'startsAt': '2026-12-26T08:30:00Z',
          'endsAt': '2026-12-26T10:30:00Z',
          'goingCount': 3,
          'interestedCount': 1,
          'myRsvp': 'going',
        },
      ];
    }
    return super.request(method, path, body);
  }
}

double _contrastRatio(Color fg, Color bg) {
  final l1 = fg.computeLuminance();
  final l2 = bg.computeLuminance();
  final bright = math.max(l1, l2);
  final dark = math.min(l1, l2);
  return (bright + 0.05) / (dark + 0.05);
}

Widget _wrap({required String locale, required ThemeData theme}) =>
    UiTranslations(
      messages: uiSourceMessages,
      locale: locale,
      child: MaterialApp(
        theme: theme,
        locale: Locale(locale),
        supportedLocales: const [
          Locale('vi'),
          Locale('en'),
          Locale('zh'),
          Locale('ja'),
          Locale('ko'),
        ],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: SocialEventsScreen(api: _EventsApi()),
      ),
    );

void main() {
  for (final (name, sovo, theme) in [
    ('light', SovoColors.light, buildSocoTheme()),
    (
      'dark',
      SovoColors.dark,
      ThemeData.dark().copyWith(
        scaffoldBackgroundColor: SovoColors.dark.bg,
        extensions: const [SovoColors.dark],
      ),
    ),
  ]) {
    testWidgets('events screen text meets 4.5:1 contrast in $name mode', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(locale: 'vi', theme: theme));
      await tester.pumpAndSettle();

      expect(
        _contrastRatio(sovo.text, sovo.surface),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(sovo.text2, sovo.surface),
        greaterThanOrEqualTo(4.5),
      );
      expect(_contrastRatio(sovo.text2, sovo.bg), greaterThanOrEqualTo(4.5));
      expect(
        _contrastRatio(sovo.accent, sovo.surface),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(Colors.white, sovo.primary),
        greaterThanOrEqualTo(4.5),
      );

      final title = tester.widget<Text>(find.text('Sovo Meetup'));
      expect(title.style?.color, sovo.text);
      final desc = tester.widget<Text>(find.text('Coffee and chat.'));
      expect(desc.style?.color, sovo.text);
      final loc = tester.widget<Text>(find.text('District 1'));
      expect(loc.style?.color, sovo.text2);
      final time = tester.widget<Text>(
        find.byKey(const ValueKey('event-time-42')),
      );
      expect(time.style?.color, sovo.text2);
    });
  }

  for (final locale in ['vi', 'en', 'zh', 'ja', 'ko']) {
    testWidgets('events screen formats schedule in $locale locale', (
      tester,
    ) async {
      final theme = buildSocoTheme();
      await tester.pumpWidget(_wrap(locale: locale, theme: theme));
      await tester.pumpAndSettle();

      final timeFinder = find.byKey(const ValueKey('event-time-42'));
      expect(timeFinder, findsOneWidget);
      final actual = tester.widget<Text>(timeFinder).data;
      final ctx = tester.element(timeFinder);
      final start = DateTime.parse('2026-12-26T08:30:00Z').toLocal();
      final end = DateTime.parse('2026-12-26T10:30:00Z').toLocal();
      final loc = MaterialLocalizations.of(ctx);
      final use24h = MediaQuery.maybeAlwaysUse24HourFormatOf(ctx) ?? false;
      final expected =
          '${loc.formatMediumDate(start)} · '
          '${loc.formatTimeOfDay(TimeOfDay.fromDateTime(start), alwaysUse24HourFormat: use24h)} – '
          '${loc.formatTimeOfDay(TimeOfDay.fromDateTime(end), alwaysUse24HourFormat: use24h)}';
      expect(actual, expected);
    });
  }
}
