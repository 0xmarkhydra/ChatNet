import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/core/i18n/screen_messages.dart';
import 'package:soco/core/theme/soco_tokens.dart';
import 'package:soco/core/widgets/sovo_card.dart';
import 'package:soco/core/theme/sovo_font.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/discover/presentation/travel_community_screen.dart';
import 'package:soco/features/feed/presentation/events_screen.dart';
import 'package:soco/features/travel/presentation/travel_expenses_screen.dart';
import 'package:soco/features/travel/presentation/travel_itinerary_screen.dart';
import 'package:soco/localization.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

const _trip = <String, dynamic>{
  'id': 'trip-1',
  'title': 'Tokyo',
  'destination': 'Tokyo',
  'startDate': '2026-01-10',
  'endDate': '2026-01-12',
};

class _Api extends DemoApi {
  _Api({this.amount = 5400, this.currency = 'JPY'});
  final int amount;
  final String currency;

  @override
  bool get isDemo => false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final route = path.split('?').first;
    if (route == '/api/feed/events') {
      return [
        {
          'id': 42,
          'title': 'Photo Walk',
          'startsAt': '2026-12-26T09:30:00Z',
          'goingCount': 42,
          'interestedCount': 18,
          'myRsvp': 'going',
        },
      ];
    }
    if (route.endsWith('/stages')) {
      return {
        'stages': [
          for (final (i, time) in ['09:15', '14:30', '20:48'].indexed)
            {'id': 's$i', 'day': '2026-01-10', 'note': '$time Stop'},
        ],
      };
    }
    if (route.endsWith('/journal')) return {'notes': <Json>[]};
    if (route.endsWith('/members')) {
      return [
        {'username': 'linhnguyen', 'accepted': true},
      ];
    }
    if (route == '/api/friends') {
      return [
        {'id': 2, 'username': 'linhnguyen', 'displayName': 'Linh Nguyễn'},
      ];
    }
    if (route.endsWith('/expenses')) {
      return {
        'items': [
          {
            'id': 'e1',
            'name': 'Ramen',
            'amountMinor': amount,
            'currency': currency,
            'paidBy': 2,
            'day': '2026-01-11',
            'splitMethod': 'equal',
            'version': 1,
            'participants': [
              {'userId': 1, 'amountMinor': amount ~/ 2},
              {'userId': 2, 'amountMinor': amount ~/ 2},
            ],
          },
        ],
        'budgets': <Json>[],
        'nextOffset': 0,
      };
    }
    if (route.endsWith('/balances')) {
      return {
        'currencies': [
          {
            'currency': currency,
            'transfers': [
              {'fromUserId': 1, 'toUserId': 2, 'amountMinor': amount ~/ 2},
            ],
          },
        ],
      };
    }
    if (route.endsWith('/settlements')) {
      return {'items': <Json>[], 'nextOffset': 0};
    }
    if (route.contains('/entries')) {
      return {'items': <Json>[], 'hasMore': false};
    }
    return const <Json>[];
  }
}

Future<void> _show(
  WidgetTester tester,
  String locale,
  double scale,
  Widget Function(Api api) screen, {
  _Api? api,
}) async {
  final client = api ?? _Api();
  tester.view.physicalSize = const Size(360, 1400);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(client.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [apiProvider.overrideWithValue(client)],
      child: UiTranslations(
        locale: locale,
        messages: const {},
        child: MaterialApp(
          theme: buildSocoTheme(),
          locale: Locale(locale),
          supportedLocales: [Locale(locale)],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: screen(client),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _k(String key) => find.byKey(ValueKey(key));

/// Every text under [finder] is shown whole.
void _whole(WidgetTester tester, Finder finder) {
  final texts = tester.renderObjectList<RenderParagraph>(
    find.descendant(of: finder, matching: find.byType(RichText)),
  );
  expect(texts, isNotEmpty);
  for (final text in texts) {
    expect(text.didExceedMaxLines, isFalse, reason: text.text.toPlainText());
    expect(
      text.size.width + 0.01,
      greaterThanOrEqualTo(text.getMinIntrinsicWidth(double.infinity)),
      reason: text.text.toPlainText(),
    );
  }
}

void main() {
  setUpAll(() async {
    final font = FontLoader(kSovoFontFamily);
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      font.addFont(rootBundle.load('assets/fonts/BeVietnamPro-$weight.ttf'));
    }
    await font.load();
  });

  for (final locale in ['ja', 'en']) {
    for (final scale in [1.0, 1.3]) {
      final name = '$locale, text $scale';

      testWidgets('stop times stay on one line: $name', (tester) async {
        await _show(
          tester,
          locale,
          scale,
          (api) => TravelItineraryScreen(api: api, trip: _trip),
        );
        for (final time in ['09:15', '14:30', '20:48']) {
          final text = tester.renderObject<RenderParagraph>(find.text(time));
          expect(
            text.getMaxIntrinsicWidth(double.infinity),
            lessThanOrEqualTo(text.size.width),
          );
          expect(text.size.width, closeTo(46 * scale, 0.01));
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('day chips show the whole date: $name', (tester) async {
        await _show(
          tester,
          locale,
          scale,
          (api) => TravelItineraryScreen(api: api, trip: _trip),
        );
        await tester.tap(_k('travel-plan-add'));
        await tester.pumpAndSettle();
        for (final day in ['2026-01-10', '2026-01-11', '2026-01-12']) {
          final chip = _k('stage-day-$day');
          _whole(tester, chip);
          expect(tester.getSize(chip).height, closeTo(54 * scale, 0.01));
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('event answers are whole: $name', (tester) async {
        await _show(
          tester,
          locale,
          scale,
          (api) => SocialEventsScreen(api: api),
        );
        final buttons = [
          for (final answer in ['going', 'interested', 'declined'])
            _k('event-rsvp-42-$answer'),
        ];
        for (final button in buttons) {
          _whole(tester, button);
        }
        if (scale == 1) {
          final boxes = buttons.map(tester.getRect).toList();
          for (final box in boxes) {
            expect(box.top, boxes.first.top);
            expect(box.width, closeTo(boxes.first.width, 0.01));
          }
        }
        expect(tester.takeException(), isNull);
      });

      for (final (amount, currency) in [(5400, 'JPY'), (125000000, 'VND')]) {
        testWidgets('a cost keeps how it is split: $name $currency', (
          tester,
        ) async {
          await _show(
            tester,
            locale,
            scale,
            (api) => TravelExpensesScreen(api: api, trip: _trip),
            api: _Api(amount: amount, currency: currency),
          );
          _whole(tester, _k('trip-expense-e1'));
          final paid = _k('trip-sent-2-$currency');
          final chat = _k('trip-chat-2-$currency');
          expect(tester.getSize(paid).height, tester.getSize(chat).height);
          final label = tester.widget<Text>(
            find.descendant(of: paid, matching: find.byType(Text)),
          );
          expect(label.textAlign, TextAlign.center);
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('filter labels clear the safety card: $name', (tester) async {
        await _show(
          tester,
          locale,
          scale,
          (api) => TravelCommunityScreen(api: api),
        );
        final card = find.ancestor(
          of: find.text(screenMessages[locale]!['discover.hubSafety']!),
          matching: find.byType(SovoCard),
        );
        final fields = find.byType(DropdownButtonFormField<String>);
        expect(
          tester.getTopLeft(fields.first).dy - tester.getRect(card).bottom,
          greaterThanOrEqualTo(SocoTokens.space3),
        );
        expect(
          find.text(screenMessages[locale]!['common.all']!),
          findsNWidgets(2),
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final (locale, label) in [
    ('vi', 'Ngày 2'),
    ('en', 'Day 2'),
    ('zh', '第2天'),
    ('ja', '2日目'),
    ('ko', '2일차'),
  ]) {
    testWidgets('trip days are named in $locale', (tester) async {
      await _show(
        tester,
        locale,
        1,
        (api) => TravelItineraryScreen(api: api, trip: _trip),
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              widget.data?.replaceAll(' ', '') == label.replaceAll(' ', ''),
        ),
        findsOneWidget,
      );
    });
  }
}
