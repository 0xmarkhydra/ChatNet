import 'dart:async';
import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:soco/features/story/data/story_music_source.dart';
import 'package:soco/features/story/state/story_audio_controller.dart';

class FakePlayer implements AudioPlayer {
  final calls = <String>[];
  final positions = StreamController<Duration>.broadcast(sync: true);
  final completions = StreamController<void>.broadcast(sync: true);
  final seekStarted = Completer<void>();
  final seekGate = Completer<void>();
  final correctionStarted = Completer<void>();
  Completer<void>? correctionGate;
  Completer<void>? resumeGate;
  bool failSeek = false;

  @override
  Stream<Duration> get onPositionChanged => positions.stream;
  @override
  Stream<void> get onPlayerComplete => completions.stream;
  @override
  Future<void> setSource(Source source) async => calls.add('source');
  @override
  Future<void> seek(Duration position) async {
    calls.add('seek:${position.inSeconds}');
    if (failSeek) throw StateError('seek failed');
    if (!seekStarted.isCompleted) {
      seekStarted.complete();
      await seekGate.future;
    } else if (correctionGate != null) {
      correctionStarted.complete();
      await correctionGate!.future;
    }
  }

  @override
  Future<void> resume() async {
    calls.add('resume');
    await resumeGate?.future;
  }

  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> dispose() async {
    calls.add('dispose');
    await positions.close();
    await completions.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('pause interrupts a pending music resume', () async {
    final source = StoryMusicSource(
      clientId: 'test',
      client: MockClient(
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
    final player = FakePlayer()..resumeGate = Completer<void>();
    final audio = StoryAudioController(
      source: source,
      trackId: '123',
      start: 0,
      duration: 15,
      player: player,
    );
    audio.update(playing: true, elapsed: Duration.zero);
    await audio.prepare();
    player.seekGate.complete();
    await Future<void>.delayed(Duration.zero);
    expect(player.calls.last, 'resume');
    audio.update(playing: false, elapsed: Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(player.calls.last, 'pause');
    player.resumeGate!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(player.calls, ['source', 'seek:0', 'resume', 'pause', 'pause']);
    await audio.dispose();
    source.dispose();
  });

  test(
    'music resumes again after interruption during a pending resume',
    () async {
      final source = StoryMusicSource(
        clientId: 'test',
        client: MockClient(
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
      final player = FakePlayer()..resumeGate = Completer<void>();
      final audio = StoryAudioController(
        source: source,
        trackId: '123',
        start: 0,
        duration: 15,
        player: player,
      );
      audio.update(playing: true, elapsed: Duration.zero);
      await audio.prepare();
      player.seekGate.complete();
      await Future<void>.delayed(Duration.zero);
      audio.update(playing: false, elapsed: Duration.zero);
      await Future<void>.delayed(Duration.zero);
      audio.update(playing: true, elapsed: const Duration(seconds: 2));
      player.resumeGate!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(player.calls, [
        'source',
        'seek:0',
        'resume',
        'pause',
        'pause',
        'seek:2',
        'resume',
      ]);
      await audio.dispose();
      source.dispose();
    },
  );

  test(
    'completed music does not replay after story pause and resume',
    () async {
      final source = StoryMusicSource(
        clientId: 'test',
        client: MockClient(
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
      final player = FakePlayer();
      final audio = StoryAudioController(
        source: source,
        trackId: '123',
        start: 10,
        duration: 15,
        player: player,
      );
      audio.update(playing: true, elapsed: const Duration(seconds: 3));
      await audio.prepare();
      await player.seekStarted.future.timeout(const Duration(seconds: 1));
      player.seekGate.complete();
      await Future<void>.delayed(Duration.zero);
      player.completions.add(null);
      audio.update(playing: false, elapsed: const Duration(seconds: 5));
      await Future<void>.delayed(Duration.zero);
      audio.update(playing: true, elapsed: const Duration(seconds: 5));
      await Future<void>.delayed(Duration.zero);
      expect(player.calls.where((call) => call == 'resume'), hasLength(1));
      await audio.dispose();
      source.dispose();
    },
  );

  test('closing stops audio before a pending correction finishes', () async {
    final source = StoryMusicSource(
      clientId: 'test',
      client: MockClient(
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
    final player = FakePlayer();
    final audio = StoryAudioController(
      source: source,
      trackId: '123',
      start: 10,
      duration: 15,
      player: player,
    );
    audio.update(playing: true, elapsed: const Duration(seconds: 3));
    await audio.prepare();
    await player.seekStarted.future.timeout(const Duration(seconds: 1));
    player.seekGate.complete();
    await Future<void>.delayed(Duration.zero);
    player.correctionGate = Completer<void>();
    audio.update(playing: true, elapsed: const Duration(seconds: 8));
    player.positions.add(const Duration(seconds: 16));
    await player.correctionStarted.future.timeout(const Duration(seconds: 1));
    final closing = audio.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(player.calls.last, 'pause');
    player.correctionGate!.complete();
    await closing;
    source.dispose();
  });

  test('pause stops audio even while drift correction is pending', () async {
    final source = StoryMusicSource(
      clientId: 'test',
      client: MockClient(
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
    final player = FakePlayer();
    final audio = StoryAudioController(
      source: source,
      trackId: '123',
      start: 10,
      duration: 15,
      player: player,
    );
    audio.update(playing: true, elapsed: const Duration(seconds: 3));
    await audio.prepare();
    await player.seekStarted.future.timeout(const Duration(seconds: 1));
    player.seekGate.complete();
    await Future<void>.delayed(Duration.zero);
    player.correctionGate = Completer<void>();
    audio.update(playing: true, elapsed: const Duration(seconds: 8));
    player.positions.add(const Duration(seconds: 16));
    await player.correctionStarted.future.timeout(const Duration(seconds: 1));
    audio.update(playing: false, elapsed: const Duration(seconds: 8));
    await Future<void>.delayed(Duration.zero);
    expect(player.calls.last, 'pause');
    player.correctionGate!.complete();
    await audio.dispose();
    source.dispose();
  });

  test('stops playing when drift correction fails', () async {
    final source = StoryMusicSource(
      clientId: 'test',
      client: MockClient(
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
    final player = FakePlayer();
    final audio = StoryAudioController(
      source: source,
      trackId: '123',
      start: 10,
      duration: 15,
      player: player,
    );
    audio.update(playing: true, elapsed: const Duration(seconds: 3));
    await audio.prepare();
    await player.seekStarted.future.timeout(const Duration(seconds: 1));
    player.seekGate.complete();
    await Future<void>.delayed(Duration.zero);
    player.failSeek = true;
    audio.update(playing: true, elapsed: const Duration(seconds: 8));
    player.positions.add(const Duration(seconds: 16));
    await Future<void>.delayed(Duration.zero);
    expect(audio.failed, isTrue);
    expect(player.calls.last, 'pause');
    await audio.dispose();
    source.dispose();
  });

  test('corrects music that drifts behind an active story', () async {
    final source = StoryMusicSource(
      clientId: 'test',
      client: MockClient(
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
    final player = FakePlayer();
    final audio = StoryAudioController(
      source: source,
      trackId: '123',
      start: 10,
      duration: 15,
      player: player,
    );
    audio.update(playing: true, elapsed: const Duration(seconds: 3));
    await audio.prepare();
    await player.seekStarted.future.timeout(const Duration(seconds: 1));
    player.seekGate.complete();
    await Future<void>.delayed(Duration.zero);
    audio.update(playing: true, elapsed: const Duration(seconds: 8));
    player.positions.add(const Duration(seconds: 16));
    await Future<void>.delayed(Duration.zero);
    expect(player.calls, ['source', 'seek:13', 'resume', 'seek:18']);
    await audio.dispose();
    source.dispose();
  });

  test('slow seek catches up with the story before resuming', () async {
    final source = StoryMusicSource(
      clientId: 'test',
      client: MockClient(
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
    final player = FakePlayer();
    final audio = StoryAudioController(
      source: source,
      trackId: '123',
      start: 10,
      duration: 15,
      player: player,
    );
    audio.update(playing: true, elapsed: const Duration(seconds: 3));
    await audio.prepare();
    await player.seekStarted.future.timeout(const Duration(seconds: 1));
    audio.update(playing: true, elapsed: const Duration(seconds: 8));
    player.seekGate.complete();
    await Future<void>.delayed(Duration.zero);
    expect(player.calls, ['source', 'seek:13', 'seek:18', 'resume']);
    await audio.dispose();
    source.dispose();
  });

  test('pausing during a seek never resumes stale audio', () async {
    final source = StoryMusicSource(
      clientId: 'test',
      client: MockClient(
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
    final player = FakePlayer();
    final audio = StoryAudioController(
      source: source,
      trackId: '123',
      start: 10,
      duration: 15,
      player: player,
    );
    audio.update(playing: true, elapsed: const Duration(seconds: 3));
    await audio.prepare();
    await player.seekStarted.future.timeout(const Duration(seconds: 1));
    audio.update(playing: false, elapsed: const Duration(seconds: 3));
    player.seekGate.complete();
    await Future<void>.delayed(Duration.zero);
    expect(player.calls, contains('seek:13'));
    expect(player.calls, isNot(contains('resume')));
    await audio.dispose();
    source.dispose();
  });
}
