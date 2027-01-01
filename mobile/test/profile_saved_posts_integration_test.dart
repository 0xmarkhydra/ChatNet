import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/feed/presentation/widgets/feed_attachment_image.dart';
import 'package:soco/presentation/profile_timeline.dart';

class _PostsApi extends DemoApi {
  _PostsApi({
    this.includeMedia = false,
    this.includeOriginalMedia = false,
    this.includeValid = true,
    this.malformed = const [],
  });

  final bool includeMedia;
  final bool includeOriginalMedia;
  final bool includeValid;
  final List<Json> malformed;
  final requests = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    requests.add('$method $path');
    return [
      ...malformed,
      if (includeValid)
        {
          'id': 401,
          'author': 'fixture',
          'authorDisplayName': 'Fixture Author',
          'content': 'Bài viết đã lưu để đọc lại',
          'createdAt': '2026-12-19T00:00:00Z',
          if (includeOriginalMedia)
            'originalPost': {
              'id': 777,
              'attachments': [
                {'kind': 'video', 'url': 'https://fixture.invalid/source.mp4'},
                {
                  'kind': 'image',
                  'url': 'https://fixture.invalid/original.png',
                },
              ],
            },
          if (includeMedia)
            'attachments': [
              {'kind': 'video', 'url': 'https://fixture.invalid/video.mp4'},
              {'kind': 'image', 'url': 'https://fixture.invalid/photo.png'},
            ],
        },
    ];
  }
}

Future<void> _open(
  WidgetTester tester,
  DemoApi api, {
  required bool savedOnly,
  required double width,
  required double scale,
  required ValueChanged<int> onOpen,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: ProfileTimeline(
            api: api,
            savedOnly: savedOnly,
            username: 'reader',
            displayName: 'Reader',
            bio: '',
            city: '',
            email: '',
            onOpenPost: onOpen,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _PagedPostsApi extends DemoApi {
  final requests = <(String, int?)>[];
  final pages = <(String, int?), FutureOr<List<Json>>>{};

  List<Json> page(List<int> ids) => [
    for (final id in ids)
      {
        'id': id,
        'author': 'fixture',
        'content': 'Fixture post $id',
        'createdAt': '2026-12-19T00:00:00Z',
      },
  ];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final params = Uri.parse(path).queryParameters;
    final key = (params['scope']!, int.tryParse(params['before'] ?? ''));
    requests.add(key);
    return await (pages[key] ?? <Json>[]);
  }
}

Finder get _more => find.byKey(const ValueKey('profile-more-posts'));
Finder _row(int id) => find.byKey(ValueKey('profile-post-$id'));

Future<void> _openPaged(
  WidgetTester tester,
  _PagedPostsApi api, {
  bool savedOnly = true,
}) async {
  addTearDown(api.dispose);
  await _open(
    tester,
    api,
    savedOnly: savedOnly,
    width: 390,
    scale: 1,
    onOpen: (_) {},
  );
}

Future<void> _tapMore(WidgetTester tester) async {
  expect(_more, findsOneWidget);
  await tester.ensureVisible(_more);
  await tester.tap(_more);
  await tester.pump();
}

void main() {
  testWidgets(
    'saved cursor follows raw page tail and advances through overlap',
    (tester) async {
      final api = _PagedPostsApi();
      // Synthetic overlap including an out-of-order duplicate, to distinguish
      // the server cursor from both the minimum and the last displayed row.
      api.pages[('saved', null)] = api.page([
        ...List.generate(14, (i) => 30 - i),
        20,
      ]);
      api.pages[('saved', 20)] = api.page([...List.filled(14, 18), 17]);
      api.pages[('saved', 17)] = api.page([16, 15]);
      await _openPaged(tester, api);
      await _tapMore(tester);
      await tester.pumpAndSettle();
      expect(api.requests, [('saved', null), ('saved', 20)]);
      expect(_row(18), findsOneWidget);
      await _tapMore(tester);
      await tester.pumpAndSettle();
      expect(api.requests, [('saved', null), ('saved', 20), ('saved', 17)]);
      expect(_row(16), findsOneWidget);
      expect(_row(15), findsOneWidget);
      expect(_more, findsNothing);
    },
  );

  testWidgets('saved stops a full page with a repeated cursor', (tester) async {
    final api = _PagedPostsApi();
    api.pages[('saved', null)] = api.page(List.generate(15, (i) => 30 - i));
    api.pages[('saved', 16)] = api.page([15, ...List.filled(14, 16)]);
    await _openPaged(tester, api);
    await _tapMore(tester);
    await tester.pumpAndSettle();
    expect(_row(15), findsOneWidget);
    expect(_row(16), findsOneWidget);
    expect(_more, findsNothing);
    expect(api.requests, [('saved', null), ('saved', 16)]);
  });

  testWidgets('saved failure keeps rows and retries the same cursor', (
    tester,
  ) async {
    final api = _PagedPostsApi();
    final failed = Completer<List<Json>>();
    api.pages[('saved', null)] = api.page(List.generate(15, (i) => 30 - i));
    api.pages[('saved', 16)] = failed.future;
    await _openPaged(tester, api);
    await _tapMore(tester);
    failed.completeError(StateError('fixture network failure'));
    await tester.pumpAndSettle();
    expect(_row(16), findsOneWidget);
    api.pages[('saved', 16)] = api.page([15]);
    await _tapMore(tester);
    await tester.pumpAndSettle();
    expect(api.requests, [('saved', null), ('saved', 16), ('saved', 16)]);
    expect(_row(15), findsOneWidget);
    expect(_row(16), findsOneWidget);
    expect(_more, findsNothing);
  });

  testWidgets('saved invalid raw tail stops paging without losing valid rows', (
    tester,
  ) async {
    final api = _PagedPostsApi();
    api.pages[('saved', null)] = [
      ...api.page(List.generate(14, (i) => 30 - i)),
      {'id': 'invalid', 'content': 'invalid cursor fixture'},
    ];
    await _openPaged(tester, api);
    expect(_row(17), findsOneWidget);
    expect(find.text('invalid cursor fixture'), findsNothing);
    expect(_more, findsNothing);
    expect(api.requests, [('saved', null)]);
  });

  testWidgets('scope switch ignores pending saved page and uses mine cursor', (
    tester,
  ) async {
    final api = _PagedPostsApi();
    final oldPage = Completer<List<Json>>();
    api.pages[('saved', null)] = api.page(List.generate(15, (i) => 30 - i));
    api.pages[('saved', 16)] = oldPage.future;
    api.pages[('mine', null)] = api.page(List.generate(15, (i) => 60 - i));
    api.pages[('mine', 46)] = api.page([45]);
    await _openPaged(tester, api);
    await _tapMore(tester);
    await _open(
      tester,
      api,
      savedOnly: false,
      width: 390,
      scale: 1,
      onOpen: (_) {},
    );
    oldPage.complete(api.page([15, 14]));
    await tester.pumpAndSettle();
    expect(_row(15), findsNothing);
    expect(_row(46), findsOneWidget);
    await _tapMore(tester);
    await tester.pumpAndSettle();
    expect(api.requests, [
      ('saved', null),
      ('saved', 16),
      ('mine', null),
      ('mine', 46),
    ]);
    expect(_row(45), findsOneWidget);
    expect(_more, findsNothing);
  });

  testWidgets('personal posts use the same server cursor contract', (
    tester,
  ) async {
    final api = _PagedPostsApi();
    api.pages[('mine', null)] = api.page(List.generate(15, (i) => 30 - i));
    api.pages[('mine', 16)] = api.page([15, 14]);
    await _openPaged(tester, api, savedOnly: false);
    await _tapMore(tester);
    await tester.pumpAndSettle();
    expect(api.requests, [('mine', null), ('mine', 16)]);
    expect(_row(14), findsOneWidget);
    expect(_more, findsNothing);
  });

  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.6)]) {
    testWidgets('FD-10 saved item opens real id at $width px', (tester) async {
      final api = _PostsApi();
      final opened = <int>[];
      await _open(
        tester,
        api,
        savedOnly: true,
        width: width,
        scale: scale,
        onOpen: opened.add,
      );
      expect(api.requests, ['GET /api/posts?scope=saved&limit=15']);
      final row = find.byKey(const ValueKey('profile-post-401'));
      final image = find.byKey(const ValueKey('saved-post-thumbnail-401'));
      expect(tester.getSize(image), const Size.square(54));
      expect(
        find.descendant(of: row, matching: find.text('Fixture Author')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: row,
          matching: find.text('Bài viết đã lưu để đọc lại'),
        ),
        findsOneWidget,
      );
      await tester.tap(row);
      expect(opened, [401]);
    });
  }

  testWidgets('FD-10 previews the first available image, not a video URL', (
    tester,
  ) async {
    await _open(
      tester,
      _PostsApi(includeMedia: true),
      savedOnly: true,
      width: 390,
      scale: 1,
      onOpen: (_) {},
    );
    final thumb = find.byKey(const ValueKey('saved-post-thumbnail-401'));
    final preview = tester.widget<FeedAttachmentImage>(
      find.descendant(of: thumb, matching: find.byType(FeedAttachmentImage)),
    );
    expect(preview.attachment['url'], 'https://fixture.invalid/photo.png');
    expect(preview.fit, BoxFit.cover);
  });

  testWidgets('FD-10 leaves the regular profile timeline on full cards', (
    tester,
  ) async {
    final api = _PostsApi();
    await _open(
      tester,
      api,
      savedOnly: false,
      width: 390,
      scale: 1,
      onOpen: (_) {},
    );
    expect(api.requests, ['GET /api/posts?scope=mine&limit=15']);
    expect(
      find.byKey(const ValueKey('saved-post-thumbnail-401')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('profile-post-401')), findsOneWidget);
  });

  for (final includeValid in [false, true]) {
    testWidgets(
      'FD-10 ignores saved rows with bad ids (valid: $includeValid)',
      (tester) async {
        final api = _PostsApi(
          includeValid: includeValid,
          malformed: const [
            {'content': 'missing-id fixture'},
            {'id': '401', 'content': 'string-id fixture'},
            {'id': 401.7, 'content': 'fractional-id fixture'},
            {'id': 0, 'content': 'zero-id fixture'},
          ],
        );
        final opened = <int>[];
        await _open(
          tester,
          api,
          savedOnly: true,
          width: 320,
          scale: 1.6,
          onOpen: opened.add,
        );
        expect(tester.takeException(), isNull);
        for (final label in [
          'missing-id fixture',
          'string-id fixture',
          'fractional-id fixture',
          'zero-id fixture',
        ]) {
          expect(find.text(label), findsNothing);
        }
        expect(api.requests, ['GET /api/posts?scope=saved&limit=15']);
        final valid = find.byKey(const ValueKey('profile-post-401'));
        if (includeValid) {
          expect(valid, findsOneWidget);
          await tester.tap(valid);
          expect(opened, [401]);
        } else {
          expect(valid, findsNothing);
          expect(find.text('Chưa có bài viết đã lưu.'), findsOneWidget);
          expect(opened, isEmpty);
        }
      },
    );
  }

  for (final ownImage in [false, true]) {
    testWidgets(
      'FD-10 saved repost uses an authorized preview (own: $ownImage)',
      (tester) async {
        final api = _PostsApi(
          includeMedia: ownImage,
          includeOriginalMedia: true,
        );
        final opened = <int>[];
        await _open(
          tester,
          api,
          savedOnly: true,
          width: 320,
          scale: 1.6,
          onOpen: opened.add,
        );
        final thumb = find.byKey(const ValueKey('saved-post-thumbnail-401'));
        final preview = tester.widget<FeedAttachmentImage>(
          find.descendant(
            of: thumb,
            matching: find.byType(FeedAttachmentImage),
          ),
        );
        expect(
          preview.attachment['url'],
          ownImage
              ? 'https://fixture.invalid/photo.png'
              : 'https://fixture.invalid/original.png',
        );
        expect(preview.fit, BoxFit.cover);
        await tester.tap(find.byKey(const ValueKey('profile-post-401')));
        expect(opened, [401]);
        expect(api.requests, ['GET /api/posts?scope=saved&limit=15']);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
