import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';

class FeedPostAuthorLine extends StatelessWidget {
  const FeedPostAuthorLine({
    super.key,
    required this.name,
    required this.time,
    required this.visibility,
    this.onAuthorTap,
    this.onTimeTap,
    this.authorKey,
  });

  final String name;
  final String time;
  final String? visibility;
  final VoidCallback? onAuthorTap;
  final VoidCallback? onTimeTap;
  final Key? authorKey;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      children: [
        Flexible(
          child: InkWell(
            key: authorKey,
            onTap: onAuthorTap,
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: SocoTokens.body,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        if (time.isNotEmpty) ...[
          const SizedBox(width: 6),
          InkWell(
            onTap: onTimeTap,
            child: Text(
              time,
              maxLines: 1,
              style: TextStyle(color: muted, fontSize: SocoTokens.caption),
            ),
          ),
        ],
      ],
    );
  }
}
