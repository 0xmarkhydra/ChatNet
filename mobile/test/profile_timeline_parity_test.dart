import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/presentation/profile_timeline.dart';

class _SavedTimelineApi extends DemoApi {
  final reads = <Uri>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final uri = Uri.parse(path);
    if (method != 'GET' ||
        uri.path != '/api/posts' ||
        uri.queryParameters['scope'] != 'saved') {
      return super.request(method, path, body);
    }
    reads.add(uri);
    if (uri.queryParameters['before'] != null) {
      return <Json>[
        {'id': 87, 'content': 'Duplicate from the second page'},
        {'id': 86, 'content': 'Older saved post'},
      ];
    }
    return <Json>[
      {'id': 'broken', 'content': 'Malformed saved post'},
      for (var id = 100; id >= 87; id--)
        {'id': id, 'content': 'Saved post $id'},
    ];
  }
}

Future<void> openProfile(WidgetTester tester, DemoApi api) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('nav-profile')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('saved timeline skips invalid IDs and paginates with real IDs', (
    tester,
  ) async {
    final api = _SavedTimelineApi();
    final opened = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ProfileTimeline(
              api: api,
              savedOnly: true,
              username: 'fixture',
              displayName: 'Fixture',
              bio: '',
              city: '',
              email: '',
              onOpenPost: opened.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Malformed saved post'), findsNothing);
    final load = find.byKey(const ValueKey('profile-more-posts'));
    await tester.ensureVisible(load);
    await tester.pumpAndSettle();
    await tester.tap(load);
    await tester.pumpAndSettle();
    expect(api.reads.map((uri) => uri.queryParameters['before']), [null, '87']);
    expect(find.text('Duplicate from the second page'), findsNothing);
    expect(load, findsNothing);

    final older = find.byKey(const ValueKey('profile-post-86'));
    await tester.ensureVisible(older);
    await tester.pumpAndSettle();
    await tester.tap(older);
    await tester.pumpAndSettle();
    expect(opened, [86]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('own profile has PWA sections and preserves account settings', (
    tester,
  ) async {
    final api = DemoApi();
    await openProfile(tester, api);
    expect(find.byKey(const ValueKey('profile-timeline')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('profile-cover'))).height,
      250,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('profile-avatar-wrap'))),
      const Size(180, 180),
    );
    for (final section in ['posts', 'image', 'video']) {
      expect(find.byKey(ValueKey('profile-tab-$section')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('profile-tab-about')), findsNothing);
    expect(find.byKey(const ValueKey('profile-tab-friends')), findsNothing);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('@minhanh'), findsWidgets);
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
    expect(find.byKey(const ValueKey('profile-post-200')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('profile-tab-image')));
    await tester.tap(find.byKey(const ValueKey('profile-tab-image')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile-media-grid')), findsOneWidget);
  });

  testWidgets('profile friends can navigate into unified contacts', (
    tester,
  ) async {
    final api = DemoApi();
    await openProfile(tester, api);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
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
  });
}
