part of '../interpretation_screen.dart';

/// Preferences, listening, translation and saved history.
extension _InterpretationSession on _InterpretationScreenState {
  bool get _conversation => _mode == 'conversation';

  bool get _auto => _mode == 'auto';

  bool get _liveDialog => widget.liveTarget != null;

  bool get _voiceSupported => canDistinguishSpeakers(_source, _target);

  bool get _voiceMode => _auto && _preferVoice && _voiceSupported;

  String get _calibrationKey => switch (_calibration) {
    'self' => 'calls.ambientVoiceSelf',
    'other' => 'calls.ambientVoiceOther',
    'checking' => 'calls.ambientVoiceChecking',
    'uncertain' => 'calls.ambientVoiceUncertain',
    _ => 'calls.ambientVoiceReady',
  };

  String t(String key) => tr(context, key);

  String? get _storageKey {
    final id = widget.api.user['id'];
    return id is int && id > 0 ? 'chatnet.interpretation.history.$id' : null;
  }

  double get _readSpeed =>
      _pairReadSpeeds[interpretationPairKey(_source, _target)] ?? 1;

  set _readSpeed(double value) =>
      _pairReadSpeeds[interpretationPairKey(_source, _target)] = value;

  /// AI-003: the chosen mode and language pair survive the next session.
  String? get _prefsKey {
    final id = widget.api.user['id'];
    return id is int && id > 0 ? 'chatnet.interpretation.prefs.$id' : null;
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
    _rebuild(fn);
    _changes.value++;
    if (follow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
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
      'vi' => '$day/$month/$year',
      _ => MaterialLocalizations.of(context).formatCompactDate(timestamp),
    };
    return '$date ${two(timestamp.hour)}:${two(timestamp.minute)}:${two(timestamp.second)}';
  }
}
