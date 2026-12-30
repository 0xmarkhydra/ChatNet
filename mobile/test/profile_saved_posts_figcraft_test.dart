import 'package:soco/core/theme/sovo_palette.g.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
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
  _PostsApi api, {
  required bool savedOnly,
  required double width,
  required double scale,
  required ValueChanged<int> onOpen,
  bool dark = false,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? buildSocoDarkTheme() : null,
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

class _DeferredScopeApi extends DemoApi {
  final requests = <String>[];
  final pages = <String, Completer<List<Json>>>{};

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    final scope = Uri.parse(path).queryParameters['scope']!;
    requests.add(scope);
    return (pages[scope] = Completer<List<Json>>()).future;
  }
}

void main() {
  for (final forceRefresh in [false, true]) {
    testWidgets(
      'SOC-013 saved response cannot replace personal posts ($forceRefresh)',
      (tester) async {
        final api = _DeferredScopeApi();
        addTearDown(api.dispose);
        Widget page(bool saved) => MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ProfileTimeline(
                api: api,
                savedOnly: saved,
                refreshRequest: !saved && forceRefresh ? 1 : 0,
                username: 'reader',
                displayName: 'Reader',
                bio: '',
                city: '',
                email: '',
                onOpenPost: (_) {},
              ),
            ),
          ),
        );

        await tester.pumpWidget(page(true));
        expect(api.requests, ['saved']);
        await tester.pumpWidget(page(false));
        expect(api.requests, ['saved', 'mine']);
        api.pages['mine']!.complete([
          {'id': 501, 'author': 'reader', 'content': 'Current personal post'},
        ]);
        await tester.pumpAndSettle();
        expect(find.text('Current personal post'), findsOneWidget);

        api.pages['saved']!.complete([
          {'id': 401, 'author': 'friend', 'content': 'Delayed saved post'},
        ]);
        await tester.pumpAndSettle();
        expect(find.text('Current personal post'), findsOneWidget);
        expect(find.text('Delayed saved post'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('DM-14 saved posts use OLED surfaces and open the same record', (
    tester,
  ) async {
    final opened = <int>[];
    final api = _PostsApi();
    addTearDown(api.dispose);
    await _open(
      tester,
      api,
      savedOnly: true,
      width: 320,
      scale: 1.6,
      dark: true,
      onOpen: opened.add,
    );
    final timeline = tester.widget<Container>(
      find.byKey(const ValueKey('profile-timeline')),
    );
    final post = find.byKey(const ValueKey('profile-post-401'));
    final card = tester.widget<Card>(
      find.ancestor(of: post, matching: find.byType(Card)).first,
    );
    final author = tester.widget<Text>(find.text('Fixture Author'));
    expect(timeline.color, SovoDark.bg);
    expect(card.color, SovoDark.surface);
    expect(author.style?.color, SovoDark.text2);
    await tester.tap(post);
    expect(opened, [401]);
    expect(tester.takeException(), isNull);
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
