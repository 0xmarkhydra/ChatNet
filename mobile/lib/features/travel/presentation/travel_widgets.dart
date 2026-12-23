import 'package:flutter/material.dart';

import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../localization.dart';

String fill(String text, Map<String, Object?> values) => values.entries.fold(
  text,
  (result, entry) => result.replaceAll('{${entry.key}}', '${entry.value}'),
);

void travelSnack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Centred message of an empty or failed section.
class TravelNotice extends StatelessWidget {
  const TravelNotice(this.text, {super.key, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(SocoTokens.space4),
    child: Column(
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(color: context.sovo.text2),
        ),
        if (onRetry != null)
          TextButton(
            onPressed: onRetry,
            child: Text(tr(context, 'common.retry')),
          ),
      ],
    ),
  );
}

class TravelErrorText extends StatelessWidget {
  const TravelErrorText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: SocoTokens.space3),
    child: Text(
      text,
      style: TextStyle(
        fontSize: SocoTokens.label,
        color: Theme.of(context).colorScheme.error,
      ),
    ),
  );
}

Future<bool> travelConfirm(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr(context, 'common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// A read-only field that opens a picker.
class TravelPickField extends StatelessWidget {
  const TravelPickField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.trailing,
  });

  final String label, value;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: InputDecorator(
      isEmpty: value.isEmpty,
      decoration: InputDecoration(labelText: label, suffixIcon: trailing),
      child: Text(value),
    ),
  );
}
