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
    this.stacked = false,
  });

  final String name;
  final String time;
  final String? visibility;
  final VoidCallback? onAuthorTap;
  final VoidCallback? onTimeTap;
  final Key? authorKey;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final author = InkWell(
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
    );
    final timestamp = time.isEmpty
        ? null
        : InkWell(
            onTap: onTimeTap,
            child: Text(
              time,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: muted, fontSize: SocoTokens.caption),
            ),
          );
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          author,
          if (timestamp != null) ...[const SizedBox(height: 2), timestamp],
        ],
      );
    }
    return Row(
      children: [
        Flexible(child: author),
        if (timestamp != null) ...[const SizedBox(width: 6), timestamp],
      ],
    );
  }
}
