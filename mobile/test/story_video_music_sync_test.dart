import 'dart:async';
import 'dart:convert';

import 'package:audioplayers_platform_interface/audioplayers_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_story_viewer.dart';

import 'story_viewer_timing_test.dart' show FakeStoryVideo;

class TestAudioPlatform extends AudioplayersPlatformInterface {
  final events = StreamController<AudioEvent>.broadcast();
  final calls = <String>[];

  @override
  Future<void> create(String id) async {}
  @override
  Stream<AudioEvent> getEventStream(String id) => events.stream;
  @override
  Future<void> setSourceUrl(
    String id,
    String url, {
    bool? isLocal,
    String? mimeType,
  }) async {
    events.add(
      const AudioEvent(eventType: AudioEventType.prepared, isPrepared: true),
    );
  }

  @override
  Future<void> seek(String id, Duration position) async {
    events.add(const AudioEvent(eventType: AudioEventType.seekComplete));
  }

  @override
  Future<void> resume(String id) async => calls.add('resume');
  @override
  Future<void> pause(String id) async => calls.add('pause');
  @override
  Future<void> stop(String id) async {}
  @override
  Future<void> release(String id) async {}
  @override
  Future<void> dispose(String id) async {}
  @override
  Future<int?> getCurrentPosition(String id) async => 0;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class TestGlobalAudioPlatform implements GlobalAudioplayersPlatformInterface {
  @override
  Future<void> init() async {}
  @override
  Stream<GlobalAudioEvent> getGlobalEventStream() => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FailingVolumeVideo extends FakeStoryVideo {
  bool failMute = false;

  @override
  Future<void> setVolume(double volume) async {
    if (failMute && volume == 0) throw StateError('volume failed');
    await super.setVolume(volume);
  }
}

void main() {
  testWidgets(
    'music resumes when muting the video fails',
    (tester) async {
      final previous = AudioplayersPlatformInterface.instance;
      final previousGlobal = GlobalAudioplayersPlatformInterface.instance;
      final audio = TestAudioPlatform();
      AudioplayersPlatformInterface.instance = audio;
      GlobalAudioplayersPlatformInterface.instance = TestGlobalAudioPlatform();
      addTearDown(() async {
        AudioplayersPlatformInterface.instance = previous;
        GlobalAudioplayersPlatformInterface.instance = previousGlobal;
        await audio.events.close();
      });
      final video = FailingVolumeVideo();
      await http.runWithClient(
        () async {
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
                      'duration': 15,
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
          await tester.tap(find.byKey(const ValueKey('story-toggle-sound')));
          for (var i = 0; i < 10; i++) {
            await tester.pump();
          }
          expect(audio.calls.last, 'resume');
          video.failMute = true;
          await tester.tap(find.byKey(const ValueKey('story-toggle-sound')));
          for (var i = 0; i < 10; i++) {
            await tester.pump();
          }
          expect(video.value.volume, 1);
          expect(audio.calls.last, 'resume');
          await tester.pumpWidget(const SizedBox());
          await tester.pump();
        },
        () => MockClient(
          (_) async => http.Response(
            jsonEncode({
              'headers': {'status': 'success'},
              'results': [
                {'id': '123', 'audio': 'https://example.test/song.mp3'},
              ],
            }),
            200,
          ),
        ),
      );
    },
    skip: const String.fromEnvironment('JAMENDO_CLIENT_ID').isEmpty,
  );

  testWidgets(
    'one sound tap retries failed story music without muting the video',
    (tester) async {
      final previous = AudioplayersPlatformInterface.instance;
      final previousGlobal = GlobalAudioplayersPlatformInterface.instance;
      final audio = TestAudioPlatform();
      AudioplayersPlatformInterface.instance = audio;
      GlobalAudioplayersPlatformInterface.instance = TestGlobalAudioPlatform();
      addTearDown(() async {
        AudioplayersPlatformInterface.instance = previous;
        GlobalAudioplayersPlatformInterface.instance = previousGlobal;
        await audio.events.close();
      });
      final video = FakeStoryVideo();
      var requests = 0;
      await http.runWithClient(
        () async {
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
                      'duration': 15,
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
          await tester.tap(find.byKey(const ValueKey('story-toggle-sound')));
          for (var i = 0; i < 10; i++) {
            await tester.pump();
          }
          expect(
            find.text('Không phát được nhạc. Vui lòng thử lại.'),
            findsOneWidget,
          );
          await tester.tap(find.byKey(const ValueKey('story-toggle-sound')));
          for (var i = 0; i < 10; i++) {
            await tester.pump();
          }
          expect(video.value.volume, 1);
          expect(audio.calls, contains('resume'));
          expect(
            find.text('Không phát được nhạc. Vui lòng thử lại.'),
            findsNothing,
          );
          await tester.pumpWidget(const SizedBox());
          await tester.pump();
        },
        () => MockClient((_) async {
          if (requests++ == 0) return http.Response('', 500);
          return http.Response(
            jsonEncode({
              'headers': {'status': 'success'},
              'results': [
                {'id': '123', 'audio': 'https://example.test/song.mp3'},
              ],
            }),
            200,
          );
        }),
      );
    },
    skip: const String.fromEnvironment('JAMENDO_CLIENT_ID').isEmpty,
  );

  testWidgets(
    'story music pauses during video buffering and resumes afterwards',
    (tester) async {
      final previous = AudioplayersPlatformInterface.instance;
      final previousGlobal = GlobalAudioplayersPlatformInterface.instance;
      final audio = TestAudioPlatform();
      AudioplayersPlatformInterface.instance = audio;
      GlobalAudioplayersPlatformInterface.instance = TestGlobalAudioPlatform();
      addTearDown(() async {
        AudioplayersPlatformInterface.instance = previous;
        GlobalAudioplayersPlatformInterface.instance = previousGlobal;
        await audio.events.close();
      });
      final video = FakeStoryVideo();
      await http.runWithClient(
        () async {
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
                      'duration': 15,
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
          await tester.tap(find.byKey(const ValueKey('story-toggle-sound')));
          for (var i = 0; i < 10; i++) {
            await tester.pump();
          }
          expect(audio.calls.last, 'resume');
          video.value = video.value.copyWith(isBuffering: true);
          for (var i = 0; i < 10; i++) {
            await tester.pump();
          }
          expect(audio.calls.last, 'pause');
          video.value = video.value.copyWith(isBuffering: false);
          for (var i = 0; i < 10; i++) {
            await tester.pump();
          }
          expect(audio.calls.last, 'resume');
          await tester.pumpWidget(const SizedBox());
          await tester.pump();
        },
        () => MockClient(
          (_) async => http.Response(
            jsonEncode({
              'headers': {'status': 'success'},
              'results': [
                {'id': '123', 'audio': 'https://example.test/song.mp3'},
              ],
            }),
            200,
          ),
        ),
      );
    },
    skip: const String.fromEnvironment('JAMENDO_CLIENT_ID').isEmpty,
  );
}
