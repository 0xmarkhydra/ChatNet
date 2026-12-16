import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_post_detail.dart';
import 'package:soco/features/feed/presentation/widgets/feed_post_author_line.dart';
import 'package:soco/localization.dart';
import 'package:soco/models/feed_models.dart';
import 'package:soco/presentation/feed_list_presenter.dart';

Future<void> openFeed(WidgetTester tester, DemoApi api) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('nav-feed')));
  await tester.pumpAndSettle();
}

Future<void> scrollToPostActions(WidgetTester tester) async {
  await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -540));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('ordinary post header fits long time with enlarged text', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: const Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 160,
              child: FeedPostAuthorLine(
                name: 'Nguyễn Hoàng Minh Anh',
                time: '12 tháng trước',
                post: {},
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('SNAP hint follows the selected UI language', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      for (final (locale, hint) in [
        ('vi', 'Chụp trực tiếp bằng camera SOVO'),
        ('en', 'Captured with SOVO camera'),
        ('zh', '使用 SOVO 相机拍摄'),
        ('ja', 'SOVO カメラで撮影'),
        ('ko', 'SOVO 카메라로 촬영'),
      ]) {
        await tester.pumpWidget(
          UiTranslations(
            locale: locale,
            messages: const {},
            child: const MaterialApp(
              home: Scaffold(
                body: FeedPostAuthorLine(
                  name: 'Linh',
                  time: '1h',
                  post: {
                    'visibility': 'public',
                    'createdAt': '2026-12-04T09:00:00Z',
                    'photoSource': 'camera',
                    'cameraCapturedAt': '2026-12-04T08:59:45Z',
                    'attachments': [
                      {'kind': 'image'},
                    ],
                  },
                ),
              ),
            ),
          ),
        );
        expect(find.byTooltip(hint), findsOneWidget, reason: locale);
        expect(
          find.bySemanticsLabel('SNAP · $hint'),
          findsOneWidget,
          reason: locale,
        );
      }
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('SNAP fits a narrow header with enlarged text', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: const Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 160,
              child: FeedPostAuthorLine(
                name: 'Nguyễn Hoàng Minh Anh',
                time: '12 tháng trước',
                post: {
                  'visibility': 'public',
                  'createdAt': '2026-12-04T09:00:00Z',
                  'photoSource': 'camera',
                  'cameraCapturedAt': '2026-12-04T08:59:45Z',
                  'attachments': [
                    {'kind': 'image'},
                  ],
                },
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('SNAP'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('posts without SNAP retain available header space', (
    tester,
  ) async {
    for (final (name, time) in [
      ('Nguyễn Hoàng An', '1h'),
      ('An', '12 tháng trước'),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 260,
                child: FeedPostAuthorLine(
                  name: name,
                  time: time,
                  post: const {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        tester.renderObject<RenderParagraph>(find.text(name)).didExceedMaxLines,
        isFalse,
      );
      expect(
        tester.renderObject<RenderParagraph>(find.text(time)).didExceedMaxLines,
        isFalse,
      );
    }
  });

  testWidgets('SNAP leaves time visible when the name is short', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 320,
              child: FeedPostAuthorLine(
                name: 'An',
                time: '12 tháng trước',
                post: {
                  'visibility': 'public',
                  'createdAt': '2026-12-04T09:00:00Z',
                  'photoSource': 'camera',
                  'cameraCapturedAt': '2026-12-04T08:59:45Z',
                  'attachments': [
                    {'kind': 'image'},
                  ],
                },
              ),
            ),
          ),
        ),
      ),
    );
    expect(
      tester
          .renderObject<RenderParagraph>(find.text('12 tháng trước'))
          .didExceedMaxLines,
      isFalse,
    );
  });

  testWidgets('camera SNAP survives feed loading and appears in detail', (
    tester,
  ) async {
    final api = DemoApi();
    api.posts.first.addAll({
      'visibility': 'public',
      'createdAt': '2026-12-04T09:00:00Z',
      'photoSource': 'camera',
      'cameraCapturedAt': '2026-12-04T08:59:45Z',
    });
    await openFeed(tester, api);
    expect(find.text('SNAP'), findsOneWidget);
    final comment = find.byKey(const ValueKey('feed-post-comment-1'));
    await tester.ensureVisible(comment);
    await tester.tap(comment);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('post-detail-author')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(FeedPostDetail),
        matching: find.text('SNAP'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('SNAP follows web eligibility and capture-time boundaries', (
    tester,
  ) async {
    const image = {'kind': 'image', 'name': 'photo'};
    final cases = <(String, Map<String, dynamic>, bool)>[
      (
        'exactly 15 seconds after publication',
        {'cameraCapturedAt': '2026-12-04T09:00:15Z'},
        true,
      ),
      (
        'web timestamp precision rounds down to milliseconds',
        {'cameraCapturedAt': '2026-12-04T09:00:15.000999Z'},
        true,
      ),
      (
        'one millisecond beyond the allowance',
        {'cameraCapturedAt': '2026-12-04T09:00:15.001Z'},
        false,
      ),
      (
        'old captures stay marked',
        {'cameraCapturedAt': '2025-12-04T09:00:00Z'},
        true,
      ),
      ('missing capture time', {'cameraCapturedAt': null}, false),
      ('invalid capture time', {'cameraCapturedAt': 'invalid'}, false),
      ('invalid publication time', {'createdAt': 'invalid'}, false),
      ('library source', {'photoSource': 'library'}, false),
      ('missing source', {'photoSource': null}, false),
      ('friends audience', {'visibility': 'friends'}, false),
      ('private audience', {'visibility': 'private'}, false),
      ('missing audience', {'visibility': null}, false),
      ('community post', {'communityId': 3}, false),
      ('zero community id is falsy on the web', {'communityId': 0}, true),
      ('no media', {'attachments': <Map<String, dynamic>>[]}, false),
      (
        'two images',
        {
          'attachments': [image, image],
        },
        false,
      ),
      (
        'video',
        {
          'attachments': [
            {'kind': 'video', 'name': 'clip'},
          ],
        },
        false,
      ),
      (
        'malformed media',
        {
          'attachments': [null],
        },
        false,
      ),
    ];
    for (final (description, overrides, expected) in cases) {
      final post = <String, dynamic>{
        'visibility': 'public',
        'createdAt': '2026-12-04T09:00:00Z',
        'photoSource': 'camera',
        'cameraCapturedAt': '2026-12-04T08:59:45Z',
        'attachments': [image],
        ...overrides,
      };
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FeedPostAuthorLine(name: 'Linh', time: '1h', post: post),
          ),
        ),
      );
      expect(
        find.text('SNAP'),
        expected ? findsOneWidget : findsNothing,
        reason: description,
      );
    }
  });

  test('feed transport retains PWA repost metadata and comment likes', () {
    final item = FeedPost.fromJson({
      'id': 12,
      'author': 'linh',
      'content': '',
      'likes': 0,
      'liked': false,
      'comments': [
        {
          'id': 5,
          'author': 'alex',
          'content': 'Tuyệt!',
          'createdAt': '2026-11-18T10:00:00Z',
          'liked': true,
        },
      ],
      'createdAt': '2026-11-18T10:00:00Z',
      'repostKind': 'quick',
      'originalPost': {'id': 3, 'author': 'alex', 'content': 'Bài gốc'},
      'repostCount': 2,
      'myRepostId': 17,
    });
    expect(item.repostKind, 'quick');
    expect(item.originalPost?['id'], 3);
    expect(item.myRepostId, 17);
    expect(item.repostCount, 2);
    expect(item.comments.single.liked, true);
    final copy = FeedPost.fromJson(item.toJson());
    expect(copy.originalPost?['content'], 'Bài gốc');
    expect(copy.comments.single.liked, true);
    final collapsed = collapseQuickReposts([
      item.toJson(),
      {...item.toJson(), 'id': 3, 'repostKind': null, 'originalPost': null},
      {...item.toJson(), 'id': 99, 'repostKind': 'quote'},
    ]);
    expect(collapsed.length, 3);
  });

  test('story transport supports image and text story variants', () {
    const stamp = '2026-11-19T00:00:00Z';
    final text = Story.fromJson({
      'id': 2,
      'author': 'minhanh',
      'text': 'Xin chào',
      'background': 'teal',
      'createdAt': stamp,
      'expiresAt': stamp,
    });
    expect(text.attachment, isNull);
    expect(Story.fromJson(text.toJson()).text, 'Xin chào');
    expect(Story.fromJson(text.toJson()).background, 'teal');
  });

  testWidgets('story editor chooses text, publishes and opens text viewer', (
    tester,
  ) async {
    final api = DemoApi();
    await openFeed(tester, api);
    await tester.tap(find.byKey(const ValueKey('story-create-card')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('story-text-choice')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('story-text-choice')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('story-text-input')),
      'Tin mới từ Flutter',
    );
    await tester.tap(find.byKey(const ValueKey('story-color-teal')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('story-text-preview')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('story-text-publish')));
    await tester.pumpAndSettle();

    expect(api.stories.first['text'], 'Tin mới từ Flutter');
    expect(api.stories.first['background'], 'teal');
    await tester.tap(find.byKey(const ValueKey('story-group-minhanh')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('feed-text-story-viewer')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('feed-story-viewer-close')));
    await tester.pumpAndSettle();
  });

  testWidgets('post share can publish a quick repost with original preview', (
    tester,
  ) async {
    final api = DemoApi();
    await openFeed(tester, api);
    await scrollToPostActions(tester);
    final share = find.byKey(const ValueKey('feed-post-share-1'));
    await tester.ensureVisible(share);
    await tester.tap(share);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('feed-repost-quick')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('feed-repost-quick')));
    await tester.pumpAndSettle();
    expect(api.posts.first['repostKind'], 'quick');
    expect((api.posts.first['originalPost'] as Map)['id'], 1);
    expect(find.text('Đã đăng lại'), findsWidgets);
    expect(
      find.byKey(ValueKey('feed-original-post-${api.posts.first['id']}')),
      findsOneWidget,
    );
  });

  testWidgets('quoted repost keeps the original post visible as a preview', (
    tester,
  ) async {
    final api = DemoApi();
    await openFeed(tester, api);
    await scrollToPostActions(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('feed-post-share-1')));
    await tester.tap(find.byKey(const ValueKey('feed-post-share-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feed-repost-quote')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('feed-repost-quote-input')),
      'Bài viết rất hữu ích!',
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('feed-repost-quote-send')),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.byKey(const ValueKey('feed-repost-quote-send')));
    await tester.pumpAndSettle();
    expect(
      api.posts.first['repostKind'],
      'quote',
      reason:
          'Saved posts: ${api.posts.map((p) => '${p['id']}:${p['repostKind']}').join(',')}; error: ${find.textContaining('Không thể').evaluate().length}',
    );
    expect(api.posts.first['content'], 'Bài viết rất hữu ích!');
    expect((api.posts.first['originalPost'] as Map)['id'], 1);
    expect(
      find.byKey(ValueKey('feed-original-post-${api.posts.first['id']}')),
      findsOneWidget,
    );
  });

  testWidgets('post detail allows liking and unliking a comment', (
    tester,
  ) async {
    final api = DemoApi();
    await openFeed(tester, api);
    await scrollToPostActions(tester);
    final post = find.byKey(const ValueKey('feed-post-1'));
    await tester.ensureVisible(post);
    await tester.tap(
      find
          .descendant(
            of: post,
            matching: find.byKey(const ValueKey('feed-post-comment-1')),
          )
          .first,
    );
    await tester.pumpAndSettle();
    final like = find.byKey(const ValueKey('post-comment-like-1'));
    expect(like, findsOneWidget);
    await tester.ensureVisible(like);
    await tester.pumpAndSettle();
    expect(like.hitTestable(), findsOneWidget);
    await tester.tap(like);
    await tester.pumpAndSettle();
    expect((api.posts.first['comments'] as List).first['liked'], true);
    await tester.tap(like);
    await tester.pumpAndSettle();
    expect((api.posts.first['comments'] as List).first['liked'], false);
    await tester.tap(find.byKey(const ValueKey('close-post-detail')));
    await tester.pumpAndSettle();
  });

  testWidgets('community header toggles native list and restores newsfeed', (
    tester,
  ) async {
    await openFeed(tester, DemoApi());
    await tester.tap(find.byKey(const ValueKey('feed-communities-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('feed-community-1')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('feed-communities-search')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('feed-composer-open')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('feed-communities-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('feed-community-1')), findsNothing);
    expect(find.byKey(const ValueKey('feed-composer-open')), findsOneWidget);
  });

  testWidgets('community list navigates to group messages', (tester) async {
    await openFeed(tester, DemoApi());
    await tester.tap(find.byKey(const ValueKey('feed-communities-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feed-community-1')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('feed-community-1')), findsNothing);
    expect(find.text('Sovo Design Team'), findsWidgets);
  });

  testWidgets('community search filters names and resets on reopening', (
    tester,
  ) async {
    await openFeed(tester, DemoApi());
    await tester.tap(find.byKey(const ValueKey('feed-communities-toggle')));
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('feed-communities-search'));
    expect(search, findsOneWidget);
    await tester.enterText(search, '  DESIGN  ');
    await tester.pump();
    expect(find.byKey(const ValueKey('feed-community-1')), findsOneWidget);
    await tester.enterText(search, 'missing');
    await tester.pump();
    expect(find.byKey(const ValueKey('feed-community-1')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('feed-communities-back')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feed-communities-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('feed-community-1')), findsOneWidget);
  });

  testWidgets('quick repost can be undone without deleting original', (
    tester,
  ) async {
    final api = DemoApi();
    await openFeed(tester, api);
    await scrollToPostActions(tester);
    final sourceShare = find.byKey(const ValueKey('feed-post-share-1'));
    await tester.ensureVisible(sourceShare);
    await tester.tap(sourceShare);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feed-repost-quick')));
    await tester.pumpAndSettle();
    expect(api.posts.first['repostKind'], 'quick');
    final quickId = api.posts.first['id'];
    final options = find.byKey(ValueKey('feed-post-options-$quickId'));
    await tester.ensureVisible(options);
    // The system app bar overlays the first few pixels of a scrolled post.
    // Give the new repost enough room below the header before tapping.
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, 210),
    );
    await tester.pumpAndSettle();
    await tester.tap(options);
    await tester.pumpAndSettle();
    expect(find.text('Bỏ đăng lại'), findsOneWidget);
    await tester.tap(find.text('Bỏ đăng lại'));
    await tester.pumpAndSettle();
    expect(find.text('Bài viết gốc sẽ không bị xóa.'), findsOneWidget);
    await tester.tap(find.text('Bỏ đăng lại'));
    await tester.pumpAndSettle();
    expect(api.posts.where((post) => post['repostKind'] == 'quick'), isEmpty);
    expect(api.posts.any((post) => post['id'] == 1), true);
    // Repost removal refreshes FeedNotifier + optional Story data.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  testWidgets('share-to-chat sends the canonical post link to selected room', (
    tester,
  ) async {
    final api = DemoApi();
    await openFeed(tester, api);
    await scrollToPostActions(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('feed-post-share-1')));
    await tester.tap(find.byKey(const ValueKey('feed-post-share-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feed-share-to-chat')));
    await tester.pumpAndSettle();
    final room = find.byKey(const ValueKey('feed-share-chat-2'));
    await tester.ensureVisible(room);
    await tester.tap(room);
    await tester.pumpAndSettle();
    expect(
      api.messages[2]!.last['text'],
      'https://chat.codelocal.cloud/Linh%20Nguy%E1%BB%85n/post/1?ref=share',
    );
  });
}
