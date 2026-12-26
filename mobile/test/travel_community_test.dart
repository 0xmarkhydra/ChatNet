import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/core/i18n/screen_messages.dart';
import 'package:soco/features/discover/data/travel_community_repository.dart';
import 'package:soco/features/discover/presentation/travel_community_detail.dart';
import 'package:soco/features/discover/presentation/travel_community_screen.dart';
import 'package:soco/features/discover/presentation/widgets/companion_card.dart';
import 'package:soco/features/discover/presentation/travel_community_editor.dart';
import 'package:soco/localization.dart';
import 'package:soco/widgets.dart';

const place = {'id': 'vn-01', 'name': 'Hanoi'};
const topic = {'key': 'trekking', 'name': 'Trekking'};

class _Api extends Fake implements Api {
  @override
  int get generation => 1;
  @override
  Json get user => {'id': 7, 'username': 'owner'};
  final calls = <String>[];
  final writes = <Json>[];
  bool reject = false, enabled = true;
  List<Json> entries = const [], topics = const [topic];
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    calls.add('$method $path');
    if (method != 'GET') {
      writes.add({'path': path, 'body': body});
      if (reject) throw StateError('offline');
      if (path.endsWith('/local-preference')) {
        enabled = body!['enabled'] == true;
      }
      return {'id': 1};
    }
    if (path.startsWith('/api/feed/places?')) {
      expect(Uri.parse(path).queryParameters['limit'], '80');
      return [place];
    }
    if (path.startsWith('/api/feed/topics?')) return topics;
    if (path.endsWith('/trips')) return [];
    if (path.endsWith('/local-preference')) return {'enabled': enabled};
    if (path.contains('/locals?')) {
      return {
        'items': [
          {'userId': 9, 'username': 'guide', 'posts': 2, 'examplePost': 42},
        ],
        'hasMore': false,
      };
    }
    if (path.contains('/entries?')) {
      return {'items': entries, 'hasMore': false};
    }
    if (path.startsWith('/api/groups/public?')) {
      expect(Uri.parse(path).queryParameters['facets'], '1');
      return {
        'items': entries,
        'topics': ['Food', 'Tech'],
      };
    }
    if (path == '/api/conversations?id=1') {
      return [
        {'id': 1},
      ];
    }
    throw StateError(path);
  }
}

void main() {
  test('repository encodes filters and reads list response shape', () async {
    final api = _Api(), repo = TravelCommunityRepository(api);
    final opts = await repo.options();
    expect(opts.places.single['id'], 'vn-01');
    expect(opts.topics.single['key'], 'trekking');
    await repo.page('companion', {
      'place': 'vn-01',
      'q': 'đi bộ',
      'from': '2027-01-01',
      'to': '2027-01-05',
    }, 9);
    final uri = Uri.parse(api.calls.last.substring(4));
    expect(uri.queryParameters['kind'], 'companion');
    expect(uri.queryParameters['q'], 'đi bộ');
    expect(uri.queryParameters['before'], '9');
  });
  testWidgets('private creation, network failure and idempotent retry', (
    tester,
  ) async {
    final api = _Api()..reject = true;
    tester.view.physicalSize = const Size(390, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: TravelCommunityEditor(
          repository: TravelCommunityRepository(api),
          options: const HubOptions([place], [topic], []),
          kind: 'question',
          place: 'vn-01',
          topic: 'trekking',
        ),
      ),
    );
    await tester.enterText(find.byType(TextFormField).at(0), 'Question');
    await tester.enterText(find.byType(TextFormField).at(1), 'Which route?');
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      false,
    );
    await tester.ensureVisible(find.byType(FilledButton));
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(api.writes.single['body'], containsPair('published', false));
    api.reject = false;
    await tester.ensureVisible(find.byType(FilledButton));
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(api.writes.length, 2);
    expect(api.writes[0], api.writes[1]);
  });
  for (final (locale, format) in <(String, String Function(int, int, int))>[
    ('vi', (y, m, d) => '$d/$m/$y'),
    ('en', (y, m, d) => '$m/$d/$y'),
    ('zh', (y, m, d) => '$y/$m/$d'),
    ('ja', (y, m, d) => '$y/$m/$d'),
    ('ko', (y, m, d) => '$y. $m. $d.'),
  ]) {
    Widget app(Widget home) => UiTranslations(
      locale: locale,
      messages: const {},
      child: MaterialApp(
        locale: Locale(locale),
        supportedLocales: [Locale(locale)],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: home,
      ),
    );

    testWidgets('dates follow $locale in the detail', (tester) async {
      await tester.pumpWidget(
        app(
          TravelCommunityDetail(
            repository: TravelCommunityRepository(_Api()),
            entry: const {
              'id': 1,
              'kind': 'event',
              'title': 'Walk',
              'body': 'Along the river',
              'startDate': '2026-12-26',
              'endDate': '2027-01-05',
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('${format(2026, 12, 26)} – ${format(2027, 1, 5)}'),
        findsOneWidget,
      );
    });

    Future<void> pick(WidgetTester tester, String key) async {
      final button = find.textContaining('${screenMessages[locale]![key]!}:');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .descendant(
              of: find.byType(DatePickerDialog),
              matching: find.byType(TextButton),
            )
            .last,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a picked date follows $locale, the server gets ISO', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final now = DateTime.now();
      final shown = format(now.year, now.month, now.day);
      final api = _Api();
      await tester.pumpWidget(
        app(
          TravelCommunityEditor(
            repository: TravelCommunityRepository(api),
            options: const HubOptions([place], [topic], []),
            kind: 'event',
            place: 'vn-01',
            topic: 'trekking',
          ),
        ),
      );
      await pick(tester, 'discover.hubFrom');
      expect(find.textContaining(shown), findsNWidgets(2));
      await tester.enterText(find.byType(TextFormField).at(0), 'Walk');
      await tester.enterText(find.byType(TextFormField).at(1), 'River');
      await tester.ensureVisible(find.byType(FilledButton));
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(
        api.writes.first['body'],
        containsPair('startDate', now.toIso8601String().substring(0, 10)),
      );
    });

    testWidgets('the list filter shows the date in $locale', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final now = DateTime.now();
      final shown = format(now.year, now.month, now.day);
      await tester.pumpWidget(app(TravelCommunityScreen(api: _Api())));
      await tester.pumpAndSettle();
      final tab = find.text(screenMessages[locale]!['discover.hubEvents']!);
      await tester.ensureVisible(tab.first);
      await tester.tap(tab.first);
      await tester.pumpAndSettle();
      await pick(tester, 'discover.hubFrom');
      expect(find.textContaining(shown), findsOneWidget);
    });
  }

  testWidgets('locals require a destination and consent can be revoked', (
    tester,
  ) async {
    final api = _Api();
    tester.view.physicalSize = const Size(390, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: TravelCommunityScreen(api: api, initialPlace: 'vn-01'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Người có kinh nghiệm'));
    await tester.pumpAndSettle();
    expect(find.text('@guide'), findsOneWidget);
    final toggle = find.byType(SwitchListTile);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(api.enabled, false);
    expect(tester.takeException(), isNull);
  });

  testWidgets('companions open on their own screen with one next step each', (
    tester,
  ) async {
    final api = _Api()
      ..entries = [
        for (final (id, joined) in [(1, ''), (2, 'pending'), (3, 'accepted')])
          {
            'id': id,
            'kind': 'companion',
            'title': 'Trip $id',
            'placeName': 'Hanoi',
            'startDate': '2027-01-01',
            'endDate': '2027-01-05',
            'owner': false,
            'username': 'user$id',
            'published': true,
            'cancelled': false,
            'joined': joined,
          },
      ];
    Json? chat;
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: TravelCommunityScreen(
          api: api,
          initialPlace: 'vn-01',
          onOpenConversation: (value) => chat = value,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.text(screenMessages['vi']!['discover.hubCompanions']!),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hanoi'), findsOneWidget);
    expect(
      find.text(screenMessages['vi']!['discover.hubSafety']!),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('companion-action-2')), findsNothing);
    expect(find.byKey(const ValueKey('companion-details-2')), findsOneWidget);

    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byKey(const ValueKey('hub-filters')));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('hub-filters')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('companion-action-1')));
    await tester.pumpAndSettle();
    expect(api.calls, contains(matches(r'^PUT .*/entry/1/join$')));

    await tester.tap(find.byKey(const ValueKey('companion-action-3')));
    await tester.pumpAndSettle();
    expect(api.writes.last['path'], '/api/conversations/direct');
    expect(chat?['id'], 1);
  });

  testWidgets('communities open on their own screen with topics and states', (
    tester,
  ) async {
    final api = _Api()
      ..entries = [
        for (final (id, membership, approval) in [
          (1, 'member', false),
          (2, 'pending', true),
          (3, '', true),
          (4, '', false),
        ])
          {
            'id': id,
            'name': 'Group $id',
            'description': 'About $id',
            'topic': 'Food',
            'memberCount': 24800,
            'membership': membership,
            'approval': approval,
          },
      ];
    Json? chat;
    String vi(String key) => screenMessages['vi']![key]!;
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: TravelCommunityScreen(
          api: api,
          onOpenConversation: (value) => chat = value,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(vi('discover.hubGroups')));
    await tester.pumpAndSettle();
    expect(find.text(vi('discover.hubSafety')), findsOneWidget);
    expect(find.textContaining('24,8K'), findsNWidgets(4));
    for (final key in ['hubMember', 'hubPending', 'hubAsk']) {
      expect(find.text(vi('discover.$key')), findsOneWidget);
    }

    await tester.tap(find.widgetWithText(ChoiceChip, 'Tech'));
    await tester.pumpAndSettle();
    expect(
      Uri.parse(api.calls.last.substring(4)).queryParameters['topic'],
      'Tech',
    );

    await tester.tap(find.byKey(const ValueKey('hub-filters')));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);

    final writes = api.writes.length;
    await tester.tap(
      find.byKey(const ValueKey('community-action-2')),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(api.writes.length, writes);
    await tester.tap(find.byKey(const ValueKey('community-action-3')));
    await tester.pumpAndSettle();
    expect(api.writes.last['path'], '/api/groups/3/join');
    await tester.tap(find.byKey(const ValueKey('community-action-1')));
    await tester.pumpAndSettle();
    expect(chat?['id'], 1);
  });

  testWidgets(
    'built-in topics follow the language and others keep their name',
    (tester) async {
      for (final (locale, name) in [
        ('vi', 'Ẩm thực'),
        ('en', 'Food'),
        ('zh', '美食'),
        ('ja', 'グルメ'),
        ('ko', '맛집'),
      ]) {
        final api = _Api()
          ..topics = [
            {'key': 'ẩm thực', 'name': 'Ẩm thực'},
            {'key': 'mèo phố cổ', 'name': 'Mèo Phố Cổ'},
          ];
        await tester.pumpWidget(
          UiTranslations(
            locale: locale,
            messages: const {},
            child: MaterialApp(
              home: TravelCommunityScreen(
                key: ValueKey(locale),
                api: api,
                only: 'companion',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.widgetWithText(ChoiceChip, name), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'Mèo Phố Cổ'), findsOneWidget);
      }
    },
  );

  testWidgets('a companion card shows the poster name and photo when sent', (
    tester,
  ) async {
    const photo = 'https://media.example.invalid/api/users/linh/avatar';
    for (final (sent, name, image) in [
      (
        {'displayName': 'Linh Nguyễn', 'avatarUrl': photo},
        'Linh Nguyễn',
        photo,
      ),
      ({'displayName': ' '}, 'linh', null),
      (<String, String>{}, 'linh', null),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CompanionCard(
              entry: {
                'id': 1,
                'username': 'linh',
                'title': 'Trek',
                'placeName': 'Hà Giang',
                'startDate': '2026-12-27',
                'endDate': '2026-12-29',
                'published': true,
                ...sent,
              },
              onDetails: () {},
            ),
          ),
        ),
      );
      expect(find.text(name), findsOneWidget);
      final avatar = tester.widget<UserAvatar>(find.byType(UserAvatar));
      expect((avatar.name, avatar.username), (name, 'linh'));
      expect(avatar.imageUrl, image);
    }
  });
}
