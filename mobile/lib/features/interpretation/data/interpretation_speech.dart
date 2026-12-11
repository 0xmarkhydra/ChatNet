import 'dart:async';

import 'package:speech_to_text/speech_to_text.dart';
import 'package:speech_to_text/speech_recognition_result.dart';

/// SpeechToText is shared by the platform. Keep one initialization and route
/// callbacks only to the currently active, explicitly started session.
class InterpretationSpeech {
  InterpretationSpeech._();
  static final instance = InterpretationSpeech._();
  final _speech = SpeechToText();
  Future<bool>? _ready;
  List<LocaleName>? _locales;
  static String _normalized(String locale) =>
      locale.toLowerCase().replaceAll('_', '-');
  static String _base(String locale) {
    final base = _normalized(locale).split('-').first;
    return switch (base) {
      'fil' => 'tl',
      'nb' => 'no',
      'iw' => 'he',
      'in' => 'id',
      _ => base,
    };
  }

  Future<String?> _resolveLocale(String locale) async {
    // An empty platform list means enumeration is unavailable; keep the
    // requested locale, never silently switch to the device's default.
    try {
      _locales ??= await _speech.locales();
    } catch (_) {
      return locale.replaceAll('-', '_');
    }
    final options = _locales!;
    if (options.isEmpty) return locale.replaceAll('-', '_');
    for (final option in options) {
      if (_normalized(option.localeId) == _normalized(locale)) {
        return option.localeId;
      }
    }
    for (final option in options) {
      if (_base(option.localeId) == _base(locale)) return option.localeId;
    }
    return null;
  }

  Object? _owner;
  void Function()? _done;
  void Function(String)? _error;
  Future<void> _queue = Future.value();

  Future<void> _serial(Future<void> Function() operation) {
    final next = _queue.then((_) => operation());
    _queue = next.catchError((Object _) {});
    return next;
  }

  Future<void> listen({
    required Object owner,
    required String locale,
    required bool continuous,
    required void Function(SpeechRecognitionResult) onResult,
    required void Function() onDone,
    required void Function(String) onError,
  }) {
    _owner = owner;
    return _serial(() async {
      if (_owner != owner) return;
      final ready = await (_ready ??= _speech.initialize(
        onStatus: (status) {
          if (status == SpeechToText.doneStatus) _done?.call();
        },
        onError: (error) => _error?.call(error.errorMsg),
      ));
      if (_owner != owner) return;
      if (!ready) {
        _ready = null;
        onError('unavailable');
        return;
      }
      final resolved = await _resolveLocale(locale);
      if (_owner != owner) return;
      if (resolved == null) {
        onError('unsupported_language');
        return;
      }
      _done = onDone;
      _error = onError;
      await _speech.listen(
        onResult: (result) {
          if (_owner == owner) onResult(result);
        },
        listenOptions: SpeechListenOptions(
          localeId: resolved,
          listenFor: const Duration(seconds: 45),
          pauseFor: const Duration(seconds: 3),
          partialResults: true,
          cancelOnError: false,
          listenMode: continuous
              ? ListenMode.dictation
              : ListenMode.confirmation,
        ),
      );
      if (_owner != owner) await _speech.cancel();
    });
  }

  Future<void> cancel(Object owner) {
    if (_owner != owner) return Future.value();
    _owner = null;
    _done = null;
    _error = null;
    return _serial(() async {
      if (_speech.isListening) await _speech.cancel();
    });
  }
}
