import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/media_viewer.dart';
import 'package:soco/localization.dart';
import 'package:soco/features/feed/presentation/widgets/feed_post_media.dart';
import 'package:soco/features/feed/presentation/widgets/feed_video_preview.dart';
import 'package:soco/features/feed/presentation/widgets/feed_video_engagement_bar.dart';
import 'package:video_player/video_player.dart';

class FakeVideo extends VideoPlayerController {
  FakeVideo() : super.networkUrl(Uri.parse('https://example.test/video.mp4'));
  bool disposed = false;
  @override
  Future<void> initialize() async {
    value = const VideoPlayerValue(
      duration: Duration(seconds: 20),
      size: Size(640, 360),
      isInitialized: true,
    );
  }

  @override
  Future<void> play() async {
    value = value.copyWith(isPlaying: true, isCompleted: false);
  }

  @override
  Future<void> pause() async {
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    value = value.copyWith(position: position);
  }

  void complete() {
    value = value.copyWith(
      position: value.duration,
      isPlaying: false,
      isCompleted: true,
    );
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await super.dispose();
  }
}

void main() {
  testWidgets(
    'video controls have local labels for all five supported locales',
    (tester) async {
      const expected = {
        'vi': ['Phát', 'Đóng', 'Thích', 'Chia sẻ'],
        'en': ['Play', 'Close', 'Like', 'Share'],
        'zh': ['播放', '关闭', '点赞', '分享'],
        'ja': ['再生', '閉じる', 'いいね', '共有'],
        'ko': ['재생', '닫기', '좋아요', '공유'],
      };
      for (final entry in expected.entries) {
        await tester.pumpWidget(
          MaterialApp(
            home: UiTranslations(
              messages: const {},
              locale: entry.key,
              child: Builder(
                builder: (context) => Text(
                  [
                    for (final key in [
                      'media.play',
                      'media.close',
                      'media.like',
                      'media.share',
                    ])
                      tr(context, key),
                  ].join('|'),
                ),
              ),
            ),
          ),
        );
        expect(find.text(entry.value.join('|')), findsOneWidget);
      }
    },
  );

  const toggle = ValueKey('video-viewer-toggle');
  const controls = ValueKey('video-viewer-controls');

  Future<void> openViewer(
    WidgetTester tester,
    FakeVideo video, {
    ValueChanged<String?>? onResult,
    Widget Function(ValueChanged<String>)? buildActions,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return TextButton(
                onPressed: () async {
                  final result = await showGeneralDialog<String>(
                    context: context,
                    pageBuilder: (_, _, _) => Dialog.fullscreen(
                      child: AttachmentView(
                        attachment: const {
                          'kind': 'video',
                          'url': 'https://example.test/video.mp4',
                        },
                        fullscreenVideo: true,
                        createVideoController: (_) => video,
                        buildActions:
                            buildActions ??
                            (close) => TextButton(
                              key: const ValueKey('viewer-action'),
                              onPressed: () => close('share'),
                              child: const Text('Action'),
                            ),
                      ),
                    ),
                  );
                  onResult?.call(result);
                },
                child: const Text('Open'),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  double opacity(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(
        find.ancestor(
          of: find.byKey(controls),
          matching: find.byType(AnimatedOpacity),
        ),
      )
      .opacity;

  testWidgets('controls start hidden, show on tap, and hide after inactivity', (
    tester,
  ) async {
    final video = FakeVideo();
    await openViewer(tester, video);
    expect(video.value.isPlaying, isTrue);
    expect(opacity(tester), 0);
    await tester.tap(find.byKey(toggle));
    await tester.pump(const Duration(milliseconds: 200));
    expect(opacity(tester), 1);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 200));
    expect(opacity(tester), 0);
    expect(find.byType(AttachmentView), findsOneWidget);
    video.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AttachmentView), findsNothing);
    expect(find.text('Open'), findsOneWidget);
    expect(video.disposed, isTrue);
  });

  testWidgets(
    'scrubbing holds controls visible and pause does not close viewer',
    (tester) async {
      final video = FakeVideo();
      await openViewer(tester, video);
      await tester.tap(find.byKey(toggle));
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(VideoProgressIndicator)),
      );
      await tester.pump(const Duration(seconds: 4));
      expect(opacity(tester), 1);
      await gesture.up();
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 200));
      expect(opacity(tester), 0);
      await video.pause();
      await tester.pumpAndSettle();
      expect(find.byType(AttachmentView), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(video.disposed, isTrue);
    },
  );

  testWidgets('action and completion do not pop the underlying route twice', (
    tester,
  ) async {
    final video = FakeVideo();
    final results = <String?>[];
    await openViewer(tester, video, onResult: results.add);
    await tester.tap(find.byKey(toggle));
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('viewer-action'))),
    );
    video.complete();
    await tester.pump();
    expect(find.byType(AttachmentView), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(results, ['share']);
    expect(find.text('Open'), findsOneWidget);
    expect(video.disposed, isTrue);
  });

  testWidgets('FD-02 video actions keep true counts and viewer callbacks', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.textScaleFactorTestValue = 1.35;
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
    final video = FakeVideo();
    final results = <String?>[];
    var likes = 0;
    await openViewer(
      tester,
      video,
      onResult: results.add,
      buildActions: (close) => FeedVideoEngagementBar(
        post: const {
          'likes': 8,
          'myReaction': '❤️',
          'commentCount': 3,
          'repostCount': 2,
        },
        onLike: () => likes++,
        onAction: close,
      ),
    );
    await tester.tap(find.byKey(toggle));
    await tester.pumpAndSettle();
    Finder action(String name) => find.byKey(ValueKey('video-action-$name'));
    for (final name in ['like', 'comment', 'repost', 'share']) {
      expect(action(name).hitTestable(), findsOneWidget);
      expect(tester.getSize(action(name)).width, greaterThanOrEqualTo(44));
      expect(tester.getSize(action(name)).height, greaterThanOrEqualTo(44));
    }
    for (final (name, count) in [
      ('like', '8'),
      ('comment', '3'),
      ('repost', '2'),
    ]) {
      expect(
        find.descendant(of: action(name), matching: find.text(count)),
        findsOneWidget,
      );
    }
    await tester.tap(action('like'));
    await tester.pumpAndSettle();
    expect(likes, 1);
    expect(results, isEmpty);
    expect(find.byType(AttachmentView), findsOneWidget);
    await tester.tap(action('comment'));
    await tester.pumpAndSettle();
    expect(results, ['comment']);
    expect(video.disposed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('FD-02 quick repost keeps only its existing viewer actions', (
    tester,
  ) async {
    final actions = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FeedVideoEngagementBar(
            post: const {
              'repostKind': 'quick',
              'likes': 81,
              'commentCount': 71,
            },
            onLike: null,
            onAction: actions.add,
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('video-action-like')), findsNothing);
    expect(find.byKey(const ValueKey('video-action-comment')), findsNothing);
    expect(find.text('81'), findsNothing);
    expect(find.text('71'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('video-action-repost')));
    await tester.tap(find.byKey(const ValueKey('video-action-share')));
    expect(actions, ['repost', 'share']);
  });

  testWidgets('FD-02 preview opens the corresponding Feed video', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Unparseable fixture URLs exercise routing without starting a platform player.
    const firstUrl = 'http://[invalid-first';
    const secondUrl = 'http://[invalid-second';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FeedPostMedia(
            items: [
              {'kind': 'video', 'url': firstUrl},
              {'kind': 'video', 'url': secondUrl},
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final semantics = tester.ensureSemantics();
    try {
      expect(find.bySemanticsLabel('Phát'), findsWidgets);
    } finally {
      semantics.dispose();
    }
    final second = find.byKey(const ValueKey('feed-media-1'));
    await Scrollable.ensureVisible(tester.element(second));
    await tester.pumpAndSettle();
    final badge = find.descendant(
      of: second,
      matching: find.byKey(const ValueKey('feed-video-preview-badge')),
    );
    expect(tester.getSize(badge), const Size.square(44));
    await tester.tap(badge.hitTestable());
    await tester.pumpAndSettle();
    final viewer = tester.widget<AttachmentView>(find.byType(AttachmentView));
    expect(viewer.fullscreenVideo, isTrue);
    expect(viewer.attachment['url'], secondUrl);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AttachmentView), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'feed preview budget is three and queued preview starts after disposal',
    (tester) async {
      final videos = <FakeVideo>[];
      Widget previews(List<int> ids) => MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              for (final id in ids)
                SizedBox(
                  key: ValueKey(id),
                  width: 100,
                  height: 60,
                  child: FeedVideoPreview(
                    url: 'https://example.test/$id.mp4',
                    createVideoController: (_) {
                      final video = FakeVideo();
                      videos.add(video);
                      return video;
                    },
                  ),
                ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(previews([1, 2, 3, 4, 5]));
      await tester.pumpAndSettle();
      expect(videos.length, 3);
      final badges = find.byKey(const ValueKey('feed-video-preview-badge'));
      expect(badges, findsNWidgets(5));
      expect(tester.getSize(badges.last), const Size.square(44));
      expect(find.text('0:20'), findsNWidgets(3));
      await tester.pumpWidget(previews([2, 3, 4, 5]));
      await tester.pumpAndSettle();
      expect(videos.length, 4);
      expect(videos.where((video) => !video.disposed).length, 3);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(videos.every((video) => video.disposed), isTrue);
    },
  );
}
