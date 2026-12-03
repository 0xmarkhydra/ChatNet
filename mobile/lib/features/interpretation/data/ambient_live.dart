import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:record/record.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../api.dart';

typedef LiveFragment = ({
  String type,
  String source,
  String target,
  String text,
  bool finished,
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
  });
  final Api api;
  final String source, target;
  final void Function() onReady, onError;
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
      _timeout = Timer(const Duration(seconds: 25), _fail);
      if (!await _recorder.hasPermission() || _closed) {
        if (!_closed) _fail();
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
            })
            .timeout(const Duration(seconds: 15)),
      );
      if (_closed) return;
      final ticket = result['ticket'];
      if (ticket is! String || ticket.isEmpty) throw const FormatException();
      final endpoint = api.uri('/api/calls/interpretation/stream');
      final socket = WebSocketChannel.connect(
        endpoint.replace(scheme: endpoint.scheme == 'https' ? 'wss' : 'ws'),
      );
      _socket = socket;
      await socket.ready.timeout(const Duration(seconds: 12));
      if (_closed) return;
      _messages = socket.stream.listen(
        _message,
        onError: (Object _) => _fail(),
        onDone: _fail,
      );
      socket.sink.add(jsonEncode({'ticket': ticket}));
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
        _fail();
        return;
      }
      if (type == 'ready' && !_ready) {
        _ready = true;
        unawaited(_startAudio());
        return;
      }
      if (!_ready || !['original', 'translated', 'boundary'].contains(type)) {
        return;
      }
      final from = _normalize(item['source']?.toString() ?? '');
      final to = _normalize(item['target']?.toString() ?? '');
      if (!((from == source && to == target) ||
          (from == target && to == source))) {
        return;
      }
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
            _socket?.sink.add(Uint8List.sublistView(bytes, i, i + 3200));
            i += 3200;
          }
          if (i < bytes.length) buffer.add(Uint8List.sublistView(bytes, i));
        },
        onError: (Object _) => _fail(),
        onDone: _fail,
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

  void _fail() {
    if (_closed) return;
    unawaited(stop());
    onError();
  }

  Future<void> stop() {
    if (_closed) return _closedRecorder.future;
    _closed = true;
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
