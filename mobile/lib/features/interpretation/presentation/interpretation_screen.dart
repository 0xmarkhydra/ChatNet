import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:share_plus/share_plus.dart';
import 'package:soco/core/widgets/app_icon.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../data/interpretation_speech.dart';
import '../data/ambient_live.dart';
import '../data/interpretation_playback.dart';
import '../data/interpretation_languages.dart';
import '../data/interpretation_preview.dart';
import 'phrasebook_screen.dart';

part 'interpretation_screen/interpretation_session.dart';
part 'interpretation_screen/interpretation_languages.dart';
part 'interpretation_screen/interpretation_controls.dart';
part 'interpretation_screen/interpretation_page.dart';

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
    this.standalone = false,
  });
  final Api api;
  final bool visible;

  /// A pushed page with its own app bar, not the tab inside Explore.
  final bool standalone;
  final String? liveTarget;

  @override
  State<InterpretationScreen> createState() => _InterpretationScreenState();
}

class _InterpretationScreenState extends State<InterpretationScreen>
    with WidgetsBindingObserver {
  /// Part files extend this state; they rebuild through here because
  /// setState is protected.
  void _rebuild(VoidCallback fn) => setState(fn);

  final _owner = Object();
  final _speech = InterpretationSpeech.instance;
  final _tts = FlutterTts();
  final _scroll = ScrollController();
  final _changes = ValueNotifier<int>(0);
  final _segments = <_Segment>[];
  final _pending = <_Segment>{};
  String _mode = 'auto';

  bool _preferVoice = true;

  bool _audioEnabled = true, _audioUnavailable = false, _playing = false;
  Timer? _reconnect;

  String? _calibration;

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

  /// UP-04: read speed is remembered per language pair.
  final _pairReadSpeeds = <String, double>{};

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

  @override
  Widget build(BuildContext context) {
    if (widget.liveTarget != null) return _liveView();
    if (!widget.standalone) return _page();
    return Scaffold(
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        scene: SkyScene.explore,
        title: t('calls.ambientTab'),
        subtitle: '${_languages[_source]!.$2} · ${_languages[_target]!.$2}',
        actions: _headerActions(null),
      ),
      body: SafeArea(top: false, child: _page()),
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
