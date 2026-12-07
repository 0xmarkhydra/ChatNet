import 'dart:async';

import 'package:audioplayers/audioplayers.dart';

import '../../../models/feed_models.dart';
import '../data/story_music_source.dart';

/// One lease per viewed Story. Audio never gates the visual clock.
class StoryAudioController {
  StoryAudioController(this.music, this.source, this.onChanged);
  final StoryMusic music;
  final StoryMusicSource source;
  final void Function() onChanged;
  final AudioPlayer _player = AudioPlayer();
  bool _disposed = false,
      _loaded = false,
      _desired = false,
      _playing = false,
      _syncing = false;
  bool failed = false;
  bool ended = false;
  Duration _elapsed = Duration.zero;
  StreamSubscription<void>? _completion;

  Duration get duration =>
      Duration(milliseconds: (music.duration * 1000).round());
  Duration get target =>
      Duration(milliseconds: (music.start * 1000).round()) + _elapsed;

  Future<void> prepare() async {
    try {
      final url = await source.resolve(music);
      if (_disposed) return;
      await _player.setReleaseMode(ReleaseMode.stop);
      if (_disposed) return;
      await _player
          .setSource(UrlSource(url.toString()))
          .timeout(const Duration(seconds: 8));
      if (_disposed) return;
      _loaded = true;
      _completion = _player.onPlayerComplete.listen((_) {
        if (_disposed) return;
        ended = true;
        _playing = false;
        _desired = false;
        onChanged();
      });
      _sync();
    } catch (_) {
      _fail();
    }
  }

  void update({required bool playing, required Duration elapsed}) {
    if (_disposed) return;
    _elapsed = elapsed;
    if (elapsed >= duration) ended = true;
    _desired = playing && !failed && !ended;
    _sync();
  }

  void _sync() {
    if (!_loaded || _disposed || failed || _syncing || _desired == _playing) {
      return;
    }
    _syncing = true;
    unawaited(() async {
      try {
        if (_desired) {
          await _player.seek(target);
          if (_disposed || !_desired) return;
          await _player.resume().timeout(const Duration(seconds: 5));
          _playing = true;
        } else {
          await _player.pause();
          _playing = false;
        }
      } catch (_) {
        _fail();
      } finally {
        _syncing = false;
        _sync();
      }
    }());
  }

  void _fail() {
    if (_disposed || failed) return;
    failed = true;
    _desired = false;
    source.invalidate(music);
    unawaited(_player.stop().catchError((Object _) {}));
    onChanged();
  }

  void dispose() {
    _disposed = true;
    _desired = false;
    unawaited(_completion?.cancel() ?? Future<void>.value());
    unawaited(_player.dispose().catchError((Object _) {}));
  }
}
