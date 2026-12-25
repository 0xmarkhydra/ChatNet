import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api.dart';
import 'language_picker.dart' show languageName;
import 'localization.dart';
import 'core/theme/soco_tokens.dart';
import 'core/widgets/app_icon.dart';
import 'core/widgets/sovo_card.dart';
import 'core/theme/sovo_colors.dart';

/// Matches the PWA CallCenter translation settings nested under Danh bạ.
/// Preferences are device-local (never silently enable voice processing).
class CallTranslationSettingsScreen extends StatefulWidget {
  const CallTranslationSettingsScreen({
    super.key,
    required this.api,
    required this.onBack,
  });

  final Api api;
  final VoidCallback onBack;

  @override
  State<CallTranslationSettingsScreen> createState() =>
      _CallTranslationSettingsScreenState();
}

class _CallTranslationSettingsScreenState
    extends State<CallTranslationSettingsScreen> {
  static const _storage = FlutterSecureStorage();
  static const _enabledKey = 'chatnet.call.translation.autostart.v1';
  static const _languageKey = 'chatnet.call.target-language.v1';
  static const _captionKey = 'chatnet.call.subtitle-mode.v1';

  bool enabled = false;
  bool saving = false;
  String language = 'vi';
  String captions = 'both';
  String feedbackKey = '';
  List<String> languages = const ['vi', 'en', 'ja', 'ko'];

  static const labels = {
    'vi': 'Tiếng Việt',
    'en': 'English (United States)',
    'ja': '日本語 (Nhật)',
    'ko': '한국어 (Hàn)',
    'zh': '中文 (Trung)',
    'fr': 'Français (Pháp)',
    'de': 'Deutsch (Đức)',
    'es': 'Español (Tây Ban Nha)',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final saved = await Future.wait([
        _storage.read(key: _enabledKey),
        _storage.read(key: _languageKey),
        _storage.read(key: _captionKey),
      ]);
      if (mounted) {
        setState(() {
          enabled = saved[0] == 'true';
          language = saved[1] ?? 'vi';
          if (language.isNotEmpty) {
            languages = [
              ...{...languages, language},
            ];
          }
          captions = saved[2] ?? 'both';
        });
      }
    } catch (_) {
      // A device without secure storage can still render these controls.
    }
    try {
      final result = object(
        await widget.api.request('GET', '/api/calls/translation/languages'),
      );
      final values = result['languages'];
      if (!mounted || values is! List) return;
      setState(() {
        languages = [
          ...{...languages, ...values.whereType<String>(), language},
        ];
      });
    } catch (_) {
      // Keep the local language catalog if the AI service is offline.
    }
  }

  Future<void> _save() async {
    if (saving) return;
    setState(() {
      saving = true;
      feedbackKey = '';
    });
    try {
      await _storage.write(key: _enabledKey, value: enabled.toString());
      await _storage.write(key: _languageKey, value: language);
      await _storage.write(key: _captionKey, value: captions);
      if (mounted) {
        setState(() => feedbackKey = 'calls.settings.saved');
      }
    } catch (_) {
      if (mounted) {
        setState(() => feedbackKey = 'calls.settings.failed');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final ink = context.sovo.text;
    final secondary = context.sovo.text2;
    String copy(String key) => tr(context, 'calls.settings.$key');
    Widget field(String title, Widget child, {String? hint}) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: ink,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 5),
          child,
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                hint,
                style: TextStyle(fontSize: 12, color: secondary),
              ),
            ),
        ],
      ),
    );

    return ListView(
      key: const ValueKey('call-translation-screen'),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
      children: [
        SovoCard(
          child: Padding(
            padding: const EdgeInsets.all(SocoTokens.space4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  copy('title'),
                  style: TextStyle(
                    fontSize: SocoTokens.subtitle,
                    color: ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  copy('intro'),
                  style: TextStyle(fontSize: 12, color: secondary),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  key: const ValueKey('call-translation-auto'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(copy('auto')),
                  subtitle: Text(copy('consent')),
                  value: enabled,
                  onChanged: (next) => setState(() => enabled = next),
                ),
                const Divider(),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final spoken = field(
                      tr(context, 'calls.spokenLanguage'),
                      InputDecorator(
                        decoration: const InputDecoration(
                          constraints: BoxConstraints(minHeight: 48),
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 9,
                          ),
                          border: OutlineInputBorder(),
                        ),
                        child: Text(
                          copy('detect'),
                          style: TextStyle(color: secondary),
                        ),
                      ),
                    );
                    final target = field(
                      tr(context, 'calls.targetLanguage'),
                      DropdownButtonFormField<String>(
                        key: const ValueKey('call-translation-language'),
                        initialValue: languages.contains(language)
                            ? language
                            : languages.first,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          constraints: BoxConstraints(minHeight: 48),
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 9,
                          ),
                          border: OutlineInputBorder(),
                        ),
                        style: TextStyle(
                          fontFamily: 'Be Vietnam Pro',
                          fontSize: SocoTokens.label,
                          color: ink,
                        ),
                        dropdownColor: dark ? scheme.surface : null,
                        items: [
                          for (final code in languages)
                            DropdownMenuItem<String>(
                              value: code,
                              child: Text(
                                UiTranslations.localeOf(context) == 'vi'
                                    ? labels[code] ?? code
                                    : languageName(code),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) setState(() => language = value);
                        },
                      ),
                      hint: copy('languagesHint'),
                    );
                    final sideBySide =
                        constraints.maxWidth >= 308 &&
                        MediaQuery.textScalerOf(context).scale(14) <= 16;
                    return sideBySide
                        ? Row(
                            key: const ValueKey(
                              'call-translation-language-pair',
                            ),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: spoken),
                              const SizedBox(width: 10),
                              Expanded(child: target),
                            ],
                          )
                        : Column(
                            key: const ValueKey(
                              'call-translation-language-pair',
                            ),
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [spoken, target],
                          );
                  },
                ),
                field(
                  copy('captions'),
                  DropdownButtonFormField<String>(
                    key: const ValueKey('call-translation-captions'),
                    initialValue: captions,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      border: OutlineInputBorder(),
                    ),
                    style: TextStyle(
                      fontFamily: 'Be Vietnam Pro',
                      fontSize: SocoTokens.label,
                      color: ink,
                    ),
                    dropdownColor: dark ? scheme.surface : null,
                    items: [
                      DropdownMenuItem(
                        value: 'both',
                        child: Text(copy('captionsBoth')),
                      ),
                      DropdownMenuItem(
                        value: 'translated',
                        child: Text(copy('captionsTranslated')),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => captions = value);
                    },
                  ),
                ),
                field(
                  copy('voice'),
                  InputDecorator(
                    decoration: const InputDecoration(
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(),
                    ),
                    child: Text(
                      copy('voiceUnavailable'),
                      style: TextStyle(color: secondary),
                    ),
                  ),
                ),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton(
                      style: TextButton.styleFrom(
                        backgroundColor: dark
                            ? scheme.surfaceContainerHigh
                            : const Color(0xFFF2F4F8),
                        foregroundColor: secondary,
                        minimumSize: const Size(0, 44),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: widget.onBack,
                      child: Text(copy('cancel')),
                    ),
                    FilledButton.icon(
                      key: const ValueKey('call-translation-save'),
                      style: FilledButton.styleFrom(
                        backgroundColor: dark
                            ? scheme.primary
                            : context.sovo.primary,
                        foregroundColor: dark ? scheme.onPrimary : Colors.white,
                        minimumSize: const Size(0, 44),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: saving ? null : _save,
                      icon: const AppIcon(LucideIcons.check),
                      label: Text(copy(saving ? 'saving' : 'apply')),
                    ),
                  ],
                ),
                if (feedbackKey.isNotEmpty)
                  Text(
                    tr(context, feedbackKey),
                    style: TextStyle(color: secondary, fontSize: 12),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        SovoCard(
          child: Padding(
            padding: const EdgeInsets.all(SocoTokens.space4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  copy('preview'),
                  style: TextStyle(fontWeight: FontWeight.w700, color: ink),
                ),
                const SizedBox(height: 10),
                Text(
                  copy('previewHint'),
                  style: TextStyle(color: secondary, fontSize: 12),
                ),
                const SizedBox(height: 8),
                Container(
                  key: const ValueKey('call-translation-preview'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF16243D),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const CircleAvatar(
                            radius: 15,
                            child: AppIcon(LucideIcons.user, size: 16),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  copy('participant'),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                  ),
                                ),
                                Text(
                                  copy('speaking'),
                                  style: const TextStyle(
                                    color: Color(0xFF9DB2CF),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (captions == 'both')
                        const Text(
                          'Hi! Can you hear me?',
                          style: TextStyle(color: Colors.white, fontSize: 12),
                        ),
                      const SizedBox(height: 6),
                      Text(
                        copy('previewVietnamese'),
                        style: const TextStyle(
                          color: Color(0xFF75B9FF),
                          fontSize: 12,
                        ),
                      ),
                      const Text(
                        'Chào! Bạn nghe thấy mình không?',
                        style: TextStyle(color: Colors.white, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        SovoCard(
          child: ListTile(
            leading: const SovoIconTile(
              LucideIcons.shieldCheck,
              color: SovoTileColors.teal,
            ),
            title: Text(copy('privacyTitle')),
            subtitle: Text(copy('privacyBody')),
          ),
        ),
      ],
    );
  }
}
