part of '../interpretation_screen.dart';

/// Tools and the page layout.
extension _InterpretationPage on _InterpretationScreenState {
  List<Widget> _headerActions(ButtonStyle? style) => [
    IconButton(
      tooltip: t('calls.historyShort'),
      style: style,
      onPressed: _storageKey == null ? null : _showHistory,
      icon: const AppIcon(LucideIcons.history),
    ),
    IconButton(
      tooltip: t('calls.ambientFullscreen'),
      style: style,
      onPressed: () => _full(false),
      icon: const AppIcon(LucideIcons.maximize),
    ),
  ];

  /// Explore's extra tools live behind one button, where the modal keeps audio.
  Widget _tools() => IconButton.outlined(
    key: const ValueKey('interpretation-tools'),
    tooltip: t('calls.ambientMore'),
    constraints: const BoxConstraints.tightFor(width: 48, height: 48),
    onPressed: _openTools,
    icon: const AppIcon(LucideIcons.ellipsis),
  );

  /// A full-width sheet keeps long labels readable on small phones.
  Future<void> _openTools() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: context.sovo.surface,
    builder: (sheetContext) => SafeArea(
      child: ValueListenableBuilder<int>(
        valueListenable: _changes,
        builder: (_, _, _) => _toolList(sheetContext),
      ),
    ),
  );

  Widget _toolList(BuildContext sheetContext) {
    final last = _latest();
    final idle = !_settingsLocked;
    Widget item(Key key, IconData icon, String label, VoidCallback? action) =>
        ListTile(
          key: key,
          leading: AppIcon(icon, size: 20),
          title: Text(label),
          enabled: action != null,
          onTap: action == null
              ? null
              : () {
                  Navigator.of(sheetContext).pop();
                  action();
                },
        );
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 8),
      children: [
        if (_auto)
          SwitchListTile.adaptive(
            key: const ValueKey('interpretation-speaker-toggle'),
            secondary: const AppIcon(LucideIcons.usersRound, size: 20),
            title: Text(t('calls.ambientVoiceToggle')),
            value: _voiceMode,
            onChanged: !idle || !_voiceSupported
                ? null
                : (value) => _update(() => _preferVoice = value),
          ),
        if (!widget.standalone) ...[
          item(
            const ValueKey('interpretation-tool-history'),
            LucideIcons.history,
            t('calls.historyShort'),
            _storageKey == null ? null : _showHistory,
          ),
          item(
            const ValueKey('interpretation-tool-fullscreen'),
            LucideIcons.maximize,
            t('calls.ambientFullscreen'),
            () => _full(false),
          ),
        ],
        item(
          const ValueKey('interpretation-tool-face'),
          LucideIcons.switchCamera,
          t('calls.ambientFace'),
          _mode != 'listen' ? () => _full(true) : null,
        ),
        item(
          const ValueKey('interpretation-tool-read'),
          LucideIcons.volume2,
          t('calls.ambientRead'),
          last == null || _speaking ? null : () => _read(last),
        ),
        item(
          const ValueKey('interpretation-tool-download'),
          LucideIcons.share2,
          t('common.download'),
          last == null ? null : _export,
        ),
        item(
          const ValueKey('interpretation-tool-save'),
          LucideIcons.save,
          t('common.save'),
          last == null || _active || _connecting || _storageKey == null
              ? null
              : _save,
        ),
        item(
          const ValueKey('interpretation-tool-clear'),
          LucideIcons.trash2,
          t('calls.ambientClear'),
          _segments.isEmpty && _partial.isEmpty ? null : _clear,
        ),
        const Divider(height: 1),
        item(
          const ValueKey('interpretation-open-phrasebook'),
          LucideIcons.bookOpen,
          t('phrasebook.title'),
          () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => PhrasebookScreen(api: widget.api),
            ),
          ),
        ),
        item(
          const ValueKey('interpretation-privacy'),
          LucideIcons.shieldCheck,
          t('calls.dataTransparency'),
          _privacy,
        ),
      ],
    );
  }

  /// Explore uses the floating button's modal layout, plus its own modes.
  Widget _page() {
    final colors = Theme.of(context).colorScheme;
    final accent = colors.brightness == Brightness.dark
        ? colors.secondary
        : colors.primary;
    final idle = !_settingsLocked;
    final listen = _mode == 'listen';
    final pair = Row(
      children: [
        Expanded(
          child: _language(
            _source,
            t(!listen ? 'calls.ambientOther' : 'calls.spokenLanguage'),
            true,
          ),
        ),
        IconButton(
          key: const ValueKey('interpretation-language-swap'),
          tooltip: t('calls.ambientSwap'),
          style: IconButton.styleFrom(foregroundColor: accent),
          onPressed: idle && _canSwap
              ? () {
                  _update(() {
                    final source = _source;
                    _source = _target;
                    _target = source;
                  });
                  _savePrefs();
                }
              : null,
          icon: const AppIcon(LucideIcons.arrowLeftRight, size: 18),
        ),
        Expanded(
          child: _language(
            _target,
            t(!listen ? 'calls.ambientYou' : 'calls.targetLanguage'),
            false,
          ),
        ),
      ],
    );
    final modes = Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final (mode, label) in const [
          ('auto', 'calls.ambientAuto'),
          ('conversation', 'calls.ambientManual'),
          ('listen', 'calls.ambientListen'),
        ])
          ChoiceChip(
            key: ValueKey('interpretation-mode-$mode'),
            label: Text(t(label)),
            selected: _mode == mode,
            visualDensity: VisualDensity.compact,
            labelPadding: const EdgeInsets.symmetric(horizontal: 4),
            materialTapTargetSize: MaterialTapTargetSize.padded,
            onSelected: _settingsLocked ? null : (_) => _changeMode(mode),
          ),
      ],
    );
    final enabled =
        _stopping == null &&
        !_speaking &&
        interpretationLanguageBase(_source) !=
            interpretationLanguageBase(_target);
    Widget talk(
      String label,
      IconData icon,
      VoidCallback? onPressed, {
      bool outlined = false,
      bool destructive = false,
    }) {
      final child = Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AppIcon(icon, size: 19),
          const SizedBox(width: 6),
          Flexible(child: Text(label, textAlign: TextAlign.center)),
        ],
      );
      if (outlined) {
        return OutlinedButton(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 48),
            padding: const EdgeInsets.all(8),
          ),
          onPressed: onPressed,
          child: child,
        );
      }
      return FilledButton(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.all(8),
          backgroundColor: destructive ? colors.error : colors.primary,
          foregroundColor: destructive ? colors.onError : colors.onPrimary,
        ),
        onPressed: onPressed,
        child: child,
      );
    }

    final Widget main;
    if (_speaking) {
      main = talk(
        t('calls.ambientStopRead'),
        LucideIcons.circleStop,
        _stopPlayback,
        outlined: true,
      );
    } else if (_connecting) {
      main = talk(
        t('common.cancel'),
        LucideIcons.square,
        _stop,
        destructive: true,
      );
    } else if (_active) {
      main = talk(
        t('calls.ambientStop'),
        LucideIcons.square,
        _stop,
        destructive: true,
      );
    } else if (_conversation) {
      main = Row(
        children: [
          Expanded(
            child: talk(
              t('calls.ambientYou'),
              LucideIcons.mic,
              enabled ? () => _start(true) : null,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: talk(
              t('calls.ambientOther'),
              LucideIcons.mic,
              enabled ? () => _start(false) : null,
              outlined: true,
            ),
          ),
        ],
      );
    } else {
      main = talk(
        t(_auto ? 'calls.ambientAutoStart' : 'calls.ambientStart'),
        LucideIcons.mic,
        enabled ? () => _start(false) : null,
      );
    }
    final actions = Row(
      children: [
        _tools(),
        const SizedBox(width: 8),
        Expanded(child: main),
      ],
    );
    final duration =
        '${(_elapsed ~/ 60).toString().padLeft(2, '0')}:${(_elapsed % 60).toString().padLeft(2, '0')}';
    final status = Semantics(
      key: const ValueKey('interpretation-status-live'),
      container: true,
      liveRegion: true,
      child: Text(
        _active ? '$_status · $duration' : _status,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
      ),
    );
    final consent = Text(
      t(
        _auto
            ? (!_voiceSupported
                  ? 'calls.ambientVoiceUnsupported'
                  : _voiceMode
                  ? 'calls.ambientVoiceConsent'
                  : 'calls.ambientAutoConsent')
            : _conversation
            ? 'calls.ambientConversationHint'
            : 'calls.ambientListenHint',
      ),
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
    );
    return ColoredBox(
      key: const ValueKey('ambient-interpretation-screen'),
      color: context.sovo.bg,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: LayoutBuilder(
              builder: (context, bounds) {
                // As in the modal, short screens and large text scroll the top.
                final small =
                    bounds.maxHeight < 480 ||
                    MediaQuery.textScalerOf(context).scale(14) > 18;
                final body = ListView(
                  key: const ValueKey('interpretation-mobile-scroll'),
                  controller: _scroll,
                  padding: const EdgeInsets.all(10),
                  children: [
                    if (small) ...[
                      modes,
                      const SizedBox(height: 8),
                      pair,
                      const SizedBox(height: 10),
                      consent,
                    ],
                    if (_segments.isEmpty && _partial.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Column(
                          children: [
                            AppIcon(
                              LucideIcons.languages,
                              key: const ValueKey(
                                'interpretation-transcript-empty-icon',
                              ),
                              size: 36,
                              color: accent,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              t('calls.ambientEmpty'),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ..._segments.map(_bubble),
                    if (_partial.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: context.sovo.primarySoft,
                          borderRadius: BorderRadius.circular(
                            SocoTokens.radiusLg,
                          ),
                          border: Border.all(color: context.sovo.line),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t('calls.listening'),
                              style: TextStyle(
                                color: accent,
                                fontSize: SocoTokens.caption,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _partial,
                              style: TextStyle(
                                fontSize: SocoTokens.body,
                                height: 1.5,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            if (_draft != null) ...[
                              Text(
                                _draft!.translation,
                                style: const TextStyle(
                                  fontSize: SocoTokens.page,
                                  height: 1.45,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                t('calls.ambientPreview'),
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                  fontSize: SocoTokens.caption,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                );
                final notices = [
                  if (_error != null)
                    Semantics(
                      key: const ValueKey('interpretation-error'),
                      liveRegion: true,
                      child: Text(
                        t(_error!),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: SocoTokens.body,
                          color: colors.error,
                        ),
                      ),
                    ),
                  if (interpretationLanguageBase(_source) ==
                      interpretationLanguageBase(_target))
                    Text(
                      t('calls.ambientSameLanguage'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: colors.error),
                    ),
                ];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!small) ...[
                      modes,
                      const SizedBox(height: 8),
                      pair,
                      const SizedBox(height: 8),
                    ],
                    Expanded(child: body),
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
        ),
      ),
    );
  }
}
