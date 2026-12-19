part of '../../../../chat_screen.dart';

/// Message translation choices and translation settings.
mixin _ChatTranslation on _ChatScreenBase {
  // View-only translation choices must survive replacement of message DTOs.
  final _originalMessageIds = <int>{};

  final _manualTranslationIds = <int>{};

  int _translationRevision = 0;

  @override
  String targetLanguage = 'vi';

  @override
  bool autoTranslate = true;

  @override
  void _clearTranslationChoices() {
    _translationRevision++;
    _originalMessageIds.clear();
    _manualTranslationIds.clear();
  }

  static final _translationLetters = RegExp(r'\p{L}', unicode: true);

  @override
  bool _canTranslateMessage(Json message) {
    final text = message['text']?.toString().trim() ?? '';
    return message['senderId'] != widget.api.user['id'] &&
        message['deleted'] != true &&
        !isGiphyMedia(text) &&
        _translationLetters.hasMatch(text);
  }

  @override
  bool _hasDistinctTranslation(Json message) {
    final original = message['text']?.toString().trim() ?? '';
    final translated = message['translatedText']?.toString().trim() ?? '';
    return _canTranslateMessage(message) &&
        message['translationLanguage'] == targetLanguage &&
        translated.isNotEmpty &&
        translated != original;
  }

  @override
  bool _showsTranslation(Json message) {
    final id = (message['id'] as num).toInt();
    return _hasDistinctTranslation(message) &&
        (autoTranslate || _manualTranslationIds.contains(id)) &&
        !_originalMessageIds.contains(id);
  }

  @override
  Future<void> _translateHistoryInBatches(
    List<Json> rows,
    String target,
    bool Function() current,
  ) async {
    final candidates = rows.reversed
        .where(
          (message) =>
              _canTranslateMessage(message) &&
              (message['translatedText']?.toString().isEmpty ?? true),
        )
        .toList();
    // Prioritize recent messages; avoid starting hundreds of translations at once.
    for (
      var offset = 0;
      offset < candidates.length && current() && autoTranslate;
      offset += 4
    ) {
      await Future.wait(
        candidates
            .skip(offset)
            .take(4)
            .map(
              (message) => _translate(message, target: target, silent: true),
            ),
      );
    }
  }

  Future<void> _translate(
    Json message, {
    String? target,
    bool silent = false,
  }) async {
    if (!_canTranslateMessage(message) || (silent && !autoTranslate)) return;
    final language = target ?? targetLanguage;
    final visit = messageLoadGeneration;
    final api = widget.api;
    final epoch = api.generation;
    final id = (message['id'] as num).toInt();
    final original = message['text'];
    final translationRevision = _translationRevision;
    try {
      final result = object(
        await widget.api.request('POST', '/api/translate', {
          'text': message['text'],
          'target': language,
          'messageId': message['id'],
        }),
      );
      if (!mounted ||
          visit != messageLoadGeneration ||
          language != targetLanguage ||
          !identical(api, widget.api) ||
          api.generation != epoch ||
          translationRevision != _translationRevision ||
          (silent && !autoTranslate)) {
        return;
      }
      setState(() {
        for (final row in [message, ...messages]) {
          if (row['id'] != id ||
              row['text'] != original ||
              row['deleted'] == true) {
            continue;
          }
          row['translatedText'] = result['translatedText'];
          row['translationLanguage'] = language;
        }
        if (!silent) {
          _manualTranslationIds.add(id);
          _originalMessageIds.remove(id);
        }
      });
    } catch (value) {
      if (!silent) _show(value.toString());
    }
  }

  Future<void> _saveTranslationSettings({String? target, bool? enabled}) async {
    final nextTarget = target ?? targetLanguage;
    final nextEnabled = enabled ?? autoTranslate;
    try {
      final updated = object(
        await widget.api.request('PUT', '/api/preferences', {
          'targetLanguage': nextTarget,
          'autoTranslate': nextEnabled,
          'appLocale': appLocale,
        }),
      );
      if (!mounted) return;
      setState(() {
        final language = updated['targetLanguage']?.toString() ?? nextTarget;
        if (targetLanguage != language) _clearTranslationChoices();
        targetLanguage = language;
        autoTranslate = updated['autoTranslate'] != false;
        if (!autoTranslate) _clearTranslationChoices();
        appLocale = updated['appLocale']?.toString() ?? appLocale;
        for (final message in messages) {
          if (message['translationLanguage'] != targetLanguage) {
            message.remove('translatedText');
          }
        }
      });
      recentHistory.clear();
      if (autoTranslate) {
        final visit = messageLoadGeneration;
        final language = targetLanguage;
        await _translateHistoryInBatches(
          messages,
          language,
          () =>
              mounted &&
              visit == messageLoadGeneration &&
              language == targetLanguage &&
              autoTranslate,
        );
      }
    } catch (value) {
      _show(value.toString());
    }
  }

  @override
  Future<void> _showTranslationSettings() async {
    var selected = targetLanguage;
    var enabled = autoTranslate;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final scheme = Theme.of(context).colorScheme;
          return SafeArea(
            child: ConstrainedBox(
              key: const ValueKey('chat-translation-sheet'),
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .8,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ChatSheetHeader(
                    title: tr(sheetContext, 'chat.translationSettingsTitle'),
                    closeKey: const ValueKey('chat-translation-close'),
                    onClose: () => Navigator.pop(sheetContext),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Material(
                        color: scheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(12),
                        clipBehavior: Clip.antiAlias,
                        child: ListTileTheme(
                          data: ListTileThemeData(
                            minTileHeight: 56,
                            visualDensity: VisualDensity.standard,
                            iconColor: scheme.primary,
                            subtitleTextStyle: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ListTile(
                                minTileHeight: 56,
                                visualDensity: VisualDensity.standard,
                                leading: const AppIcon(LucideIcons.sparkles),
                                title: Text(tr(context, 'translation.title')),
                                subtitle: Text(
                                  tr(context, 'translation.subtitle'),
                                ),
                                trailing: Switch(
                                  key: const ValueKey('chat-auto-translate'),
                                  value: enabled,
                                  onChanged: (value) {
                                    setSheetState(() => enabled = value);
                                    _saveTranslationSettings(enabled: value);
                                  },
                                ),
                              ),
                              const Divider(height: 1),
                              ConstrainedBox(
                                key: const ValueKey(
                                  'chat-translation-language',
                                ),
                                constraints: const BoxConstraints(
                                  minHeight: 56,
                                ),
                                child: ListTile(
                                  leading: const AppIcon(LucideIcons.languages),
                                  title: Text(
                                    tr(context, 'profile.translationLanguage'),
                                  ),
                                  subtitle: Text(languageName(selected)),
                                  trailing: const AppIcon(
                                    LucideIcons.chevronRight,
                                  ),
                                  onTap: () async {
                                    final target = await showLanguagePicker(
                                      sheetContext,
                                      selected: selected,
                                      title: tr(
                                        sheetContext,
                                        'profile.translationLanguage',
                                      ),
                                    );
                                    if (target == null || !context.mounted) {
                                      return;
                                    }
                                    setSheetState(() => selected = target);
                                    await _saveTranslationSettings(
                                      target: target,
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  void _toggleMessageTranslation(Json message) {
    if (!_canTranslateMessage(message)) return;
    final id = (message['id'] as num).toInt();
    if (_showsTranslation(message)) {
      setState(() => _originalMessageIds.add(id));
    } else if (_hasDistinctTranslation(message)) {
      setState(() {
        _manualTranslationIds.add(id);
        _originalMessageIds.remove(id);
      });
    } else {
      unawaited(_translate(message));
    }
  }
}
