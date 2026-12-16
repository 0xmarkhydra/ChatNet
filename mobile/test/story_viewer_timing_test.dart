import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_story_viewer.dart';
import 'package:soco/localization.dart';
import 'package:video_player/video_player.dart';

class FakeStoryVideo extends VideoPlayerController {
  FakeStoryVideo()
    : super.networkUrl(Uri.parse('https://example.test/video.mp4'));

  @override
  Future<void> initialize() async {
    value = const VideoPlayerValue(
      duration: Duration(seconds: 20),
      size: Size(640, 360),
      isInitialized: true,
    );
  }

  @override
  Future<void> setVolume(double volume) async {
    value = value.copyWith(volume: volume);
  }

  @override
  Future<void> play() async => value = value.copyWith(isPlaying: true);

  @override
  Future<void> pause() async => value = value.copyWith(isPlaying: false);
}

void main() {
  testWidgets('video sound choice persists when advancing to another story', (
    tester,
  ) async {
    final first = FakeStoryVideo();
    final second = FakeStoryVideo();
    await tester.pumpWidget(
      MaterialApp(
        home: FeedStoryViewer(
          api: DemoApi(),
          stories: const [
            {
              'id': 1,
              'author': 'minhanh',
              'attachment': {
                'kind': 'video',
                'url': 'https://example.test/1.mp4',
              },
            },
            {
              'id': 2,
              'author': 'minhanh',
              'attachment': {
                'kind': 'video',
                'url': 'https://example.test/2.mp4',
              },
              'music': {
                'provider': 'jamendo',
                'trackId': '123',
                'start': 0,
                'duration': 6,
              },
            },
          ],
          initialIndex: 0,
          onSeen: (_) {},
          onDelete: (_) {},
          onProfile: (_) {},
          createVideoController: (uri) => uri.path == '/1.mp4' ? first : second,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('story-toggle-sound')));
    await tester.pump();
    expect(first.value.volume, 1);
    first.value = first.value.copyWith(isCompleted: true);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(second.value.isInitialized, isTrue);
    expect(second.value.volume, 1);
    expect(
      find.text('Không phát được nhạc. Vui lòng thử lại.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('video sound remains available when music is not configured', (
    tester,
  ) async {
    final video = FakeStoryVideo();
    await tester.pumpWidget(
      MaterialApp(
        home: FeedStoryViewer(
          api: DemoApi(),
          stories: const [
            {
              'id': 1,
              'author': 'minhanh',
              'attachment': {
                'kind': 'video',
                'url': 'https://example.test/video.mp4',
              },
              'music': {
                'provider': 'jamendo',
                'trackId': '123',
                'start': 0,
                'duration': 6,
              },
            },
          ],
          initialIndex: 0,
          onSeen: (_) {},
          onDelete: (_) {},
          onProfile: (_) {},
          createVideoController: (_) => video,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(video.value.volume, 0);
    await tester.tap(find.byKey(const ValueKey('story-toggle-sound')));
    await tester.pump();
    expect(video.value.volume, 1);
    expect(
      find.text('Không phát được nhạc. Vui lòng thử lại.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('missing music configuration is reported in each language', (
    tester,
  ) async {
    for (final (locale, message) in [
      ('vi', 'Không phát được nhạc. Vui lòng thử lại.'),
      ('en', 'Music could not be played. Please try again.'),
      ('zh', '无法播放音乐，请重试。'),
      ('ja', '音楽を再生できません。もう一度お試しください。'),
      ('ko', '음악을 재생할 수 없습니다. 다시 시도해 주세요.'),
    ]) {
      await tester.pumpWidget(
        UiTranslations(
          locale: locale,
          messages: const {},
          child: MaterialApp(
            home: FeedStoryViewer(
              api: DemoApi(),
              stories: const [
                {
                  'id': 1,
                  'author': 'minhanh',
                  'text': 'story',
                  'music': {
                    'provider': 'jamendo',
                    'trackId': '123',
                    'start': 0,
                    'duration': 6,
                  },
                },
              ],
              initialIndex: 0,
              onSeen: (_) {},
              onDelete: (_) {},
              onProfile: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('story-toggle-sound')));
      await tester.pump();
      expect(find.text(message), findsOneWidget, reason: locale);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('story music exposes a sound control', (tester) async {
    final api = DemoApi();
    await tester.pumpWidget(
      MaterialApp(
        home: FeedStoryViewer(
          api: api,
          stories: const [
            {
              'id': 1,
              'author': 'minhanh',
              'text': 'story',
              'music': {
                'provider': 'jamendo',
                'trackId': '123',
                'start': 0,
                'duration': 6,
              },
            },
          ],
          initialIndex: 0,
          onSeen: (_) {},
          onDelete: (_) {},
          onProfile: (_) {},
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('story-toggle-sound')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('text story with music advances at the music duration', (
    tester,
  ) async {
    final api = DemoApi();
    await tester.pumpWidget(
      MaterialApp(
        home: FeedStoryViewer(
          api: api,
          stories: [
            {
              'id': 1,
              'author': 'minhanh',
              'text': 'first',
              'music': {'duration': 6},
            },
            {'id': 2, 'author': 'minhanh', 'text': 'second'},
          ],
          initialIndex: 0,
          onSeen: (_) {},
          onDelete: (_) {},
          onProfile: (_) {},
        ),
      ),
    );
    await tester.pump();
    expect(find.text('first'), findsOneWidget);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 7)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(find.text('second'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
