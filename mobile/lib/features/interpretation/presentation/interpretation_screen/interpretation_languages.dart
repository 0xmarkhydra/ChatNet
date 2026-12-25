part of '../interpretation_screen.dart';

/// History sheet, language pickers and status.
extension _InterpretationLanguages on _InterpretationScreenState {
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
                                      ? context.sovo.primarySoft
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
                                        fontSize: SocoTokens.body,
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
                                            color: context.sovo.accent,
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
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: context.sovo.text2,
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
                        color: context.sovo.primarySoft,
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
                          fontSize: SocoTokens.body,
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
}
