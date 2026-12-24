import 'package:flutter/material.dart';

import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/sovo/sovo.dart';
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
  return showSovoSheet<String>(
    context: context,
    title: tr(context, 'chat.translateDraft'),
    builder: (_) => ComposerTranslatePanel(
      text: text,
      initialTarget: initialTarget,
      translate: translate,
      onTargetChanged: onTargetChanged,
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
    final ready = result != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.text,
          key: const ValueKey('composer-translate-original'),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: SovoText.secondary(context),
        ),
        const SizedBox(height: SovoSpace.s3),
        Row(
          children: [
            Text(
              tr(context, 'chat.translateDraftTo'),
              style: SovoText.meta(context),
            ),
            const SizedBox(width: SovoSpace.s2),
            SovoChip(
              key: const ValueKey('composer-translate-language'),
              label: languageName(target),
              icon: LucideIcons.languages,
              selected: true,
              onSelected: (_) => _pickLanguage(),
            ),
          ],
        ),
        const SizedBox(height: SovoSpace.s3),
        Container(
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.all(SovoSpace.s3),
          decoration: BoxDecoration(
            color: c.surface2,
            borderRadius: BorderRadius.circular(SovoRadius.md),
          ),
          child: failed
              ? Row(
                  key: const ValueKey('composer-translate-failed'),
                  children: [
                    Expanded(
                      child: Text(
                        tr(context, 'chat.translateDraftFailed'),
                        style: SovoText.secondary(context),
                      ),
                    ),
                    SovoButton(
                      label: tr(context, 'common.retry'),
                      variant: SovoButtonVariant.ghost,
                      size: SovoButtonSize.small,
                      onPressed: _run,
                    ),
                  ],
                )
              : ready
              ? SelectableText(
                  result!,
                  key: const ValueKey('composer-translate-result'),
                  style: SovoText.paragraph(context),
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
        const SizedBox(height: SovoSpace.s4),
        Row(
          children: [
            Expanded(
              child: SovoButton(
                key: const ValueKey('composer-translate-keep'),
                label: tr(context, 'chat.translateDraftKeep'),
                variant: SovoButtonVariant.secondary,
                expand: true,
                onPressed: () => Navigator.pop(context),
              ),
            ),
            const SizedBox(width: SovoSpace.s3),
            Expanded(
              child: SovoButton(
                key: const ValueKey('composer-translate-use'),
                label: tr(context, 'chat.translateDraftUse'),
                expand: true,
                onPressed: ready ? () => Navigator.pop(context, result) : null,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
