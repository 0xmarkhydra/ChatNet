import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:share_plus/share_plus.dart';
import 'package:soco/core/widgets/app_icon.dart';

import '../../../api.dart';
import '../../../localization.dart';
import '../data/interpretation_speech.dart';
import '../data/ambient_live.dart';
import '../data/interpretation_playback.dart';
import '../data/interpretation_languages.dart';
import '../data/interpretation_preview.dart';
import 'phrasebook_screen.dart';

part 'live_interpretation.dart';

const _languages = interpretationLanguages;

class _Segment {
  _Segment(
    this.original,
    this.source,
    this.target,
    this.self, {
    this.translation,
    this.unknown = false,
    this.byLanguage = false,
  });
  String original;
  String source, target;
  bool self, unknown;
  final bool byLanguage;
  String? translation;
  bool failed = false;
  Json toJson() => {
    'original': original,
    'source': source,
    'target': target,
    'self': self,
    'byLanguage': byLanguage,
    'translation': translation,
  };
  static _Segment? fromJson(dynamic raw) {
    if (raw is! Map ||
        raw['original'] is! String ||
        raw['translation'] is! String ||
        !_languages.containsKey(raw['source']) ||
        !_languages.containsKey(raw['target'])) {
      return null;
    }
    return _Segment(
      raw['original'] as String,
      raw['source'] as String,
      raw['target'] as String,
      raw['self'] == true,
      translation: raw['translation'] as String,
      byLanguage: raw['byLanguage'] == true,
    );
  }
}

/// The in-person interpreter is independent from call translation settings.
/// Device recognition is turn-based; continuous mode restarts short sessions.
class InterpretationScreen extends StatefulWidget {
  const InterpretationScreen({
    super.key,
    required this.api,
    required this.visible,
    this.liveTarget,
  });
  final Api api;
  final bool visible;
  final String? liveTarget;

  @override
  State<InterpretationScreen> createState() => _InterpretationScreenState();
}

class _InterpretationScreenState extends State<InterpretationScreen>
    with WidgetsBindingObserver {
  final _owner = Object();
  final _speech = InterpretationSpeech.instance;
  final _tts = FlutterTts();
  final _scroll = ScrollController();
  final _changes = ValueNotifier<int>(0);
  final _segments = <_Segment>[];
  final _pending = <_Segment>{};
  String _mode = 'auto';
  bool get _conversation => _mode == 'conversation';
  bool get _auto => _mode == 'auto';
  bool _preferVoice = true;
  bool get _liveDialog => widget.liveTarget != null;
  bool _audioEnabled = true, _audioUnavailable = false, _playing = false;
  Timer? _reconnect;
  bool _settingsExpanded = true;
  bool get _voiceSupported => canDistinguishSpeakers(_source, _target);
  bool get _voiceMode => _auto && _preferVoice && _voiceSupported;
  String? _calibration;
  String get _calibrationKey => switch (_calibration) {
    'self' => 'calls.ambientVoiceSelf',
    'other' => 'calls.ambientVoiceOther',
    'checking' => 'calls.ambientVoiceChecking',
    'uncertain' => 'calls.ambientVoiceUncertain',
    _ => 'calls.ambientVoiceReady',
  };
  bool _active = false, _speaking = false, _self = false, _connecting = false;
  AmbientLive? _live;
  final _liveOpen = <String, _Segment>{};
  String _source = 'en', _target = 'vi', _partial = '';
  String? _error;
  TranslationDraft? _draft;
  late final _preview = InterpretationPreview(
    translate: _requestTranslation,
    onChanged: (value) =>
        _update(() => _draft = value, followTranscript: value != null),
    canRequest: () => _active && !_auto && _pending.length < 3,
  );
  bool _requestingSpeech = false;
  Future<void>? _stopping;
  Timer? _restart;
  Timer? _clock;
  int _generation = 0, _attempt = 0, _elapsed = 0, _playGeneration = 0;
  bool _finalReceived = false;
  bool _disposed = false;

  String t(String key) => tr(context, key);
  String? get _storageKey {
    final id = widget.api.user['id'];
    return id is int && id > 0 ? 'chatnet.interpretation.history.$id' : null;
  }

  /// UP-04: read speed is remembered per language pair.
  final _pairReadSpeeds = <String, double>{};
  double get _readSpeed =>
      _pairReadSpeeds[interpretationPairKey(_source, _target)] ?? 1;
  set _readSpeed(double value) =>
      _pairReadSpeeds[interpretationPairKey(_source, _target)] = value;

  /// AI-003: the chosen mode and language pair survive the next session.
  String? get _prefsKey {
    final id = widget.api.user['id'];
    return id is int && id > 0 ? 'chatnet.interpretation.prefs.$id' : null;
  }

  @override
  void initState() {
    super.initState();
    final target = widget.liveTarget?.toLowerCase();
    if (target != null) {
      _preferVoice = false;
      final pair = interpretationPair(
        'auto',
        interpretationLanguageBase(target) == 'en' ? 'vi' : 'en',
        target,
      );
      _source = pair.$1;
      _target = pair.$2;
    }
    WidgetsBinding.instance.addObserver(this);
    if (!_liveDialog) unawaited(_restorePrefs());
  }

  bool get _settingsLocked =>
      _active || _speaking || _connecting || _stopping != null;

  Future<void> _restorePrefs() async {
    final key = _prefsKey;
    if (key == null) return;
    try {
      final raw = await widget.api.storage.read(key: key);
      if (raw == null || !mounted || _disposed || _settingsLocked) return;
      final saved = jsonDecode(raw);
      if (saved is! Map) return;
      final mode = saved['mode'];
      const modes = ['auto', 'conversation', 'listen'];
      if (mode is! String || !modes.contains(mode)) return;
      final source = saved['source'], target = saved['target'];
      if (source is! String || target is! String) return;
      final pair = interpretationPair(mode, source, target);
      final speed = (saved['readSpeed'] as num?)?.toDouble();
      final speeds = saved['readSpeeds'];
      _update(() {
        _mode = mode;
        _source = pair.$1;
        _target = pair.$2;
        if (speeds is Map) {
          for (final MapEntry(:key, :value) in speeds.entries) {
            final rate = value is num ? value.toDouble() : null;
            if (key is String && interpretationReadSpeeds.contains(rate)) {
              _pairReadSpeeds[key] = rate!;
            }
          }
        } else if (interpretationReadSpeeds.contains(speed)) {
          // Older saves kept one speed; apply it to the restored pair.
          _readSpeed = speed!;
        }
      });
    } catch (_) {
      /* Defaults stay when local storage is unavailable or malformed. */
    }
  }

  void _savePrefs() {
    if (_liveDialog) return;
    final key = _prefsKey;
    if (key == null) return;
    unawaited(
      widget.api.storage
          .write(
            key: key,
            value: jsonEncode({
              'mode': _mode,
              'source': _source,
              'target': _target,
              'readSpeeds': _pairReadSpeeds,
            }),
          )
          .catchError((Object _) {}),
    );
  }

  void _update(VoidCallback fn, {bool followTranscript = false}) {
    if (!mounted || _disposed) return;
    final follow =
        followTranscript &&
        (!_scroll.hasClients ||
            _scroll.position.extentAfter < 64 ||
            (_segments.isEmpty && _partial.isEmpty));
    setState(fn);
    _changes.value++;
    if (follow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant InterpretationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.visible && oldWidget.visible) {
      unawaited(_stop());
      unawaited(_stopPlayback());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed &&
        !(state == AppLifecycleState.inactive &&
            (_connecting || _requestingSpeech))) {
      unawaited(_stop());
      unawaited(_stopPlayback());
    }
  }

  Future<void> _start(bool self) async {
    if (_active ||
        _speaking ||
        _connecting ||
        _stopping != null ||
        !widget.visible ||
        interpretationLanguageBase(_source) ==
            interpretationLanguageBase(_target)) {
      return;
    }
    _update(() => _settingsExpanded = false);
    if (_auto) {
      await _startAuto();
      return;
    }
    _preview.reset();
    _update(() {
      _active = true;
      _self = self;
      _error = null;
      _partial = '';
      _elapsed = 0;
      _attempt = 0;
    });
    final generation = ++_generation;
    _clock?.cancel();
    _clock = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _update(() => _elapsed++),
    );
    await _listen(generation);
  }

  Future<void> _startAuto({bool retry = false}) async {
    final generation = ++_generation;
    _liveOpen.clear();
    _update(() {
      _audioUnavailable = false;
      _connecting = true;
      _error = null;
      _calibration = _voiceMode ? 'self' : null;
      _elapsed = 0;
    });
    final live = AmbientLive(
      api: widget.api,
      source: _source,
      target: _target,
      speakerAware: _voiceMode,
      playback: _liveDialog
          ? InterpretationPlayback(
              enabled: _audioEnabled,
              onSpeaking: (value) {
                if (generation == _generation) _update(() => _playing = value);
              },
              onUnavailable: () {
                if (generation == _generation)
                  _update(() => _audioUnavailable = true);
              },
            )
          : null,
      onCalibration: (phase) {
        if (!mounted || generation != _generation || !widget.visible) return;
        _update(() => _calibration = phase);
      },
      onUtterance: (utterance) {
        if (!mounted || generation != _generation || !widget.visible) return;
        final item = _Segment(
          utterance.text,
          utterance.source,
          utterance.target,
          utterance.speaker == 'self',
          unknown: utterance.speaker == 'unknown',
        );
        _update(() {
          if (_segments.length >= 50) _segments.removeAt(0);
          _segments.add(item);
        }, followTranscript: true);
        if (!item.unknown) unawaited(_translate(item));
      },
      onReady: () {
        if (!mounted || generation != _generation || !widget.visible) return;
        _update(() {
          _connecting = false;
          _active = true;
        });
        if (_liveDialog) return;
        _clock?.cancel();
        _clock = Timer.periodic(
          const Duration(seconds: 1),
          (_) => _update(() => _elapsed++),
        );
      },
      onError: (code) {
        if (!mounted || generation != _generation) return;
        if (_liveDialog &&
            _active &&
            !retry &&
            (code == 'network_disconnected' ||
                code == 'provider_disconnected')) {
          unawaited(_retryLive());
          return;
        }
        unawaited(_stop());
        _update(
          () => _error = switch (code) {
            'microphone_permission' => 'calls.ambientSpeechError',
            _ when _liveDialog => 'calls.ambientModalError',
            'speaker_calibration' ||
            'speaker_sample_timeout' => 'calls.ambientVoiceCalibrationError',
            'speaker_busy' => 'calls.ambientBusy',
            // AI-014/016: say plainly that a usage limit was reached.
            'rate_limited' || 'quota_exceeded' => 'calls.ambientLimit',
            'speaker_provider' ||
            'provider_unavailable' ||
            'backend_missing' => 'calls.ambientVoiceProviderError',
            _ => 'calls.ambientAutoError',
          },
        );
      },
      onFragment: (fragment) {
        if (!mounted || generation != _generation || !widget.visible) return;
        if (fragment.type == 'boundary') {
          _liveOpen.remove(fragment.target);
          return;
        }
        if (fragment.text.isEmpty) return;
        _update(() {
          var item = _liveOpen[fragment.target];
          if (item == null ||
              !_segments.contains(item) ||
              item.original.length + (item.translation?.length ?? 0) > 1600) {
            item = _Segment(
              '',
              fragment.source,
              fragment.target,
              fragment.source == _target,
              byLanguage: true,
            );
            if (_segments.length >= 50) _segments.removeAt(0);
            _segments.add(item);
            _liveOpen[fragment.target] = item;
          }
          if (fragment.type == 'original') {
            item.original += fragment.text;
          } else {
            item.translation = (item.translation ?? '') + fragment.text;
            if (fragment.finished) _liveOpen.remove(fragment.target);
          }
        }, followTranscript: true);
      },
    );
    _live = live;
    await live.start();
  }

  Future<void> _listen(int generation) async {
    if (!_active || generation != _generation || !mounted || !widget.visible) {
      return;
    }
    _finalReceived = false;
    final from = _conversation && _self ? _target : _source;
    final to = _conversation && _self ? _source : _target;
    _requestingSpeech = true;
    try {
      await _speech.listen(
        owner: _owner,
        locale: _languages[from]!.$1,
        continuous: !_conversation,
        onResult: (SpeechRecognitionResult result) {
          if (!_active || generation != _generation || !mounted) return;
          final value = result.recognizedWords.trim();
          if (!result.finalResult) {
            final original = String.fromCharCodes(value.runes.take(600));
            _update(() => _partial = original, followTranscript: true);
            _preview.offer(original, to);
            return;
          }
          if (_finalReceived || value.isEmpty) return;
          _finalReceived = true;
          _attempt = 0;
          final original = String.fromCharCodes(value.runes.take(600));
          final item = _Segment(original, from, to, _conversation && _self);
          _update(() {
            _partial = '';
            if (_segments.length >= 50) _segments.removeAt(0);
            _segments.add(item);
          }, followTranscript: true);
          final reuse = _preview.take(original, to);
          unawaited(_translate(item, reuse: reuse));
        },
        onDone: () => _ended(generation),
        onError: (error) {
          if (generation != _generation || !_active) return;
          if (!_conversation &&
              (error.contains('no_match') ||
                  error.contains('speech_timeout') ||
                  error.contains('network'))) {
            _ended(generation);
          } else {
            _update(() => _error = 'calls.ambientSpeechError');
            unawaited(_stop());
          }
        },
      );
    } catch (_) {
      if (generation == _generation && _active) {
        _update(() => _error = 'calls.ambientSpeechError');
        await _stop();
      }
    } finally {
      if (generation == _generation) _requestingSpeech = false;
    }
  }

  void _ended(int generation) {
    if (!_active || generation != _generation || _restart?.isActive == true) {
      return;
    }
    _restart = Timer(const Duration(milliseconds: 700), () async {
      if (!_active || generation != _generation || !widget.visible) return;
      if (_conversation) {
        await _stop();
        return;
      }
      if (!_finalReceived && ++_attempt > 4) {
        _update(() => _error = 'calls.ambientSpeechError');
        await _stop();
        return;
      }
      _preview.reset();
      _update(() => _partial = '');
      await _speech.cancel(_owner);
      await _listen(generation);
    });
  }

  Future<void> _retryLive() async {
    final stopping = _stop();
    final generation = _generation;
    _update(() => _connecting = true);
    await stopping;
    if (!mounted || generation != _generation || !_connecting) return;
    _reconnect = Timer(const Duration(milliseconds: 1200), () {
      if (mounted &&
          widget.visible &&
          generation == _generation &&
          _connecting) {
        unawaited(_startAuto(retry: true));
      }
    });
  }

  Future<void> _stop() {
    _reconnect?.cancel();
    _playing = false;
    if (_stopping != null) {
      if (_connecting) _update(() => _connecting = false);
      return _stopping!;
    }
    ++_generation;
    _requestingSpeech = false;
    final live = _live;
    _live = null;
    _liveOpen.clear();
    _clock?.cancel();
    _restart?.cancel();
    _preview.reset();
    _update(() {
      _active = false;
      _connecting = false;
      _calibration = null;
      _partial = '';
    });
    final stopping = Future.wait<void>([
      if (live != null) live.stop(),
      _speech.cancel(_owner).catchError((Object _) {}),
    ]).then<void>((_) {});
    _stopping = stopping;
    return stopping.whenComplete(() {
      _stopping = null;
      _update(() {});
    });
  }

  Future<String> _requestTranslation(String original, String target) async {
    final result = object(
      await widget.api
          .request('POST', '/api/translate', {
            'text': original,
            'target': target,
          })
          .timeout(const Duration(seconds: 20)),
    );
    final text = result['translatedText'];
    if (text is! String || text.trim().isEmpty) throw const FormatException();
    return text;
  }

  Future<void> _translate(_Segment item, {Future<String>? reuse}) async {
    if (item.unknown || _pending.contains(item)) return;
    if (_pending.length + (_preview.busy && reuse == null ? 1 : 0) >= 4) {
      _update(() {
        item.failed = true;
        _error = 'calls.ambientBusy';
      });
      await _stop();
      return;
    }
    _pending.add(item);
    _update(() => item.failed = false);
    try {
      String text;
      if (reuse != null) {
        try {
          text = await reuse;
        } catch (_) {
          if (!_segments.contains(item) || _disposed) return;
          text = await _requestTranslation(item.original, item.target);
        }
      } else {
        text = await _requestTranslation(item.original, item.target);
      }
      if (_pending.contains(item) && _segments.contains(item)) {
        _update(() => item.translation = text, followTranscript: true);
      }
    } catch (error) {
      if (_pending.contains(item) && _segments.contains(item)) {
        _update(() {
          item.failed = true;
          if (error is ApiError && error.status == 429) {
            _error = 'calls.ambientLimit';
          }
        });
      }
    } finally {
      _pending.remove(item);
    }
  }

  void _assignSpeaker(_Segment item, bool self) {
    if (!item.unknown || _pending.length >= 4 || !_segments.contains(item)) {
      return;
    }
    _update(() {
      if (self) {
        final from = item.source;
        item.source = item.target;
        item.target = from;
      }
      item.self = self;
      item.unknown = false;
    });
    unawaited(_translate(item));
  }

  Widget _speakerChoices(_Segment item) => Wrap(
    spacing: 6,
    runSpacing: 4,
    children: [
      OutlinedButton(
        onPressed: () => _assignSpeaker(item, true),
        child: Text(t('calls.ambientYou')),
      ),
      OutlinedButton(
        onPressed: () => _assignSpeaker(item, false),
        child: Text(t('calls.ambientOther')),
      ),
    ],
  );

  Future<void> _read(_Segment item) async {
    if (_speaking || item.translation == null) return;
    _update(() => _speaking = true);
    final generation = ++_playGeneration;
    await _stop();
    try {
      if (!mounted || !widget.visible || generation != _playGeneration) return;
      await _tts.awaitSpeakCompletion(true);
      final language = _languages[item.target]!.$1;
      if (await _tts.isLanguageAvailable(language) != true) {
        throw StateError('Voice unavailable');
      }
      await _tts.setLanguage(language);
      await _tts.setSpeechRate(interpretationTtsRate(_readSpeed));
      if (!mounted || !widget.visible || generation != _playGeneration) return;
      await _tts.speak(item.translation!);
    } catch (_) {
      if (generation == _playGeneration) {
        _update(() => _error = 'calls.ambientActionError');
      }
    } finally {
      if (generation == _playGeneration) _update(() => _speaking = false);
    }
  }

  Future<void> _stopPlayback() async {
    ++_playGeneration;
    if (!_speaking) return;
    _update(() => _speaking = false);
    try {
      await _tts.stop();
    } catch (_) {}
  }

  void _clear() {
    _preview.reset();
    _update(() {
      _liveOpen.clear();
      _segments.clear();
      _partial = '';
      _error = null;
    });
  }

  List<_Segment> get _completed =>
      _segments.where((item) => item.translation != null).toList();
  String get _transcript => _completed
      .map((item) => '${item.original}\n${item.translation}')
      .join('\n\n');

  Future<List<Json>> _history() async {
    final key = _storageKey;
    if (key == null) return [];
    final value = jsonDecode(await widget.api.storage.read(key: key) ?? '[]');
    return value is List ? value.whereType<Json>().take(10).toList() : [];
  }

  Future<void> _save() async {
    final key = _storageKey;
    if (key == null || _completed.isEmpty || _active || _connecting) return;
    try {
      final list = await _history();
      list.insert(0, {
        'time': DateTime.now().millisecondsSinceEpoch,
        'segments': _completed.map((e) => e.toJson()).toList(),
      });
      await widget.api.storage.write(
        key: key,
        value: jsonEncode(list.take(10).toList()),
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(t('common.saved'))));
      }
    } catch (_) {
      _update(() => _error = 'calls.ambientActionError');
    }
  }

  String _historyTimestamp(Json item) {
    final stored = item['time'];
    final timestamp = DateTime.fromMillisecondsSinceEpoch(
      stored is int ? stored : 0,
    );
    String two(int number) => number.toString().padLeft(2, '0');
    final year = timestamp.year.toString().padLeft(4, '0');
    final month = two(timestamp.month);
    final day = two(timestamp.day);
    final date = switch (UiTranslations.localeOf(context)) {
      'en' => '$month/$day/$year',
      'zh' || 'ja' => '$year/$month/$day',
      'ko' => '$year. $month. $day.',
      _ => '$day/$month/$year',
    };
    return '$date ${two(timestamp.hour)}:${two(timestamp.minute)}:${two(timestamp.second)}';
  }

  Future<void> _showHistory() async {
    await _stop();
    await _stopPlayback();
    try {
      final items = await _history();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, updateDialog) => AlertDialog(
            title: Text(t('calls.historyShort')),
            content: SizedBox(
              width: 360,
              child: ListView(
                shrinkWrap: true,
                children: [
                  Text(t('calls.ambientLocalHistory')),
                  const SizedBox(height: 8),
                  if (items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        t('calls.ambientNoHistory'),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  for (final item in items.toList())
                    ListTile(
                      title: Text(_historyTimestamp(item)),
                      onTap: () {
                        final raw = item['segments'];
                        if (raw is List) {
                          _update(() {
                            _segments.clear();
                            _segments.addAll(
                              raw
                                  .map(_Segment.fromJson)
                                  .whereType<_Segment>()
                                  .take(50),
                            );
                          });
                        }
                        Navigator.of(dialogContext).pop();
                      },
                      trailing: IconButton(
                        tooltip:
                            '${t('common.clear')} · ${_historyTimestamp(item)}',
                        icon: const AppIcon(LucideIcons.trash2),
                        onPressed: () async {
                          final key = _storageKey;
                          if (key == null) return;
                          final updated = items
                              .where((entry) => entry != item)
                              .toList();
                          try {
                            await widget.api.storage.write(
                              key: key,
                              value: jsonEncode(updated),
                            );
                            if (dialogContext.mounted) {
                              updateDialog(() {
                                items.remove(item);
                              });
                            }
                          } catch (_) {
                            _update(() => _error = 'calls.ambientActionError');
                          }
                        },
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(t('common.close')),
              ),
            ],
          ),
        ),
      );
    } catch (_) {
      _update(() => _error = 'calls.ambientActionError');
    }
  }

  String _shortCode(String code) => switch (code) {
    'zh-hant' => 'ZH-T',
    'pt-pt' => 'PT-PT',
    'tl' => 'FIL',
    _ => code.toUpperCase(),
  };
  bool get _canSwap =>
      interpretationOptions(_mode, true).contains(_target) &&
      interpretationOptions(_mode, false).contains(_source);
  void _changeMode(String mode) {
    final pair = interpretationPair(mode, _source, _target);
    _update(() {
      _mode = mode;
      _source = pair.$1;
      _target = pair.$2;
      _error = null;
    });
    _savePrefs();
  }

  String _foldLanguage(String text) {
    const groups = [
      'àáạảãâầấậẩẫăằắặẳẵ',
      'èéẹẻẽêềếệểễ',
      'ìíịỉĩ',
      'òóọỏõôồốộổỗơờớợởỡ',
      'ùúụủũưừứựửữ',
      'ỳýỵỷỹ',
      'đ',
    ];
    const replacements = ['a', 'e', 'i', 'o', 'u', 'y', 'd'];
    var folded = text.toLowerCase();
    for (var i = 0; i < groups.length; i++) {
      folded = folded.replaceAll(RegExp('[${groups[i]}]'), replacements[i]);
    }
    return folded;
  }

  Future<void> _pickLanguage(String label, String value, bool source) async {
    if (_active || _speaking || _connecting || _stopping != null) return;
    final colors = Theme.of(context).colorScheme;
    final useVietnamese = t('common.language') == 'Ngôn ngữ';
    final entries =
        _languages.entries
            .where(
              (entry) =>
                  interpretationOptions(_mode, source).contains(entry.key),
            )
            .toList()
          ..sort((a, b) {
            if (a.key == value) return -1;
            if (b.key == value) return 1;
            return (useVietnamese ? a.value.$4 : a.value.$3).compareTo(
              useVietnamese ? b.value.$4 : b.value.$3,
            );
          });
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        String query = '';
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final results = entries
                .where(
                  (e) => _foldLanguage(
                    '${e.key} ${e.value.$1} ${e.value.$2} ${e.value.$3} ${e.value.$4} ${_shortCode(e.key)}',
                  ).contains(_foldLanguage(query.trim())),
                )
                .toList();
            final media = MediaQuery.of(context);
            final height = (media.size.height * .72 - media.viewInsets.bottom)
                .clamp(180.0, 560.0)
                .toDouble();
            return Padding(
              padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
              child: SizedBox(
                height: height,
                child: Column(
                  children: [
                    Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(top: 8, bottom: 4),
                      decoration: BoxDecoration(
                        color: colors.outlineVariant,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  t('common.language'),
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '$label · ${entries.length}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: t('common.close'),
                            onPressed: () => Navigator.pop(sheetContext),
                            icon: const AppIcon(LucideIcons.x),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: TextField(
                        key: const ValueKey('interpretation-language-search'),
                        onChanged: (value) =>
                            setSheetState(() => query = value),
                        decoration: InputDecoration(
                          hintText: t('common.search'),
                          prefixIcon: const AppIcon(
                            LucideIcons.search,
                            size: 20,
                          ),
                          isDense: true,
                          filled: true,
                          fillColor: colors.surfaceContainerLow,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(
                              color: colors.outlineVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: results.isEmpty
                          ? Center(
                              child: Text(
                                t('common.noResults'),
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              itemCount: results.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 3),
                              itemBuilder: (_, index) {
                                final e = results[index];
                                final selected = e.key == value;
                                return Material(
                                  color: selected
                                      ? colors.primaryContainer
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(12),
                                  child: ListTile(
                                    key: ValueKey(
                                      'interpretation-language-option-${e.key}',
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    leading: Container(
                                      width: 36,
                                      height: 36,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: colors.surfaceContainerHighest,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        e.value.$5,
                                        style: const TextStyle(
                                          fontSize: 23,
                                          height: 1,
                                        ),
                                      ),
                                    ),
                                    title: Text(
                                      e.value.$2,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${useVietnamese ? e.value.$4 : e.value.$3} · ${_shortCode(e.key)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                    trailing: selected
                                        ? AppIcon(
                                            LucideIcons.check,
                                            color: colors.primary,
                                          )
                                        : null,
                                    selected: selected,
                                    onTap: () =>
                                        Navigator.pop(sheetContext, e.key),
                                  ),
                                );
                              },
                            ),
                    ),
                    SizedBox(height: media.padding.bottom),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    if (picked == null ||
        !mounted ||
        !widget.visible ||
        _active ||
        _speaking ||
        _connecting ||
        _stopping != null) {
      return;
    }
    if (picked == value) return;
    if (_liveDialog) _clear();
    _update(() {
      if (source) {
        if (interpretationLanguageBase(picked) ==
            interpretationLanguageBase(_target)) {
          _target =
              interpretationOptions(_mode, false).contains(_source) &&
                  interpretationLanguageBase(_source) !=
                      interpretationLanguageBase(picked)
              ? _source
              : interpretationLanguageBase(picked) == 'vi'
              ? 'en'
              : 'vi';
        }
        _source = picked;
      } else {
        if (interpretationLanguageBase(picked) ==
            interpretationLanguageBase(_source)) {
          _source =
              interpretationOptions(_mode, true).contains(_target) &&
                  interpretationLanguageBase(_target) !=
                      interpretationLanguageBase(picked)
              ? _target
              : interpretationLanguageBase(picked) == 'vi'
              ? 'en'
              : 'vi';
        }
        _target = picked;
      }
    });
    _savePrefs();
  }

  Widget _language(String value, String label, bool source) {
    final colors = Theme.of(context).colorScheme;
    final idle = !_active && !_speaking && !_connecting && _stopping == null;
    return Semantics(
      label: '$label: ${_languages[value]?.$2}',
      button: true,
      enabled: idle,
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.outlineVariant),
        ),
        child: InkWell(
          key: ValueKey(
            source
                ? 'interpretation-language-source'
                : 'interpretation-language-target',
          ),
          borderRadius: BorderRadius.circular(16),
          onTap: idle ? () => _pickLanguage(label, value, source) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  softWrap: true,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Container(
                      width: 23,
                      height: 23,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        _languages[value]?.$5 ?? '🌐',
                        style: const TextStyle(fontSize: 18, height: 1),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        _languages[value]?.$2 ?? value,
                        softWrap: true,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.15,
                          fontWeight: FontWeight.w700,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    AppIcon(
                      LucideIcons.chevronDown,
                      size: 16,
                      color: colors.onSurfaceVariant,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String get _status => t(
    _connecting
        ? 'calls.ambientConnecting'
        : _active
        ? (_voiceMode
              ? _calibrationKey
              : _auto
              ? 'calls.ambientAutoListening'
              : 'calls.listening')
        : _speaking
        ? 'calls.speaking'
        : 'calls.ambientReady',
  );

  Widget _statusLine() {
    final colors = Theme.of(context).colorScheme;
    final color = _active
        ? colors.error
        : _speaking
        ? colors.primary
        : colors.onSurfaceVariant;
    final duration =
        '${(_elapsed ~/ 60).toString().padLeft(2, '0')}:${(_elapsed % 60).toString().padLeft(2, '0')}';
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Semantics(
            key: const ValueKey('interpretation-status-live'),
            container: true,
            liveRegion: true,
            child: Text(
              _status,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
        ),
        if (_active) ...[
          const SizedBox(width: 8),
          Text(duration, style: TextStyle(color: color, fontSize: 12)),
        ],
      ],
    );
  }

  Widget _wave() {
    final colors = Theme.of(context).colorScheme;
    const heights = [
      8.0,
      14.0,
      22.0,
      12.0,
      26.0,
      18.0,
      9.0,
      24.0,
      15.0,
      28.0,
      12.0,
      19.0,
      8.0,
      14.0,
      22.0,
      10.0,
      17.0,
    ];
    return ExcludeSemantics(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < heights.length; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              margin: const EdgeInsets.symmetric(horizontal: 2),
              width: 4,
              height:
                  heights[_active && !MediaQuery.disableAnimationsOf(context)
                      ? (i + _elapsed) % heights.length
                      : i],
              decoration: BoxDecoration(
                color: _active
                    ? colors.primary
                    : colors.onSurfaceVariant.withValues(alpha: .22),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
        ],
      ),
    );
  }

  Widget _controls({bool showClear = false, bool compact = false}) {
    final enabled =
        _stopping == null &&
        !_speaking &&
        interpretationLanguageBase(_source) !=
            interpretationLanguageBase(_target);
    final colors = Theme.of(context).colorScheme;
    final height = compact ? 46.0 : 56.0;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
    Widget action(
      String label,
      IconData icon,
      VoidCallback? callback, {
      bool outlined = false,
      bool destructive = false,
    }) {
      final child = Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 19),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              label,
              textAlign: TextAlign.center,
              softWrap: true,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      );
      return ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: height,
          minWidth: double.infinity,
        ),
        child: outlined
            ? OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  shape: shape,
                  side: BorderSide(color: colors.outlineVariant),
                ),
                onPressed: callback,
                child: child,
              )
            : FilledButton(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  shape: shape,
                  backgroundColor: destructive ? colors.error : colors.primary,
                  foregroundColor: destructive
                      ? colors.onError
                      : colors.onPrimary,
                ),
                onPressed: callback,
                child: child,
              ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(
            vertical: compact ? 2 : 6,
            horizontal: 4,
          ),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(9),
          ),
          child: _statusLine(),
        ),
        if (!compact) ...[
          const SizedBox(height: 4),
          SizedBox(height: 28, child: _wave()),
        ],
        const SizedBox(height: 6),
        if (_speaking)
          action(
            t('calls.ambientStopRead'),
            LucideIcons.circleStop,
            _stopPlayback,
            outlined: true,
          )
        else if (_connecting)
          action(
            t('common.cancel'),
            LucideIcons.circleStop,
            _stop,
            outlined: true,
          )
        else if (_active)
          action(
            t('calls.ambientStop'),
            LucideIcons.circleStop,
            _stop,
            destructive: true,
          )
        else if (_conversation)
          Row(
            children: [
              Expanded(
                child: action(
                  t('calls.ambientYou'),
                  LucideIcons.mic,
                  enabled ? () => _start(true) : null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: action(
                  t('calls.ambientOther'),
                  LucideIcons.mic,
                  enabled ? () => _start(false) : null,
                  outlined: true,
                ),
              ),
            ],
          )
        else
          action(
            t(_auto ? 'calls.ambientAutoStart' : 'calls.ambientStart'),
            LucideIcons.mic,
            enabled ? () => _start(false) : null,
          ),
        if (showClear && _segments.any((item) => item.unknown)) ...[
          Text(
            t('calls.ambientVoiceChoose'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12),
          ),
          _speakerChoices(_segments.lastWhere((item) => item.unknown)),
        ],
        if (showClear)
          TextButton.icon(
            onPressed: _segments.isEmpty ? null : _clear,
            icon: const AppIcon(LucideIcons.trash2),
            label: Text(t('calls.ambientClear')),
          ),
      ],
    );
  }

  _Segment? _latest([bool? self]) {
    for (final item in _segments.reversed) {
      if (item.translation != null && (self == null || item.self == self)) {
        return item;
      }
    }
    return null;
  }

  Future<void> _full(bool face) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog.fullscreen(
        child: SafeArea(
          child: ValueListenableBuilder<int>(
            valueListenable: _changes,
            builder: (_, _, _) {
              final colors = Theme.of(context).colorScheme;
              Widget panel(
                _Segment? item, {
                bool rotated = false,
                bool showDraft = false,
                bool showOriginal = false,
                String? audience,
                String? fallbackLanguage,
              }) {
                final displayingDraft = showDraft && _partial.isNotEmpty;
                final translation = displayingDraft
                    ? (_draft?.translation ?? t('calls.translating'))
                    : item?.translation ?? t('calls.ambientEmpty');
                final original = showOriginal
                    ? (displayingDraft ? _partial : item?.original)
                    : null;
                final languageCode = item?.target ?? fallbackLanguage;
                final languageName = _languages[languageCode]?.$2;
                return Expanded(
                  child: RotatedBox(
                    quarterTurns: rotated ? 2 : 0,
                    child: ColoredBox(
                      color: rotated
                          ? colors.surfaceContainerHighest
                          : colors.primaryContainer,
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (audience != null && languageName != null) ...[
                                Semantics(
                                  header: true,
                                  child: Text(
                                    '$audience · $languageName',
                                    textAlign: TextAlign.center,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.labelLarge,
                                  ),
                                ),
                                const SizedBox(height: 8),
                              ],
                              Text(
                                translation,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (original != null &&
                                  original.trim().isNotEmpty &&
                                  original != translation) ...[
                                const Divider(height: 24),
                                Text(
                                  original,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: rotated
                                        ? colors.onSurfaceVariant
                                        : colors.onPrimaryContainer,
                                    fontSize: 16,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }

              return Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            face
                                ? '${t('calls.ambientFace')} · '
                                      '${_source.toUpperCase()} ↔ ${_target.toUpperCase()}'
                                : t('calls.ambientLargeText'),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: t('common.close'),
                        style: IconButton.styleFrom(
                          minimumSize: const Size.square(48),
                          visualDensity: VisualDensity.standard,
                        ),
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        icon: const AppIcon(LucideIcons.x),
                      ),
                    ],
                  ),
                  if (face) ...[
                    panel(
                      _latest(true),
                      rotated: true,
                      showOriginal: true,
                      audience: t('calls.ambientOther'),
                      fallbackLanguage: _target,
                    ),
                    const Divider(),
                    panel(
                      _latest(false),
                      showOriginal: true,
                      audience: t('calls.ambientYou'),
                      fallbackLanguage: _source,
                    ),
                  ] else
                    panel(_latest(), showDraft: true, showOriginal: true),
                  if (_error != null) Text(t(_error!)),
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: _controls(showClear: true),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _bubble(_Segment item, double maxWidth) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: item.self
          ? MainAxisAlignment.end
          : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.start,
      textDirection: item.self ? TextDirection.rtl : TextDirection.ltr,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 6),
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: item.self ? colors.primary : colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(11),
          ),
          child: AppIcon(
            LucideIcons.languages,
            size: 17,
            color: item.self ? colors.onPrimary : colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.all(13),
            constraints: BoxConstraints(maxWidth: maxWidth),
            decoration: BoxDecoration(
              color: item.self
                  ? colors.primaryContainer.withValues(alpha: .55)
                  : colors.surface,
              border: Border.all(
                color: item.self
                    ? colors.primary.withValues(alpha: .18)
                    : colors.outlineVariant,
              ),
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(item.self ? 18 : 5),
                topRight: Radius.circular(item.self ? 5 : 18),
                bottomLeft: const Radius.circular(18),
                bottomRight: const Radius.circular(18),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              textDirection: TextDirection.ltr,
              children: [
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (_mode != 'listen')
                      Text(
                        t(
                          item.unknown
                              ? 'calls.ambientVoiceUnknown'
                              : item.byLanguage
                              ? 'calls.ambientVoiceByLanguage'
                              : item.self
                              ? 'calls.ambientYou'
                              : 'calls.ambientOther',
                        ),
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    if (!item.unknown) ...[
                      Text(
                        '${_languages[item.source]!.$5} ${_languages[item.source]!.$2}',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      AppIcon(
                        LucideIcons.arrowRight,
                        size: 12,
                        color: colors.onSurfaceVariant,
                      ),
                      Text(
                        '${_languages[item.target]!.$5} ${_languages[item.target]!.$2}',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 7),
                Text(
                  item.original,
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  item.unknown
                      ? t('calls.ambientVoiceChoose')
                      : item.translation ??
                            t(
                              item.failed
                                  ? 'calls.ambientTranslateError'
                                  : 'calls.translating',
                            ),
                  style: TextStyle(
                    color: item.failed ? colors.error : colors.onSurface,
                    fontSize: 22,
                    height: 1.35,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (item.unknown)
                  _speakerChoices(item)
                else if (item.translation != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: t('common.copy'),
                        onPressed: () => Clipboard.setData(
                          ClipboardData(text: item.translation!),
                        ),
                        icon: const AppIcon(LucideIcons.copy, size: 17),
                      ),
                      IconButton(
                        tooltip: t('calls.ambientRead'),
                        onPressed: _speaking ? null : () => _read(item),
                        style: IconButton.styleFrom(
                          minimumSize: const Size(44, 44),
                        ),
                        icon: const AppIcon(LucideIcons.volume2, size: 18),
                      ),
                      Semantics(
                        button: true,
                        label: t('calls.ambientReadSpeed').replaceAll(
                          '{rate}',
                          interpretationReadSpeedLabel(_readSpeed),
                        ),
                        excludeSemantics: true,
                        child: TextButton(
                          key: const ValueKey('interpretation-read-speed'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(44, 44),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          onPressed: () {
                            _update(
                              () => _readSpeed = nextInterpretationReadSpeed(
                                _readSpeed,
                              ),
                            );
                            _savePrefs();
                          },
                          child: Text(interpretationReadSpeedLabel(_readSpeed)),
                        ),
                      ),
                    ],
                  )
                else if (item.failed)
                  TextButton(
                    onPressed: () => _translate(item),
                    child: Text(t('common.retry')),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _panel(Widget child, {EdgeInsets padding = const EdgeInsets.all(12)}) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(20),
      ),
      child: child,
    );
  }

  void _privacy() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(t('calls.dataTransparency')),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              t(
                _voiceMode
                    ? 'calls.ambientVoicePrivacy'
                    : _auto
                    ? 'calls.ambientAutoPrivacy'
                    : 'calls.ambientPrivacy',
              ),
            ),
            const SizedBox(height: 12),
            Text(t('calls.ambientLocalHistory')),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(t('common.close')),
          ),
        ],
      ),
    );
  }

  Widget _settings(bool wide, {bool compact = false}) {
    final colors = Theme.of(context).colorScheme;
    final source = _language(
      _source,
      t(_mode != 'listen' ? 'calls.ambientOther' : 'calls.spokenLanguage'),
      true,
    );
    final target = _language(
      _target,
      t(_mode != 'listen' ? 'calls.ambientYou' : 'calls.targetLanguage'),
      false,
    );
    final swap = IconButton(
      tooltip: t('calls.ambientSwap'),
      style: IconButton.styleFrom(
        backgroundColor: colors.surfaceContainerLow,
        foregroundColor: colors.brightness == Brightness.dark
            ? colors.secondary
            : colors.primary,
        fixedSize: const Size(44, 44),
        minimumSize: const Size(44, 44),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: colors.outlineVariant),
        ),
      ),
      onPressed:
          _active || _speaking || _connecting || _stopping != null || !_canSwap
          ? null
          : () {
              _update(() {
                final source = _source;
                _source = _target;
                _target = source;
              });
              _savePrefs();
            },
      icon: Icon(wide ? LucideIcons.arrowUpDown : LucideIcons.arrowLeftRight),
    );
    return _panel(
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final choices = <Widget>[
                  for (final entry in const [
                    ('auto', 'calls.ambientAuto', LucideIcons.audioLines),
                    (
                      'conversation',
                      'calls.ambientManual',
                      LucideIcons.messagesSquare,
                    ),
                    ('listen', 'calls.ambientListen', LucideIcons.headphones),
                  ])
                    Semantics(
                      selected: _mode == entry.$1,
                      button: true,
                      child: SizedBox(
                        height: compact
                            ? 48
                            : wide
                            ? 52
                            : 54,
                        child: FilledButton(
                          key: ValueKey('interpretation-mode-${entry.$1}'),
                          style: FilledButton.styleFrom(
                            backgroundColor: _mode == entry.$1
                                ? colors.primary
                                : Colors.transparent,
                            foregroundColor: _mode == entry.$1
                                ? colors.onPrimary
                                : colors.onSurfaceVariant,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(11),
                            ),
                            padding: EdgeInsets.symmetric(
                              horizontal: wide ? 10 : 2,
                              vertical: 2,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed:
                              _active ||
                                  _speaking ||
                                  _connecting ||
                                  _stopping != null
                              ? null
                              : () => _changeMode(entry.$1),
                          child: wide
                              ? Row(
                                  children: [
                                    Icon(entry.$3, size: 17),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        t(entry.$2),
                                        softWrap: true,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    if (_mode == entry.$1)
                                      const AppIcon(
                                        LucideIcons.check,
                                        size: 16,
                                      ),
                                  ],
                                )
                              : Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(entry.$3, size: compact ? 14 : 17),
                                    const SizedBox(height: 2),
                                    Flexible(
                                      child: Text(
                                        t(entry.$2),
                                        textAlign: TextAlign.center,
                                        softWrap: true,
                                        style: TextStyle(
                                          fontSize: compact ? 10 : 11,
                                          height: 1.05,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                    ),
                ];
                return wide
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < choices.length; i++) ...[
                            if (i > 0) const SizedBox(height: 3),
                            choices[i],
                          ],
                        ],
                      )
                    : Row(
                        children: [
                          for (var i = 0; i < choices.length; i++) ...[
                            if (i > 0) const SizedBox(width: 3),
                            Expanded(child: choices[i]),
                          ],
                        ],
                      );
              },
            ),
          ),
          if (wide) ...[
            const SizedBox(height: 14),
            Text(
              t(
                _auto
                    ? 'calls.ambientAutoHint'
                    : _conversation
                    ? 'calls.ambientConversationHint'
                    : 'calls.ambientListenHint',
              ),
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ],
          SizedBox(height: compact ? 6 : 12),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
            ),
            child: wide
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      source,
                      Center(child: swap),
                      target,
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: source),
                      const SizedBox(width: 4),
                      swap,
                      const SizedBox(width: 4),
                      Expanded(child: target),
                    ],
                  ),
          ),
          if (_auto) ...[
            Material(
              color: Colors.transparent,
              child: SwitchListTile.adaptive(
                key: const ValueKey('interpretation-speaker-toggle'),
                contentPadding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                title: Text(
                  t('calls.ambientVoiceToggle'),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                value: _voiceMode,
                onChanged:
                    _active ||
                        _connecting ||
                        _speaking ||
                        _stopping != null ||
                        !_voiceSupported
                    ? null
                    : (value) => _update(() => _preferVoice = value),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                t(
                  !_voiceSupported
                      ? 'calls.ambientVoiceUnsupported'
                      : _voiceMode
                      ? 'calls.ambientVoiceConsent'
                      : 'calls.ambientAutoConsent',
                ),
                style: TextStyle(
                  color: colors.onSurfaceVariant,
                  fontSize: 10,
                  height: 1.2,
                ),
              ),
            ),
          ],
          if (interpretationLanguageBase(_source) ==
              interpretationLanguageBase(_target))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                t('calls.ambientSameLanguage'),
                style: TextStyle(color: colors.error, fontSize: 12),
              ),
            ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  minimumSize: const Size(44, 44),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: _privacy,
                icon: const Icon(Icons.verified_user_outlined, size: 15),
                label: Text(
                  t('calls.dataTransparency'),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              TextButton.icon(
                key: const ValueKey('interpretation-open-phrasebook'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(44, 44),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PhrasebookScreen(api: widget.api),
                  ),
                ),
                icon: const AppIcon(LucideIcons.bookOpen, size: 15),
                label: Text(
                  t('phrasebook.title'),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ],
      ),
      padding: EdgeInsets.all(compact ? 8 : 12),
    );
  }

  Widget _transcriptPanel(
    bool wide, {
    bool embedded = false,
    double minBodyHeight = 120,
  }) {
    final colors = Theme.of(context).colorScheme;
    final accent = colors.brightness == Brightness.dark
        ? colors.secondary
        : colors.primary;
    final body = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: ColoredBox(
        color: colors.surfaceContainerLowest,
        child: _segments.isEmpty && _partial.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: wide ? 110 : 56,
                        height: wide ? 110 : 56,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.primaryContainer.withValues(alpha: .6),
                          border: Border.all(
                            color: colors.primary.withValues(alpha: .14),
                          ),
                        ),
                        child: AppIcon(
                          LucideIcons.languages,
                          key: const ValueKey(
                            'interpretation-transcript-empty-icon',
                          ),
                          size: wide ? 46 : 28,
                          color: accent,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _status,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 300),
                        child: Text(
                          t('calls.ambientEmpty'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 12,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : ListView(
                controller: embedded ? null : _scroll,
                primary: false,
                shrinkWrap: embedded,
                physics: embedded ? const NeverScrollableScrollPhysics() : null,
                padding: EdgeInsets.all(wide ? 14 : 7),
                children: [
                  ..._segments.map((item) => _bubble(item, wide ? 800 : 520)),
                  if (_partial.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer.withValues(alpha: .4),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t('calls.listening'),
                            style: TextStyle(
                              color: accent,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _partial,
                            style: TextStyle(color: colors.onSurface),
                          ),
                          if (_draft != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              _draft!.translation,
                              style: TextStyle(
                                color: colors.onSurface,
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              t('calls.ambientPreview'),
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
      ),
    );
    return _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AppIcon(LucideIcons.captions, size: 19, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  t('calls.ambientTranscript'),
                  softWrap: true,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
              if (_segments.isNotEmpty)
                Text(
                  '${_segments.length}',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              IconButton(
                tooltip: t('calls.ambientClear'),
                onPressed: _segments.isEmpty && _partial.isEmpty
                    ? null
                    : _clear,
                icon: const AppIcon(LucideIcons.trash2, size: 19),
              ),
            ],
          ),
          Divider(height: 1, color: colors.outlineVariant),
          if (embedded)
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: minBodyHeight),
              child: body,
            )
          else
            Expanded(child: body),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                t(_error!),
                style: TextStyle(color: colors.error, fontSize: 12),
              ),
            ),
        ],
      ),
      padding: EdgeInsets.all(wide ? 16 : 8),
    );
  }

  Future<void> _export() async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              Uint8List.fromList(utf8.encode(_transcript)),
              mimeType: 'text/plain',
            ),
          ],
          fileNameOverrides: ['chatnet-interpretation.txt'],
        ),
      );
    } catch (_) {
      _update(() => _error = 'calls.ambientActionError');
    }
  }

  Widget _controlPanel(bool wide, {bool compact = false}) {
    final last = _latest();
    final colors = Theme.of(context).colorScheme;
    Widget tool(IconData icon, String label, VoidCallback? action) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Tooltip(
          message: label,
          child: SizedBox(
            height: compact ? 44 : 56,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.onSurfaceVariant,
                backgroundColor: colors.surfaceContainerLow,
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                side: BorderSide(color: colors.outlineVariant),
              ),
              onPressed: action,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18),
                  if (!compact) ...[
                    const SizedBox(height: 3),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10,
                        height: 1.1,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return _panel(
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _controls(compact: compact || !wide),
          const SizedBox(height: 5),
          Divider(height: 1, color: colors.outlineVariant),
          const SizedBox(height: 5),
          Row(
            children: [
              tool(
                LucideIcons.switchCamera,
                t('calls.ambientFace'),
                _mode != 'listen' ? () => _full(true) : null,
              ),
              tool(
                LucideIcons.volume2,
                t('calls.ambientRead'),
                last == null || _speaking ? null : () => _read(last),
              ),
              tool(
                LucideIcons.share2,
                t('common.download'),
                last == null ? null : _export,
              ),
              tool(
                LucideIcons.save,
                t('common.save'),
                last == null || _active || _connecting || _storageKey == null
                    ? null
                    : _save,
              ),
            ],
          ),
        ],
      ),
      padding: EdgeInsets.all(
        wide
            ? 14
            : compact
            ? 5
            : 8,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.liveTarget != null) return _liveView();
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        final compact = constraints.maxHeight < 620;
        final scrollHeader =
            !wide &&
            compact &&
            MediaQuery.textScalerOf(context).scale(14) >= 21;
        final padding = wide ? 12.0 : 6.0;
        final header = _panel(
          Row(
            children: [
              Container(
                width: wide ? 48 : 40,
                height: wide ? 48 : 40,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: AppIcon(
                  LucideIcons.audioLines,
                  color: colors.onPrimaryContainer,
                  size: 24,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t('calls.ambientTitle'),
                      softWrap: true,
                      style: TextStyle(
                        fontSize: wide ? 21 : 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (wide)
                      Text(
                        t('calls.ambientHint'),
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: t('calls.historyShort'),
                style: IconButton.styleFrom(
                  fixedSize: const Size(40, 40),
                  backgroundColor: colors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: colors.outlineVariant),
                  ),
                ),
                onPressed: _storageKey == null ? null : _showHistory,
                icon: const AppIcon(LucideIcons.history),
              ),
              IconButton(
                tooltip: t('calls.ambientFullscreen'),
                style: IconButton.styleFrom(
                  fixedSize: const Size(40, 40),
                  backgroundColor: colors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: colors.outlineVariant),
                  ),
                ),
                onPressed: () => _full(false),
                icon: const AppIcon(LucideIcons.maximize),
              ),
            ],
          ),
          padding: EdgeInsets.all(wide ? 14 : 8),
        );
        return ColoredBox(
          color: colors.surfaceContainerLow,
          child: Padding(
            padding: EdgeInsets.all(padding),
            child: Column(
              key: const ValueKey('ambient-interpretation-screen'),
              children: [
                if (!scrollHeader) ...[header, const SizedBox(height: 8)],
                Expanded(
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              width: (constraints.maxWidth * .25).clamp(
                                220.0,
                                260.0,
                              ),
                              child: Column(
                                children: [
                                  Expanded(
                                    child: SingleChildScrollView(
                                      child: _settings(true),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  _controlPanel(true, compact: compact),
                                ],
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(child: _transcriptPanel(true)),
                          ],
                        )
                      : Column(
                          children: [
                            Expanded(
                              child: LayoutBuilder(
                                builder: (context, area) {
                                  return Scrollbar(
                                    controller: _scroll,
                                    thumbVisibility: true,
                                    child: SingleChildScrollView(
                                      key: const ValueKey(
                                        'interpretation-mobile-scroll',
                                      ),
                                      controller: _scroll,
                                      padding: const EdgeInsets.only(right: 3),
                                      physics: const ClampingScrollPhysics(),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          if (scrollHeader) ...[
                                            header,
                                            const SizedBox(height: 8),
                                          ],
                                          OutlinedButton.icon(
                                            key: const ValueKey(
                                              'interpretation-settings-toggle',
                                            ),
                                            onPressed: () => _update(
                                              () => _settingsExpanded =
                                                  !_settingsExpanded,
                                            ),
                                            icon: AppIcon(
                                              _settingsExpanded
                                                  ? LucideIcons.chevronUp
                                                  : LucideIcons.chevronDown,
                                              size: 18,
                                            ),
                                            label: Text(
                                              '${t('common.settings')} · ${_source.toUpperCase()} ↔ ${_target.toUpperCase()}',
                                            ),
                                          ),
                                          if (_settingsExpanded) ...[
                                            _settings(false, compact: true),
                                            const SizedBox(height: 6),
                                          ],
                                          _transcriptPanel(
                                            false,
                                            embedded: true,
                                            minBodyHeight: (area.maxHeight - 90)
                                                .clamp(220.0, 700.0),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                            const SizedBox(height: 6),
                            _controlPanel(false, compact: true),
                          ],
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _preview.reset(notify: false);
    final live = _live;
    if (live != null) unawaited(live.stop());
    _live = null;
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    _restart?.cancel();
    _pending.clear();
    unawaited(_speech.cancel(_owner).catchError((Object _) {}));
    if (_speaking) {
      unawaited(_tts.stop().then<void>((_) {}).catchError((Object _) {}));
    }
    _changes.dispose();
    _scroll.dispose();
    super.dispose();
  }
}

/// AI-011: read-aloud speeds shown to people, in tap order.
const interpretationReadSpeeds = <double>[0.75, 1, 1.25];

double nextInterpretationReadSpeed(double current) {
  final index = interpretationReadSpeeds.indexOf(current);
  final next = (index + 1) % interpretationReadSpeeds.length;
  return interpretationReadSpeeds[next];
}

/// flutter_tts uses 0.5 as the normal rate on iOS and Android.
double interpretationTtsRate(double speed) => 0.5 * speed;

/// Order-free key so swapping source and target keeps the same speed.
String interpretationPairKey(String source, String target) {
  final pair = [
    interpretationLanguageBase(source),
    interpretationLanguageBase(target),
  ]..sort();
  return pair.join('|');
}

String interpretationReadSpeedLabel(double speed) =>
    '${speed == speed.roundToDouble() ? speed.toInt() : speed}×';
