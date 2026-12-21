import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:record/record.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../api.dart';
import 'interpretation_playback.dart';

typedef LiveFragment = ({
  String type,
  String source,
  String target,
  String text,
  bool finished,
});
typedef SpeakerUtterance = ({
  String source,
  String target,
  String text,
  String speaker,
});

/// Single microphone, authenticated backend connection, both translation
/// directions. Recording is never written to a file.
class AmbientLive {
  AmbientLive({
    required this.api,
    required this.source,
    required this.target,
    required this.onReady,
    required this.onFragment,
    required this.onError,
    this.playback,
    this.speakerAware = false,
    this.onCalibration,
    this.onUtterance,
  });
  final Api api;
  final String source, target;
  final void Function() onReady;
  final void Function(String?) onError;
  final InterpretationPlayback? playback;
  final bool speakerAware;
  final void Function(String)? onCalibration;
  final void Function(SpeakerUtterance)? onUtterance;
  final void Function(LiveFragment) onFragment;
  final _recorder = AudioRecorder();
  WebSocketChannel? _socket;
  StreamSubscription<dynamic>? _messages;
  StreamSubscription<Uint8List>? _audio;
  Timer? _timeout;
  bool _closed = false, _ready = false, _starting = true, _released = false;
  final _closedRecorder = Completer<void>();
  static String _normalize(String code) => switch (code.toLowerCase()) {
    'zh-hans' => 'zh',
    'pt-br' => 'pt',
    'fil' => 'tl',
    'nb' => 'no',
    _ => code.toLowerCase(),
  };

  Future<void> start() async {
    try {
      _timeout = Timer(const Duration(seconds: 35), () => _fail());
      if (!await _recorder.hasPermission() || _closed) {
        if (!_closed) _fail('microphone_permission');
        return;
      }
      if (!await _recorder.isEncoderSupported(AudioEncoder.pcm16bits) ||
          _closed) {
        if (!_closed) _fail();
        return;
      }
      final result = object(
        await api
            .request('POST', '/api/calls/interpretation/session', {
              'source': source,
              'target': target,
              'consent': true,
              if (speakerAware) 'speakerAware': true,
            })
            .timeout(const Duration(seconds: 15)),
      );
      if (_closed) return;
      final ticket = result['ticket'];
      if (ticket is! String || ticket.isEmpty) throw const FormatException();
      if (speakerAware && result['speakerAware'] != true) {
        _fail('backend_missing');
        return;
      }
      final endpoint = api.uri('/api/calls/interpretation/stream');
      final socket = WebSocketChannel.connect(
        endpoint.replace(scheme: endpoint.scheme == 'https' ? 'wss' : 'ws'),
      );
      _socket = socket;
      await socket.ready.timeout(const Duration(seconds: 12));
      if (_closed) return;
      _messages = socket.stream.listen(
        _message,
        onError: (Object _) => _fail('network_disconnected'),
        onDone: () => _fail('network_disconnected'),
      );
      socket.sink.add(
        jsonEncode({
          'ticket': ticket,
          if (playback != null) ...{'audio': true, 'strictDirection': true},
        }),
      );
    } on ApiError catch (e) {
      _fail(
        e.status == 404
            ? 'backend_missing'
            : e.status == 429
            ? 'rate_limited'
            : e.status == 503
            ? 'provider_unavailable'
            : null,
      );
    } catch (_) {
      _fail();
    } finally {
      _starting = false;
      if (_closed) unawaited(_releaseRecorder());
    }
  }

  void _message(dynamic raw) {
    if (_closed || raw is! String) return;
    try {
      final item = object(jsonDecode(raw));
      final type = item['type'];
      if (type == 'error') {
        _fail(item['code'] is String ? item['code'] as String : null);
        return;
      }
      if (type == 'ready' && !_ready) {
        _ready = true;
        if (item['audio'] != true) playback?.unavailable();
        unawaited(_startAudio());
        return;
      }
      if (!_ready) return;
      if (speakerAware && type == 'calibration') {
        final phase = item['phase'];
        if (phase is String &&
            [
              'self',
              'other',
              'checking',
              'ready',
              'uncertain',
            ].contains(phase)) {
          onCalibration?.call(phase);
        }
        return;
      }
      if (![
        'original',
        'translated',
        'boundary',
        'utterance',
        'audio',
      ].contains(type)) {
        return;
      }
      final from = _normalize(item['source']?.toString() ?? '');
      final to = _normalize(item['target']?.toString() ?? '');
      if (!((from == source && to == target) ||
          (from == target && to == source))) {
        return;
      }
      if (type == 'audio') {
        playback?.add(to, item['data']);
        return;
      }
      if (type == 'boundary') playback?.finish(to);
      if (type == 'utterance') {
        final speaker = item['speaker'], text = item['text'];
        if (speakerAware &&
            speaker is String &&
            ['self', 'other', 'unknown'].contains(speaker) &&
            text is String &&
            text.trim().isNotEmpty &&
            text.length <= 2000) {
          onUtterance?.call((
            source: from,
            target: to,
            text: text,
            speaker: speaker,
          ));
        }
        return;
      }
      if (speakerAware) return;
      onFragment((
        type: type as String,
        source: from,
        target: to,
        text: item['text']?.toString() ?? '',
        finished: item['finished'] == true,
      ));
    } catch (_) {
      _fail();
    }
  }

  Future<void> _startAudio() async {
    _starting = true;
    try {
      if (_closed) return;
      final stream = await _recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
          echoCancel: true,
          noiseSuppress: true,
        ),
      );
      if (_closed) return;
      // record plugins can supply differently sized frames. Send 100ms PCM16
      // chunks (3200 bytes) with only one frame retained between callbacks.
      final buffer = BytesBuilder(copy: false);
      _audio = stream.listen(
        (chunk) {
          if (_closed) return;
          buffer.add(chunk);
          final bytes = buffer.takeBytes();
          var i = 0;
          while (i + 3200 <= bytes.length) {
            final frame = Uint8List.sublistView(bytes, i, i + 3200);
            _socket?.sink.add(playback?.gate(frame) ?? frame);
            i += 3200;
          }
          if (i < bytes.length) buffer.add(Uint8List.sublistView(bytes, i));
        },
        onError: (Object _) => _fail(),
        onDone: () => _fail(),
      );
      _timeout?.cancel();
      onReady();
    } catch (_) {
      _fail();
    } finally {
      _starting = false;
      if (_closed) unawaited(_releaseRecorder());
    }
  }

  void _fail([String? code]) {
    if (_closed) return;
    unawaited(stop());
    onError(code);
  }

  Future<void> stop() {
    if (_closed) return _closedRecorder.future;
    _closed = true;
    playback?.dispose();
    _timeout?.cancel();
    unawaited(_messages?.cancel());
    unawaited(_audio?.cancel());
    final socket = _socket;
    _socket = null;
    if (socket != null) {
      unawaited(
        socket.sink.close().then<void>((_) {}).catchError((Object _) {}),
      );
    }
    if (!_starting) unawaited(_releaseRecorder());
    return _closedRecorder.future;
  }

  Future<void> _releaseRecorder() async {
    if (_released) return;
    _released = true;
    try {
      await _recorder.stop();
    } catch (_) {}
    try {
      await _recorder.dispose();
    } catch (_) {
    } finally {
      _closedRecorder.complete();
    }
  }
}
