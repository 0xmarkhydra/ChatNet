import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import '../data/story_music_source.dart';

class StoryAudioController {
  StoryAudioController({
    required this.source,
    required this.trackId,
    required this.start,
    required this.duration,
    AudioPlayer? player,
    this.onError,
  }) : player = player ?? AudioPlayer();

  final StoryMusicSource source;
  final String trackId;
  final double start, duration;
  final AudioPlayer player;
  final void Function()? onError;
  bool _disposed = false, _ready = false, _playing = false, _desired = false;
  bool _correcting = false, _resuming = false, _resumeInterrupted = false;
  bool _ended = false;
  bool failed = false;
  Duration _elapsed = Duration.zero;
  Future<void>? _preparing, _operation, _stopping, _failurePause;
  StreamSubscription<Duration>? _positions;
  StreamSubscription<void>? _completion;

  Future<void> prepare() => _preparing ??= _prepare();

  Future<void> _prepare() async {
    try {
      final url = await source.resolve(trackId);
      if (_disposed) return;
      await player
          .setSource(UrlSource(url.toString()))
          .timeout(const Duration(seconds: 8));
      if (_disposed) return;
      _positions = player.onPositionChanged.listen(
        _onPosition,
        onError: (_) {
          _fail();
        },
      );
      _completion = player.onPlayerComplete.listen((_) {
        _ended = true;
        _playing = false;
      }, onError: (_) => _fail());
      _ready = true;
      _sync();
    } catch (_) {
      _fail();
    }
  }

  void _onPosition(Duration position) {
    if (_disposed ||
        !_playing ||
        !_desired ||
        failed ||
        _operation != null ||
        _stopping != null) {
      return;
    }
    final target = Duration(microseconds: (start * 1000000).round()) + _elapsed;
    if ((position - target).abs() <= const Duration(milliseconds: 350)) return;
    _correcting = true;
    _operation = _correctPosition(target);
  }

  Future<void> _correctPosition(Duration target) async {
    try {
      await player.seek(target).timeout(const Duration(seconds: 8));
    } catch (_) {
      _fail();
    } finally {
      _correcting = false;
      _operation = null;
      _sync();
    }
  }

  void update({required bool playing, required Duration elapsed}) {
    if (_disposed) return;
    _elapsed = elapsed;
    _desired =
        !_ended && playing && elapsed.inMicroseconds < duration * 1000000;
    if (!_desired &&
        ((_playing && _correcting) || _resuming) &&
        _stopping == null) {
      if (_resuming) _resumeInterrupted = true;
      _stopping = _stopDuringOperation();
    }
    _sync();
  }

  Future<void> _stopDuringOperation() async {
    try {
      await player.pause().timeout(const Duration(seconds: 8));
      _playing = false;
    } catch (_) {
      _fail();
    } finally {
      _stopping = null;
      _sync();
    }
  }

  void _sync() {
    if (_disposed ||
        !_ready ||
        _ended ||
        failed ||
        _operation != null ||
        _stopping != null ||
        _desired == _playing) {
      return;
    }
    _operation = _apply();
  }

  Future<void> _apply() async {
    try {
      if (_desired) {
        final sought = _elapsed;
        await player
            .seek(Duration(microseconds: (start * 1000000).round()) + sought)
            .timeout(const Duration(seconds: 8));
        if (_disposed || _ended || !_desired) return;
        if ((_elapsed - sought).abs() > const Duration(milliseconds: 350)) {
          await player
              .seek(
                Duration(microseconds: (start * 1000000).round()) + _elapsed,
              )
              .timeout(const Duration(seconds: 8));
          if (_disposed || _ended || !_desired) return;
        }
        _resuming = true;
        _resumeInterrupted = false;
        try {
          await player.resume().timeout(const Duration(seconds: 8));
        } finally {
          _resuming = false;
        }
        if (_disposed || !_desired || _resumeInterrupted) {
          await player.pause().timeout(const Duration(seconds: 8));
          _playing = false;
        } else {
          _playing = true;
        }
      } else {
        await player.pause().timeout(const Duration(seconds: 8));
        _playing = false;
      }
    } catch (_) {
      _fail();
    } finally {
      _operation = null;
      _sync();
    }
  }

  void _fail() {
    if (_disposed || failed) return;
    failed = true;
    _desired = false;
    if (_ready) {
      _failurePause = player
          .pause()
          .timeout(const Duration(seconds: 8))
          .catchError((Object _) {});
    }
    onError?.call();
  }

  Future<void> dispose() async {
    update(playing: false, elapsed: _elapsed);
    _disposed = true;
    await _positions?.cancel();
    await _completion?.cancel();
    await _preparing;
    await _operation;
    await _stopping;
    await _failurePause;
    await player.dispose();
  }
}
