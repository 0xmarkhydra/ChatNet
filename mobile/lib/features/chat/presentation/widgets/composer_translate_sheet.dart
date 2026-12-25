import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../language_picker.dart';
import '../../../../localization.dart';

/// Translates a draft before it is sent.
///
/// Shows the translation into [initialTarget] (changeable) and returns the
/// text to put back in the composer, or null when the person keeps their own
/// words. Nothing is sent from here.
Future<String?> showComposerTranslateSheet(
  BuildContext context, {
  required String text,
  required String initialTarget,
  required Future<String> Function(String text, String target) translate,
  ValueChanged<String>? onTargetChanged,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.sovo.surface,
    builder: (context) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          SocoTokens.space4,
          0,
          SocoTokens.space4,
          SocoTokens.space4,
        ),
        child: ComposerTranslatePanel(
          text: text,
          initialTarget: initialTarget,
          translate: translate,
          onTargetChanged: onTargetChanged,
        ),
      ),
    ),
  );
}

class ComposerTranslatePanel extends StatefulWidget {
  const ComposerTranslatePanel({
    super.key,
    required this.text,
    required this.initialTarget,
    required this.translate,
    this.onTargetChanged,
  });

  final String text;
  final String initialTarget;
  final Future<String> Function(String text, String target) translate;
  final ValueChanged<String>? onTargetChanged;

  @override
  State<ComposerTranslatePanel> createState() => _ComposerTranslatePanelState();
}

class _ComposerTranslatePanelState extends State<ComposerTranslatePanel> {
  late String target = widget.initialTarget;
  String? result;
  bool failed = false;
  int request = 0;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    final id = ++request;
    final language = target;
    setState(() {
      result = null;
      failed = false;
    });
    try {
      final text = await widget.translate(widget.text, language);
      if (!mounted || id != request) return;
      setState(() => result = text);
    } catch (_) {
      if (!mounted || id != request) return;
      setState(() => failed = true);
    }
  }

  Future<void> _pickLanguage() async {
    final picked = await showLanguagePicker(
      context,
      selected: target,
      title: tr(context, 'chat.translateDraftTo'),
    );
    if (picked == null || picked == target || !mounted) return;
    setState(() => target = picked);
    widget.onTargetChanged?.call(picked);
    await _run();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.sovo;
    final secondary = TextStyle(color: c.text2, fontSize: SocoTokens.body);
    final ready = result != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            tr(context, 'chat.translateDraft'),
            style: TextStyle(
              color: c.text,
              fontSize: SocoTokens.section,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: SocoTokens.space3),
        Text(
          widget.text,
          key: const ValueKey('composer-translate-original'),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: secondary,
        ),
        const SizedBox(height: SocoTokens.space3),
        Row(
          children: [
            Text(tr(context, 'chat.translateDraftTo'), style: secondary),
            const SizedBox(width: SocoTokens.space2),
            ActionChip(
              key: const ValueKey('composer-translate-language'),
              avatar: AppIcon(
                LucideIcons.languages,
                size: SocoTokens.iconSm,
                color: c.accent,
              ),
              label: Text(languageName(target)),
              onPressed: _pickLanguage,
            ),
          ],
        ),
        const SizedBox(height: SocoTokens.space3),
        Container(
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.all(SocoTokens.space3),
          decoration: BoxDecoration(
            color: c.surface2,
            borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
          ),
          child: failed
              ? Row(
                  key: const ValueKey('composer-translate-failed'),
                  children: [
                    Expanded(
                      child: Text(
                        tr(context, 'chat.translateDraftFailed'),
                        style: secondary,
                      ),
                    ),
                    TextButton(
                      onPressed: _run,
                      child: Text(tr(context, 'common.retry')),
                    ),
                  ],
                )
              : ready
              ? SelectableText(
                  result!,
                  key: const ValueKey('composer-translate-result'),
                  style: TextStyle(
                    color: c.text,
                    fontSize: SocoTokens.subtitle,
                  ),
                )
              : Semantics(
                  label: tr(context, 'chat.translateDraft'),
                  child: const Center(
                    child: SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                ),
        ),
        const SizedBox(height: SocoTokens.space4),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                key: const ValueKey('composer-translate-keep'),
                onPressed: () => Navigator.pop(context),
                child: Text(tr(context, 'chat.translateDraftKeep')),
              ),
            ),
            const SizedBox(width: SocoTokens.space3),
            Expanded(
              child: FilledButton(
                key: const ValueKey('composer-translate-use'),
                onPressed: ready ? () => Navigator.pop(context, result) : null,
                child: Text(tr(context, 'chat.translateDraftUse')),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
