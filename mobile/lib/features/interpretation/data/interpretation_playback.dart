import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

import '../../../core/audio/pcm_wav.dart';

/// The live service sends interleaved PCM16 chunks in two directions.
/// Play completed turns in order, keeping the microphone silent during output.
class InterpretationPlayback {
  InterpretationPlayback({
    required this.enabled,
    required this.onSpeaking,
    required this.onUnavailable,
  });
  bool enabled;
  final void Function(bool) onSpeaking;
  final void Function() onUnavailable;
  final _turns = <String, BytesBuilder>{};
  final _queue = Queue<Uint8List>();
  static const _rate = 24000;
  int _bytes = 0;
  bool _closed = false;
  AudioPlayer? _player;
  Completer<void>? _completion;
  Timer? _tail;
  int _quiet = 7;

  void add(String direction, Object? data) {
    if (_closed || !enabled || data is! String || data.length > 350000) return;
    try {
      final pcm = base64Decode(data);
      if (pcm.isEmpty || pcm.length.isOdd || pcm.length > 256 * 1024) return;
      _bytes += pcm.length;
      if (_bytes > _rate * 2 * 60 || _queue.length >= 128) {
        unavailable();
        return;
      }
      (_turns[direction] ??= BytesBuilder()).add(pcm);
    } on FormatException {
      // Discard malformed audio without interrupting the transcript.
    }
  }

  void finish(String direction) {
    final turn = _turns.remove(direction);
    if (turn == null) return;
    _queue.add(turn.takeBytes());
    _tryPlay();
  }

  // Input frames are 100ms. Wait for a pause before playing a translation.
  Uint8List gate(Uint8List frame) {
    if (_player != null || _tail != null) return Uint8List(frame.length);
    if (!enabled || _closed) return frame;
    final samples = ByteData.sublistView(frame);
    var energy = 0;
    for (var i = 0; i < frame.length; i += 2) {
      final sample = samples.getInt16(i, Endian.little);
      energy += sample * sample;
    }
    _quiet = energy > 400 * 400 * (frame.length ~/ 2) ? 0 : _quiet + 1;
    _tryPlay();
    return frame;
  }

  void _tryPlay() {
    if (_closed ||
        !enabled ||
        _player != null ||
        _queue.isEmpty ||
        _quiet < 7) {
      return;
    }
    final pcm = _queue.removeFirst();
    _bytes -= pcm.length;
    unawaited(_play(pcm));
  }

  Future<void> _play(Uint8List pcm) async {
    final player = _player = AudioPlayer();
    onSpeaking(true);
    try {
      final done = _completion = Completer<void>();
      final subscription = player.onPlayerComplete.listen((_) {
        if (!done.isCompleted) done.complete();
      });
      try {
        await player
            .play(
              BytesSource(
                pcmWav(pcm, sampleRate: _rate),
                mimeType: 'audio/wav',
              ),
            )
            .timeout(const Duration(seconds: 6));
        if (_player != player) return;
        await done.future.timeout(
          Duration(seconds: 4 + pcm.length ~/ (_rate * 2)),
        );
      } finally {
        await subscription.cancel();
      }
      if (_player != player) return;
      _release();
      _tryPlay();
    } catch (_) {
      if (_player == player) unavailable();
    }
  }

  void _release() {
    final player = _player;
    if (player == null) return;
    _player = null;
    final done = _completion;
    _completion = null;
    if (done != null && !done.isCompleted) done.complete();
    unawaited(player.dispose().catchError((Object _) {}));
    _tail?.cancel();
    _tail = Timer(const Duration(milliseconds: 650), () => _tail = null);
    if (!_closed) onSpeaking(false);
  }

  void setEnabled(bool value) {
    enabled = value;
    if (value) return;
    _turns.clear();
    _queue.clear();
    _bytes = 0;
    _release();
  }

  void unavailable() {
    if (_closed) return;
    setEnabled(false);
    onUnavailable();
  }

  void dispose() {
    _closed = true;
    setEnabled(false);
    _tail?.cancel();
  }
}
