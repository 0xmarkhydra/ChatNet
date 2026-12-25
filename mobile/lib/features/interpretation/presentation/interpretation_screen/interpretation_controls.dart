part of '../interpretation_screen.dart';

/// Controls, full screen, face-to-face view and bubbles.
extension _InterpretationControls on _InterpretationScreenState {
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
          AppIcon(icon, size: 19),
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
      useSafeArea: false,
      builder: (dialogContext) => Dialog.fullscreen(
        backgroundColor: context.sovo.bg,
        child: ValueListenableBuilder<int>(
          valueListenable: _changes,
          builder: (_, _, _) =>
              face ? _faceToFace(dialogContext) : _largeText(dialogContext),
        ),
      ),
    );
  }

  Widget _closeFull(BuildContext dialogContext, Color color) => IconButton(
    tooltip: t('common.close'),
    style: IconButton.styleFrom(
      fixedSize: const Size.square(48),
      foregroundColor: color,
      backgroundColor: Colors.transparent,
    ),
    onPressed: () => Navigator.of(dialogContext).pop(),
    icon: const AppIcon(LucideIcons.x),
  );

  Widget _fullControls() => SovoBottomBar(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: SocoTokens.space2),
            child: Text(
              t(_error!),
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        _controls(showClear: true),
      ],
    ),
  );

  /// Two halves on one phone; the far half is turned to the other person.
  Widget _faceToFace(BuildContext dialogContext) {
    Widget half(_Segment? item, {required bool far}) {
      final ink = far ? SkyColors.ink : context.sovo.text;
      final soft = far ? SkyColors.inkSoft : context.sovo.text2;
      final language =
          _languages[item?.target ?? (far ? _target : _source)]?.$2;
      final audience = t(far ? 'calls.ambientOther' : 'calls.ambientYou');
      final translation = item?.translation ?? t('calls.ambientEmpty');
      final original = item?.original.trim() ?? '';
      return Expanded(
        child: ColoredBox(
          color: far ? SovoTileColors.violet : context.sovo.bg,
          child: SafeArea(
            top: far,
            bottom: false,
            child: RotatedBox(
              quarterTurns: far ? 2 : 0,
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(SocoTokens.space4),
                  child: SizedBox(
                    width: double.infinity,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (language != null) ...[
                          Semantics(
                            header: true,
                            child: Text(
                              '$audience · $language',
                              style: TextStyle(
                                fontSize: SocoTokens.label,
                                fontWeight: FontWeight.w600,
                                color: far ? soft : context.sovo.accent,
                              ),
                            ),
                          ),
                          const SizedBox(height: SocoTokens.space2),
                        ],
                        Text(
                          translation,
                          style: TextStyle(
                            fontSize: 26,
                            height: 1.35,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                        if (original.isNotEmpty && original != translation) ...[
                          const SizedBox(height: SocoTokens.space3),
                          Text(
                            original,
                            style: TextStyle(fontSize: 15, color: soft),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        half(_latest(true), far: true),
        ColoredBox(
          color: context.sovo.surface,
          child: Row(
            children: [
              _closeFull(dialogContext, context.sovo.text),
              Expanded(
                child: Text(
                  '${t('calls.ambientFace')} · '
                  '${_source.toUpperCase()} ↔ ${_target.toUpperCase()}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: context.sovo.text,
                  ),
                ),
              ),
              const SizedBox(width: 48),
            ],
          ),
        ),
        half(_latest(false), far: false),
        _fullControls(),
      ],
    );
  }

  /// The translation in large type, to show to the other person.
  Widget _largeText(BuildContext dialogContext) {
    final item = _latest();
    final draft = _partial.isNotEmpty;
    final translation = draft
        ? (_draft?.translation ?? t('calls.translating'))
        : item?.translation ?? t('calls.ambientEmpty');
    final original = (draft ? _partial : item?.original ?? '').trim();
    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              const Positioned.fill(
                child: SkyBackdrop(scene: SkyScene.explore, waveHeight: 0),
              ),
              const Positioned.fill(
                child: ColoredBox(color: SkyColors.glassStrong),
              ),
              SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    Row(
                      children: [
                        _closeFull(dialogContext, SkyColors.ink),
                        Expanded(
                          child: Text(
                            t('calls.ambientLargeText'),
                            style: const TextStyle(
                              fontSize: SocoTokens.subtitle,
                              fontWeight: FontWeight.w600,
                              color: SkyColors.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(SocoTokens.space4),
                          child: SizedBox(
                            width: double.infinity,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  translation,
                                  style: const TextStyle(
                                    fontSize: SocoTokens.titleXxl,
                                    height: 1.35,
                                    fontWeight: FontWeight.w700,
                                    color: SkyColors.ink,
                                  ),
                                ),
                                if (original.isNotEmpty &&
                                    original != translation) ...[
                                  const SizedBox(height: SocoTokens.space5),
                                  Text(
                                    original,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      height: 1.45,
                                      color: SkyColors.inkSoft,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        _fullControls(),
      ],
    );
  }

  /// Same card as the live modal: original above, translation large below.
  Widget _bubble(_Segment item) {
    final colors = Theme.of(context).colorScheme;
    final sovo = context.sovo;
    final languages =
        '${_languages[item.source]!.$2} · ${_languages[item.target]!.$2}';
    final speaker = t(
      item.unknown
          ? 'calls.ambientVoiceUnknown'
          : item.byLanguage
          ? 'calls.ambientVoiceByLanguage'
          : item.self
          ? 'calls.ambientYou'
          : 'calls.ambientOther',
    );
    return Container(
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: item.self ? sovo.primarySoft : sovo.surface,
        borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
        border: Border.all(color: sovo.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            [
              if (_mode != 'listen') speaker,
              if (!item.unknown) languages,
            ].join(' · '),
            style: TextStyle(
              fontSize: SocoTokens.caption,
              fontWeight: FontWeight.w600,
              color: sovo.accent,
            ),
          ),
          const SizedBox(height: 4),
          if (item.original.isNotEmpty)
            Text(
              item.original,
              style: TextStyle(
                fontSize: SocoTokens.body,
                height: 1.5,
                color: colors.onSurfaceVariant,
              ),
            ),
          if (item.translation != null && !item.unknown)
            Text(
              item.translation!,
              style: const TextStyle(
                fontSize: SocoTokens.page,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            )
          else
            Text(
              item.unknown
                  ? t('calls.ambientVoiceChoose')
                  : t(
                      item.failed
                          ? 'calls.ambientTranslateError'
                          : 'calls.translating',
                    ),
              style: TextStyle(
                color: item.failed ? colors.error : sovo.text2,
                fontSize: SocoTokens.body,
                height: 1.45,
              ),
            ),
          if (item.unknown)
            _speakerChoices(item)
          else if (item.translation != null)
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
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
                      foregroundColor: sovo.accent,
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
                IconButton(
                  tooltip: t('common.copy'),
                  style: _plainIcon,
                  onPressed: () =>
                      Clipboard.setData(ClipboardData(text: item.translation!)),
                  icon: const AppIcon(LucideIcons.copy, size: 18),
                ),
                IconButton(
                  tooltip: t('calls.ambientRead'),
                  onPressed: _speaking ? null : () => _read(item),
                  style: IconButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    shape: const CircleBorder(),
                    foregroundColor: sovo.accent,
                    backgroundColor: item.self
                        ? sovo.surface
                        : sovo.primarySoft,
                  ),
                  icon: const AppIcon(LucideIcons.volume2, size: 18),
                ),
              ],
            )
          else if (item.failed)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => _translate(item),
                child: Text(t('common.retry')),
              ),
            ),
        ],
      ),
    );
  }

  ButtonStyle get _plainIcon => IconButton.styleFrom(
    minimumSize: const Size(44, 44),
    foregroundColor: context.sovo.text2,
    backgroundColor: Colors.transparent,
  );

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
}
