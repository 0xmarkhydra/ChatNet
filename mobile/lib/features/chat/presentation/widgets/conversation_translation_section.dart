import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/sovo_card.dart';
import '../../../../localization.dart';
import '../../data/chat_records.dart';

/// Translation choice for one conversation: follow the account, always
/// translate, or never. Hidden when the server cannot say what is set.
class ConversationTranslationSection extends StatefulWidget {
  const ConversationTranslationSection({
    super.key,
    required this.api,
    required this.roomId,
    required this.accountTarget,
    required this.pickLanguage,
    required this.languageName,
    required this.onSaved,
  });

  final Api api;
  final Object roomId;
  final String accountTarget;
  final Future<String?> Function(String selected) pickLanguage;
  final String Function(String code) languageName;

  /// Called with the settings that the server stored.
  final ValueChanged<Json> onSaved;

  @override
  State<ConversationTranslationSection> createState() =>
      _ConversationTranslationSectionState();
}

class _ConversationTranslationSectionState
    extends State<ConversationTranslationSection> {
  late final records = ChatRecords(widget.api);
  Json? settings;
  bool busy = false;

  String get _mode => '${settings?['mode'] ?? 'account'}';
  String get _target =>
      '${settings?['targetLanguage'] ?? widget.accountTarget}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final next = await records.translation(widget.roomId);
      if (mounted) setState(() => settings = next);
    } catch (_) {
      // The account settings below still work.
    }
  }

  Future<void> _save(String mode, {String? target}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final next = await records.saveTranslation(
        widget.roomId,
        mode: mode,
        target: mode == 'on' ? target ?? _target : null,
      );
      if (!mounted) return;
      setState(() => settings = next);
      widget.onSaved(next);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'chatx.translateFailed'))),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (settings == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SovoSectionTitle(tr(context, 'chatx.translateHere')),
        SovoSegmented<String>(
          items: {
            for (final mode in const ['account', 'on', 'off'])
              mode: tr(context, 'chatx.translate.$mode'),
          },
          value: _mode,
          onChanged: _save,
          itemKey: (mode) => ValueKey('chat-translate-$mode'),
        ),
        if (_mode == 'on') ...[
          const SizedBox(height: SocoTokens.space2),
          SovoCard(
            child: SovoRow(
              key: const ValueKey('chat-translate-language'),
              icon: LucideIcons.languages,
              title: tr(context, 'profile.translationLanguage'),
              value: widget.languageName(_target),
              onTap: () async {
                final picked = await widget.pickLanguage(_target);
                if (picked != null && mounted) {
                  await _save('on', target: picked);
                }
              },
            ),
          ),
        ],
        SovoSectionTitle(tr(context, 'chatx.translateAccount')),
      ],
    );
  }
}
