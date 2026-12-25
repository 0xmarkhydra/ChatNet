import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../localization.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../widgets.dart';
import '../../../../core/theme/sovo_hues.dart';

/// TH-02: the author's own continuations ("2/3", "3/3") under a post. A
/// connector line runs down the left edge, each part carries its position
/// badge, and the post's actions stay with the whole chain.
class FeedThreadParts extends StatelessWidget {
  const FeedThreadParts({
    super.key,
    required this.post,
    this.fetchProfileImage = true,
  });

  final Json post;
  final bool fetchProfileImage;

  /// Parts in position order, ignoring malformed entries.
  static List<Json> partsOf(Json post) {
    final parts = objects(post['threadParts'])
        .where(
          (part) =>
              part['position'] is num &&
              (part['content']?.toString().trim().isNotEmpty ?? false),
        )
        .toList();
    parts.sort(
      (a, b) => (a['position'] as num).compareTo(b['position'] as num),
    );
    return parts;
  }

  @override
  Widget build(BuildContext context) {
    final parts = partsOf(post);
    if (parts.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final line = dark ? theme.colorScheme.outlineVariant : SovoHues.threadLine;
    final total = parts.length + 1;
    final name = post['authorDisplayName']?.toString().isNotEmpty == true
        ? post['authorDisplayName'].toString()
        : post['author']?.toString() ?? '';
    return Padding(
      key: ValueKey('feed-thread-parts-${post['id']}'),
      padding: const EdgeInsets.only(top: SocoTokens.space2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final part in parts)
            IntrinsicHeight(
              child: Row(
                key: ValueKey(
                  'feed-thread-part-${post['id']}-${part['position']}',
                ),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 24,
                    child: Column(
                      children: [
                        Container(width: 2, height: 6, color: line),
                        UserAvatar(
                          name: name,
                          username: post['author']?.toString(),
                          size: 24,
                          circular: true,
                          showShadow: false,
                          fetchProfileImage: fetchProfileImage,
                        ),
                        if (part != parts.last)
                          Expanded(child: Container(width: 2, color: line)),
                      ],
                    ),
                  ),
                  const SizedBox(width: SocoTokens.space2),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(
                        top: 6,
                        bottom: SocoTokens.space2,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                name,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              FeedThreadBadge(
                                position: (part['position'] as num).toInt(),
                                total: total,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            part['content'].toString(),
                            style: const TextStyle(
                              fontSize: SocoTokens.body,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The small "2/3" pill that marks a part's place in a self-thread.
class FeedThreadBadge extends StatelessWidget {
  const FeedThreadBadge({
    super.key,
    required this.position,
    required this.total,
  });

  final int position;
  final int total;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final label = '$position/$total';
    return Semantics(
      label: tr(
        context,
        'feed.thread.partOf',
      ).replaceAll('{position}', '$position').replaceAll('{total}', '$total'),
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: dark
              ? Theme.of(context).colorScheme.surfaceContainerHigh
              : SovoHues.threadWash,
          borderRadius: BorderRadius.circular(SocoTokens.radiusSm),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: dark
                ? Theme.of(context).colorScheme.secondary
                : context.sovo.accent,
          ),
        ),
      ),
    );
  }
}
