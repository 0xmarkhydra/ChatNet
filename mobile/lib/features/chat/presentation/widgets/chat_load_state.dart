import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../localization.dart';

/// Centred message of a chat list that is empty or failed to load.
class ChatLoadState extends StatelessWidget {
  const ChatLoadState(this.text, {super.key, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(SocoTokens.space6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: context.sovo.text2),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: SocoTokens.space3),
            FilledButton(
              onPressed: onRetry,
              child: Text(tr(context, 'groupAdmin.retry')),
            ),
          ],
        ],
      ),
    ),
  );
}
