import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/api.dart';
import 'package:soco/features/feed/presentation/widgets/feed_attachment_image.dart';
import 'package:soco/presentation/profile_timeline.dart';
import 'package:soco/contacts_screen.dart';
import 'package:soco/demo.dart';

Future<void> openProfile(WidgetTester tester, DemoApi api) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('nav-profile')));
  await tester.pumpAndSettle();
}

Future<void> openTab(WidgetTester tester, String id) async {
  final tab = find.byKey(ValueKey('profile-tab-$id'));
  await tester.ensureVisible(tab);
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

class _ProjectionApi extends DemoApi {
  _ProjectionApi({this.rows});

  final List<Json>? rows;
  final requests = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    requests.add('$method $path');
    return rows ??
        [
          {
            'id': 301,
            'author': 'reader',
            'authorDisplayName': 'Bình',
            'content': 'First post',
            'createdAt': '2026-12-19T00:00:00Z',
            'attachments': [
              {
                'kind': 'image',
                'url': 'https://fixture.invalid/a.png',
                'name': 'ẢNH ĐẸP',
              },
              {'kind': 'image', 'url': '', 'name': 'empty'},
              {
                'kind': 'video',
                'url': 'https://fixture.invalid/a.mp4',
                'name': 'video',
              },
            ],
          },
          {
            'id': 302,
            'author': 'reader',
            'authorDisplayName': 'Ánh',
            'content': 'Second post',
            'createdAt': '2026-12-19T00:00:00Z',
            'attachments': [
              {
                'kind': 'image',
                'url': 'https://fixture.invalid/b.png',
                'name': 'ảnh đẹp',
              },
            ],
          },
          {'id': 303, 'author': 'reader', 'content': 'No media'},
        ];
  }
}

Widget _projectionScreen(
  _ProjectionApi api,
  String query,
  String tab, {
  ValueChanged<int>? onOpen,
}) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: ProfileTimeline(
        api: api,
        username: 'reader',
        displayName: 'Reader',
        bio: '',
        city: '',
        email: '',
        query: query,
        selectedTab: tab,
        onOpenPost: onOpen ?? (_) {},
      ),
    ),
  ),
);

void main() {
  testWidgets(
    'profile groups photos by local month and videos in one ordered grid',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Json post(int id, String date, List<String> photos) => {
        'id': id,
        'author': 'reader',
        'content': 'Fixture post $id',
        'createdAt': date,
        'attachments': [
          for (final name in photos)
            {
              'kind': 'image',
              'url': 'https://fixture.invalid/$name.png',
              'name': name,
            },
          {
            'kind': 'video',
            'url': 'https://fixture.invalid/$id.mp4',
            'name': 'video',
          },
        ],
      };
      const march = '2026-03-15T12:00:00Z';
      const january = '2026-01-15T12:00:00Z';
      final api = _ProjectionApi(
        rows: [
          post(401, march, ['first', 'second']),
          post(402, 'invalid-date', ['undated']),
          post(403, january, ['older']),
          post(404, march, ['same-month']),
        ],
      );
      addTearDown(api.dispose);
      await tester.pumpWidget(_projectionScreen(api, '', 'image'));
      await tester.pumpAndSettle();
      final localizations = MaterialLocalizations.of(
        tester.element(find.byType(ProfileTimeline)),
      );
      expect(
        find.text(
          localizations.formatMonthYear(DateTime.parse(march).toLocal()),
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          localizations.formatMonthYear(DateTime.parse(january).toLocal()),
        ),
        findsOneWidget,
      );
      final grids = find.byType(GridView);
      expect(grids, findsNWidgets(3));
      List<String> names(Finder grid) => tester
          .widgetList<FeedAttachmentImage>(
            find.descendant(
              of: grid,
              matching: find.byType(FeedAttachmentImage),
            ),
          )
          .map((w) => w.attachment['name'].toString())
          .toList();
      expect(names(grids.at(0)), ['first', 'second', 'same-month']);
      expect(names(grids.at(1)), ['undated']);
      expect(names(grids.at(2)), ['older']);
      final opened = <int>[];
      await tester.pumpWidget(
        _projectionScreen(api, '', 'video', onOpen: opened.add),
      );
      await tester.pumpAndSettle();
      expect(grids, findsOneWidget);
      final videos = find.descendant(of: grids, matching: find.byType(InkWell));
      expect(videos, findsNWidgets(4));
      for (var i = 0; i < 4; i++) {
        await tester.ensureVisible(videos.at(i));
        await tester.tap(videos.at(i));
        await tester.pump();
      }
      expect(opened, [401, 402, 403, 404]);
      expect(api.requests, ['GET /api/posts?scope=mine&limit=15']);
    },
  );

  testWidgets('profile projection retains attachment name and author search', (
    tester,
  ) async {
    final api = _ProjectionApi();
    addTearDown(api.dispose);
    await tester.pumpWidget(_projectionScreen(api, '  ẢNH ĐẸP ', 'posts'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile-post-301')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-post-302')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-post-303')), findsNothing);
    await tester.pumpWidget(_projectionScreen(api, 'ÁNH', 'posts'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile-post-301')), findsNothing);
    expect(find.byKey(const ValueKey('profile-post-302')), findsOneWidget);
    await tester.pumpWidget(_projectionScreen(api, '', 'posts'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile-post-303')), findsOneWidget);
    expect(api.requests, ['GET /api/posts?scope=mine&limit=15']);
  });

  testWidgets('profile media projection preserves attachment order and kind', (
    tester,
  ) async {
    final api = _ProjectionApi();
    addTearDown(api.dispose);
    await tester.pumpWidget(_projectionScreen(api, 'ảnh đẹp', 'image'));
    await tester.pumpAndSettle();
    final grid = find.byKey(const ValueKey('profile-media-grid'));
    final images = find.descendant(
      of: grid,
      matching: find.byType(FeedAttachmentImage),
    );
    expect(images, findsNWidgets(2));
    expect(
      tester
          .widgetList<FeedAttachmentImage>(images)
          .map((w) => w.attachment['url']),
      ['https://fixture.invalid/a.png', 'https://fixture.invalid/b.png'],
    );
    await tester.pumpWidget(_projectionScreen(api, 'ảnh đẹp', 'video'));
    await tester.pumpAndSettle();
    expect(grid, findsOneWidget);
    expect(
      find.descendant(of: grid, matching: find.byType(InkWell)),
      findsOneWidget,
    );
    expect(images, findsNothing);
    await tester.pumpWidget(_projectionScreen(api, 'not found', 'image'));
    await tester.pumpAndSettle();
    expect(grid, findsNothing);
    expect(api.requests, ['GET /api/posts?scope=mine&limit=15']);
  });

  testWidgets('own profile has PWA sections and preserves account settings', (
    tester,
  ) async {
    final api = DemoApi();
    await openProfile(tester, api);
    expect(find.byKey(const ValueKey('profile-timeline')), findsNothing);
    expect(find.byKey(const ValueKey('profile-cover')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('profile-passport-open')).hitTestable(),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('profile-avatar-wrap')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('profile-owner-identity-card')),
      findsOneWidget,
    );
    for (final section in [
      'trips',
      'badges',
      'posts',
      'image',
      'saved',
      'video',
    ]) {
      expect(find.byKey(ValueKey('profile-tab-$section')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('profile-tab-about')), findsNothing);
    expect(find.byKey(const ValueKey('profile-tab-friends')), findsNothing);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('@minhanh'), findsWidgets);
    await openTab(tester, 'posts');
    expect(find.byKey(const ValueKey('profile-timeline')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-friend-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-open-contacts')), findsOneWidget);
  });

  testWidgets('profile timeline and media gallery load own posts', (
    tester,
  ) async {
    final api = DemoApi();
    api.posts.insert(0, {
      'id': 200,
      'author': 'minhanh',
      'content': 'Một ngày mới cùng ChatNet',
      'likes': 0,
      'liked': false,
      'comments': [],
      'attachments': [
        {
          'kind': 'image',
          'url': 'https://example.com/photo.png',
          'name': 'photo.png',
        },
      ],
      'createdAt': DateTime.now().toIso8601String(),
    });
    await openProfile(tester, api);
    await openTab(tester, 'posts');
    expect(find.byKey(const ValueKey('profile-post-200')), findsOneWidget);
    await openTab(tester, 'image');
    expect(find.byKey(const ValueKey('profile-media-grid')), findsOneWidget);
  });

  testWidgets('profile friends can navigate into unified contacts', (
    tester,
  ) async {
    final api = DemoApi();
    await openProfile(tester, api);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    await openTab(tester, 'posts');
    final open = find.byKey(const ValueKey('profile-open-contacts'));
    await tester.ensureVisible(open);
    await tester.pumpAndSettle();
    expect(open.hitTestable(), findsOneWidget);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('profile-timeline')).hitTestable(),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('nav-contacts')), findsOneWidget);
    // Invitations now load independently, so the route can settle before the
    // demo transport's latency timer completes.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.byType(ContactsScreen).hitTestable(), findsOneWidget);
  });
}
