part of 'interpretation_screen.dart';

/// Both Explore and the shortcut leave the current page mounted underneath.
Future<void> showLiveInterpretation(
  BuildContext context,
  Api api, {
  String initialTarget = 'vi',
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (context) {
    final screen = InterpretationScreen(
      api: api,
      visible: true,
      liveTarget: initialTarget,
    );
    if (MediaQuery.sizeOf(context).width <= 760) {
      // Full screen on phones, kept clear of the notch and home indicator.
      return Dialog.fullscreen(child: SafeArea(child: screen));
    }
    return Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 720),
        child: screen,
      ),
    );
  },
);

extension _LiveView on _InterpretationScreenState {
  Widget _liveView() {
    final colors = Theme.of(context).colorScheme;
    final running = _active || _connecting;
    final idle = !running && _stopping == null;
    final pair = Row(
      children: [
        Expanded(child: _language(_source, t('calls.ambientOther'), true)),
        IconButton(
          key: const ValueKey('live-language-swap'),
          tooltip: t('calls.ambientSwap'),
          onPressed: idle && _canSwap
              ? () {
                  _clear();
                  _update(() {
                    final previousSource = _source;
                    _source = _target;
                    _target = previousSource;
                  });
                }
              : null,
          icon: const AppIcon(LucideIcons.arrowLeftRight, size: 18),
        ),
        Expanded(child: _language(_target, t('calls.ambientYou'), false)),
      ],
    );
    final heading = Row(
      children: [
        AppIcon(LucideIcons.languages, color: colors.primary, size: 23),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            t('calls.ambientTab'),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
        ),
        IconButton(
          key: const ValueKey('live-close'),
          tooltip: t('common.close'),
          onPressed: () => Navigator.of(context).pop(),
          icon: const AppIcon(LucideIcons.x, size: 22),
        ),
      ],
    );
    final actions = Row(
      children: [
        Semantics(
          toggled: _audioEnabled && !_audioUnavailable,
          child: IconButton.outlined(
            key: const ValueKey('live-audio'),
            tooltip: t('calls.ambientAudio'),
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            onPressed: _audioUnavailable
                ? null
                : () {
                    _update(() => _audioEnabled = !_audioEnabled);
                    _live?.playback?.setEnabled(_audioEnabled);
                  },
            icon: AppIcon(
              _audioEnabled && !_audioUnavailable
                  ? LucideIcons.volume2
                  : LucideIcons.volumeX,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FilledButton(
            key: const ValueKey('live-microphone'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 48),
              padding: const EdgeInsets.all(8),
              backgroundColor: running ? colors.error : colors.primary,
              foregroundColor: running ? colors.onError : colors.onPrimary,
            ),
            onPressed: running
                ? _stop
                : idle
                ? () => _start(false)
                : null,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AppIcon(
                  running ? LucideIcons.square : LucideIcons.mic,
                  size: 19,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    t(
                      _connecting
                          ? 'common.cancel'
                          : _active
                          ? 'calls.ambientStop'
                          : 'calls.ambientAutoStart',
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    final status = Semantics(
      liveRegion: true,
      child: Text(
        _playing ? t('calls.ambientPlaybackWait') : _status,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
      ),
    );
    final consent = Text(
      t('calls.ambientModalConsent'),
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
    );
    return PopScope<void>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) unawaited(_stop());
      },
      child: Padding(
        key: const ValueKey('ambient-interpretation-screen'),
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: LayoutBuilder(
          builder: (context, bounds) {
            // Let the selectors scroll on short landscapes and at large text sizes.
            final small =
                bounds.maxHeight < 480 ||
                MediaQuery.textScalerOf(context).scale(14) > 18;
            final body = ListView(
              key: const ValueKey('live-interpretation-log'),
              controller: _scroll,
              padding: const EdgeInsets.all(10),
              children: [
                if (small) ...[pair, const SizedBox(height: 10), consent],
                if (_segments.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Column(
                      children: [
                        AppIcon(
                          LucideIcons.languages,
                          size: 36,
                          color: colors.primary,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          t('calls.ambientEmpty'),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                for (final item in _segments)
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: item.self
                          ? BorderDirectional(
                              start: BorderSide(
                                color: colors.primary,
                                width: 3,
                              ),
                            )
                          : null,
                    ),
                    child: Semantics(
                      liveRegion: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (item.original.isNotEmpty)
                            Text(
                              item.original,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.5,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          if (item.translation != null)
                            Text(
                              item.translation!,
                              style: const TextStyle(
                                fontSize: 20,
                                height: 1.45,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
            // As on the web, problems show by the controls, not in the log.
            final notices = [
              if (_error != null)
                Semantics(
                  key: const ValueKey('live-error'),
                  liveRegion: true,
                  child: Text(
                    t(_error!),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: colors.error),
                  ),
                ),
              if (_audioUnavailable)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    t('calls.ambientAudioUnavailable'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
            ];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                heading,
                if (!small) ...[const SizedBox(height: 8), pair],
                const SizedBox(height: 8),
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: body,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                status,
                for (final notice in notices) ...[
                  const SizedBox(height: 4),
                  notice,
                ],
                const SizedBox(height: 6),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: actions,
                  ),
                ),
                if (!small) ...[const SizedBox(height: 6), consent],
              ],
            );
          },
        ),
      ),
    );
  }
}
