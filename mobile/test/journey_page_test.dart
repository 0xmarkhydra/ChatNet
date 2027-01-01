import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/features/profile/presentation/journey_data.dart';
import 'package:soco/features/profile/presentation/travel_screen.dart';
import 'package:soco/features/profile/presentation/journey_visuals.dart';

void main() {
  test('only intentional check-ins contribute to the gallery', () {
    final post = <String, dynamic>{
      'id': 12,
      'content': '📍 Hội An [map:15.88,108.33]\nHello',
      'attachments': [
        {'kind': 'image', 'url': 'https://example.org/photo'},
        {'kind': 'file', 'url': 'https://example.org/file'},
      ],
    };
    final places = checkIns([
      post,
      {...post, 'content': 'GPS only', 'latitude': 15},
      {...post, 'repostKind': 'repost'},
      {...post, 'communityId': 22},
      {...post, 'originalPost': post},
    ]);
    expect(places, hasLength(1));
    expect(placeName(places.single), 'Hội An');
    expect(memories(places, []).single['postId'], 12);
  });

  test('memory projection preserves order, metadata and source maps', () {
    final image = Map<String, dynamic>.unmodifiable({
      'kind': 'image',
      'url': ' photo ',
      'place': 'old place',
      'postId': -1,
      'createdAt': 'old date',
    });
    final video = <String, dynamic>{'kind': 'video', 'url': 'video'};
    final post = <String, dynamic>{
      'id': 12,
      'content': '📍 Hội An [map:15.88,108.33]\nHello',
      'createdAt': '2026-12-01',
      'attachments': [
        image,
        {'kind': 'file', 'url': 'file'},
        video,
      ],
    };
    final upload = <String, dynamic>{
      'kind': 'image',
      'url': 'upload',
      'memoryId': 'old',
    };
    expect(
      memories(
        [post],
        [
          {'id': 'saved', 'media': upload, 'place': 'Hà Nội'},
          {'id': 'invalid', 'media': 'not an object'},
        ],
      ),
      [
        {...image, 'place': 'Hội An', 'postId': 12, 'createdAt': '2026-12-01'},
        {...video, 'place': 'Hội An', 'postId': 12, 'createdAt': '2026-12-01'},
        {...upload, 'place': 'Hà Nội', 'memoryId': 'saved', 'createdAt': null},
      ],
    );
    expect(image['place'], 'old place');
    expect(upload['memoryId'], 'old');
  });

  test('memory projection handles missing and invalid media', () {
    expect(
      memories(
        [
          {},
          {'attachments': []},
          {
            'attachments': [
              {'kind': 'image', 'url': '   '},
              {'kind': 'video'},
              {'kind': 'audio', 'url': 'sound'},
              {'kind': null, 'url': 'photo'},
            ],
          },
        ],
        [
          {},
          {
            'media': {'kind': 'video', 'url': ''},
          },
          {
            'media': {'kind': 'file', 'url': 'file'},
          },
        ],
      ),
      isEmpty,
    );
    expect(
      () => memories([
        {'attachments': 'bad'},
      ], []),
      throwsFormatException,
    );
    expect(
      () => memories([
        {
          'attachments': [null],
        },
      ], []),
      throwsFormatException,
    );
  });

  test('many memories retain per-post identity and check-in labels', () {
    final posts = List.generate(
      1000,
      (i) => <String, dynamic>{
        'id': i,
        'content': '📍 Place $i [map:15,108]',
        'attachments': List.generate(
          8,
          (j) => <String, dynamic>{
            'kind': j.isEven ? 'image' : 'video',
            'url': 'photo-$i-$j',
          },
        ),
      },
    );
    final result = memories(posts, []);
    expect(result, hasLength(8000));
    for (var i = 0; i < result.length; i++) {
      expect(result[i]['postId'], i ~/ 8);
      expect(result[i]['place'], 'Place ${i ~/ 8}');
      expect(result[i]['url'], 'photo-${i ~/ 8}-${i % 8}');
    }
  });

  testWidgets('overview works on narrow screens with no photos', (
    tester,
  ) async {
    var target = -1;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 340,
            child: JourneyHero(
              groups: const {},
              stats: const [
                ('Countries', '—', 1),
                ('Trips', '2', 2),
                ('Memories', '0', 4),
                ('Journal', '1', 5),
              ],
              go: (value) => target = value,
            ),
          ),
        ),
      ),
    );
    expect(find.text('Dấu chân của tôi'), findsOneWidget);
    await tester.tap(find.text('Chuyến đi'));
    expect(target, 2);
    expect(tester.takeException(), isNull);
  });
  test('recent albums sort by date and keep original post and memory IDs', () {
    final albums = journeyAlbums([
      {
        'postId': 12,
        'place': 'Hội An',
        'kind': 'video',
        'createdAt': '2026-12-01',
      },
      {
        'postId': 12,
        'place': 'Hội An',
        'kind': 'image',
        'createdAt': '2026-12-01',
      },
      {
        'memoryId': 'saved',
        'place': 'Hội An',
        'kind': 'image',
        'createdAt': '2026-12-10',
      },
    ]);
    expect(albums.map((album) => album.key), ['memory:saved', 'post:12']);
    expect(albums.last.media, hasLength(2));
    expect(albums.last.cover['kind'], 'image');
  });

  test('album metadata stays with the first item, even when undated', () {
    final first = <String, dynamic>{
      'postId': 0,
      'memoryId': 'ignored',
      'place': '  First  ',
      'createdAt': 'invalid',
      'kind': 'video',
    };
    final second = <String, dynamic>{
      'postId': '0',
      'place': 'Later',
      'createdAt': '2026-12-31',
      'kind': 'image',
    };
    final albums = journeyAlbums([
      first,
      {'createdAt': '2026-12-31', 'place': 'No identity'},
      {'memoryId': 'same', 'createdAt': '1970-01-01T00:00:00Z'},
      second,
      {'memoryId': 'dated', 'createdAt': '2026-12-01T00:00:00Z'},
    ]);
    expect(albums.map((a) => a.key), ['memory:dated', 'memory:same', 'post:0']);
    final grouped = albums.last;
    expect(grouped.place, 'First');
    expect(grouped.date, isNull);
    expect(grouped.media, [first, second]);
    expect(grouped.cover, same(second));
    expect(grouped.media.first, same(first));
    expect(first['place'], '  First  ');
  });

  test('album grouping preserves media order across 1000 groups', () {
    final media = List.generate(
      8000,
      (i) => <String, dynamic>{
        'postId': i % 1000,
        'kind': i < 1000 ? 'video' : 'image',
        'place': 'Place ${i % 1000}',
        'createdAt': i < 1000 ? '2026-12-01' : '2026-12-31',
        'id': i,
      },
    );
    final albums = journeyAlbums(media);
    expect(albums, hasLength(1000));
    final keys = List.generate(1000, (i) => 'post:$i')..sort();
    expect(albums.map((a) => a.key), keys);
    for (final a in albums) {
      final id = a.media.first['id'] as int;
      expect(a.media.map((m) => m['id']), [
        for (var i = 0; i < 8; i++) id + i * 1000,
      ]);
      expect(a.date, DateTime.parse('2026-12-01'));
      expect(a.cover, same(media[id + 1000]));
    }
  });

  test('next stop does not use past stops or depend on API order', () {
    final rows = upcomingJourneyStages([
      {'id': 'later', 'day': '2026-12-22'},
      {'id': 'past', 'day': '2026-12-18'},
      {'id': 'today', 'day': '2026-12-19'},
      {'id': 'undated'},
    ], '2026-12-19');
    expect(rows.map((stage) => stage['id']), ['today', 'later']);
  });

  testWidgets('check-in count and album list share the refreshed snapshot', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Json post(int id, String place) => {
      'id': id,
      'content': '📍 $place [map:15.88,108.33]',
      'createdAt': '2026-12-01',
      'attachments': [
        {'kind': 'video', 'url': 'https://example.org/$id'},
      ],
    };
    final api = _JourneyApi()
      ..posts = [
        post(12, 'Hội An'),
        {...post(13, 'Repost'), 'repostKind': 'repost'},
        {'id': 14, 'content': 'GPS only', 'latitude': 15},
      ];
    await tester.pumpWidget(MaterialApp(home: TravelScreen(api: api)));
    await tester.pumpAndSettle();
    final count = find.byKey(const ValueKey('journey-stat-Checkins'));
    expect(
      find.descendant(of: count, matching: find.text('1')),
      findsOneWidget,
    );
    JourneyMemoryRail rail() =>
        tester.widget<JourneyMemoryRail>(find.byType(JourneyMemoryRail));
    expect(rail().albums.map((a) => a.key), ['post:12']);

    api.posts = [post(21, 'Đà Nẵng'), post(22, 'Hà Nội')];
    await tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh();
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: count, matching: find.text('2')),
      findsOneWidget,
    );
    expect(rail().albums.map((a) => a.key), ['post:21', 'post:22']);

    final requests = api.requests.length;
    final tab = find.byKey(const ValueKey('journey-tab-4'));
    await tester.ensureVisible(tab);
    await tester.tap(tab);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('post:21')), findsOneWidget);
    expect(find.byKey(const ValueKey('post:22')), findsOneWidget);
    expect(find.byKey(const ValueKey('post:12')), findsNothing);
    expect(api.requests, hasLength(requests));
    expect(tester.takeException(), isNull);
  });

  testWidgets('returning travelers see albums without an active trip', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: TravelScreen(api: _JourneyApi(memories: true))),
    );
    await tester.pumpAndSettle();
    expect(find.text('Kỷ niệm gần đây'), findsOneWidget);
    expect(find.byType(JourneyMemoryRail), findsOneWidget);
    final rail = find.byType(JourneyMemoryRail);
    expect(tester.getTopLeft(rail).dx, 0);
    expect(tester.getSize(rail).width, 360);
    final scrollable = find.descendant(
      of: rail,
      matching: find.byType(Scrollable),
    );
    await tester.drag(scrollable, const Offset(-150, 0));
    await tester.pumpAndSettle();
    final offset = tester.state<ScrollableState>(scrollable).position.pixels;
    expect(offset, greaterThan(0));
    await tester.tap(find.byKey(const ValueKey('memory:1')));
    await tester.pumpAndSettle();
    expect(find.text('Hội An 1'), findsOneWidget);
    await tester.tap(find.byTooltip('Quay lại').last);
    await tester.pumpAndSettle();
    expect(tester.state<ScrollableState>(scrollable).position.pixels, offset);
    await tester.tap(find.text('Xem tất cả'));
    await tester.pumpAndSettle();
    expect(find.byType(JourneyMemoryRail), findsNothing);
    expect(find.text('Hội An 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'current trip opens its own itinerary and highlights its next stop',
    (tester) async {
      final api = _JourneyApi(trip: true);
      await tester.pumpWidget(MaterialApp(home: TravelScreen(api: api)));
      await tester.pumpAndSettle();
      expect(find.text('Kỷ niệm gần đây'), findsNothing);
      expect(find.text('Tiếp theo hôm nay'), findsOneWidget);
      await tester.tap(find.text('Tiếp theo hôm nay'));
      await tester.pumpAndSettle();
      expect(find.text('Lịch trình'), findsOneWidget);
      expect(find.text('Bến cảng'), findsOneWidget);
      expect(
        api.requests.where((path) => path.endsWith('/trips/active/stages')),
        hasLength(2),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('legacy trips and a new draft can have no cover', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: TravelScreen(api: _JourneyApi(legacyTrips: true))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chuyến đi').first);
    await tester.pumpAndSettle();
    expect(find.text('Chuyến chưa có ảnh'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Tạo chuyến'));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNWidgets(2));
    expect(find.text('Chọn ảnh bìa'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'new account has check-in and create-trip actions but no empty photo strip',
    (tester) async {
      var checkedIn = false;
      await tester.pumpWidget(
        MaterialApp(
          home: TravelScreen(
            api: _JourneyApi(),
            onCheckIn: () => checkedIn = true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(JourneyMemoryRail), findsNothing);
      await tester.tap(find.text('Check-in').last);
      expect(checkedIn, isTrue);
      await tester.tap(find.text('Tạo chuyến đi'));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
}

class _JourneyApi extends Fake implements Api {
  _JourneyApi({
    this.trip = false,
    this.memories = false,
    this.legacyTrips = false,
  });
  final bool trip, memories, legacyTrips;
  final requests = <String>[];
  List<Json> posts = [];

  @override
  int get generation => 1;
  @override
  Json get user => {'username': 'will'};
  @override
  String? get chatStateStorageKey => null;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    requests.add(path);
    if (path.endsWith('/passports/will')) {
      return {
        'isOwner': true,
        if (trip) 'currentTrip': {'id': 'active', 'title': 'Hạ Long'},
      };
    }
    if (path.contains('/api/posts?')) return posts;
    if (path.endsWith('/me/memories')) {
      return {
        'items': [
          if (memories)
            for (var i = 0; i < 5; i++)
              {
                'id': '$i',
                'place': 'Hội An $i',
                'createdAt': '2026-12-${20 - i}T12:00:00Z',
                'media': {'kind': 'video', 'url': 'https://example.org/$i'},
              },
        ],
      };
    }
    if (legacyTrips && path.endsWith('/passports/will/trips')) {
      return {
        'trips': [
          {'id': 'legacy', 'title': 'Chuyến chưa có ảnh'},
        ],
      };
    }
    if (legacyTrips && path.endsWith('/catalog')) {
      return {
        'tripCoverPresets': ['coast', 'heritage', 'highlands'],
        'tripCoverUpload': true,
      };
    }
    if (path.endsWith('/trips/active/stages')) {
      return {
        'stages': [
          {
            'id': 'next',
            'day': DateTime.now().toUtc().toIso8601String().substring(0, 10),
            'placeName': 'Bến cảng',
            'note': 'Ghé trước khi khởi hành',
          },
        ],
      };
    }
    return <String, dynamic>{};
  }
}
