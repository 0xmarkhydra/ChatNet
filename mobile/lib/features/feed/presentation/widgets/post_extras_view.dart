import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../../../core/utils/post_extras.dart';

/// Feeling, tagged friends, trip card and experience note of a post.
class PostExtrasView extends StatelessWidget {
  const PostExtrasView({
    super.key,
    required this.content,
    this.showMeta = true,
  });

  final Object? content;

  /// Off where the post header already names the feeling and tagged friends.
  final bool showMeta;

  @override
  Widget build(BuildContext context) {
    final extras = PostExtras.parse(content?.toString() ?? '');
    final feeling = extras.feelingId;
    final meta = [
      if (feeling.isNotEmpty)
        '${_emoji(feeling)} ${tr(context, 'feed.postFeeling').replaceAll('{feeling}', tr(context, 'feed.feeling.$feeling'))}',
      if (extras.taggedUsernames.isNotEmpty)
        tr(context, 'feed.postWithTags').replaceAll(
          '{names}',
          extras.taggedUsernames.map((name) => '@$name').join(', '),
        ),
    ].join(' · ');
    final trip = extras.trip;
    final blocks = <Widget>[
      if (showMeta && meta.isNotEmpty)
        Text(
          meta,
          style: TextStyle(
            fontSize: SocoTokens.label,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      if (trip != null) _TripCard(trip: trip),
      // A rating without a note has no box to sit in.
      if (extras.rating.isNotEmpty) _RatingChip(rating: extras.rating),
      if (extras.tip.isNotEmpty) _Tip(tip: extras.tip),
    ];
    if (blocks.isEmpty) return const SizedBox.shrink();
    return Padding(
      key: const ValueKey('post-extras'),
      padding: const EdgeInsets.only(top: SocoTokens.space2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: SocoTokens.space2,
        children: blocks,
      ),
    );
  }

  static String _emoji(String feelingId) => postFeelingLines.entries
      .firstWhere((entry) => entry.value == feelingId)
      .key
      .split(' ')
      .first;
}

class _TripCard extends StatelessWidget {
  const _TripCard({required this.trip});

  final PostTrip trip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final locale = UiTranslations.localeOf(context);
    final status = trip.status();
    final details = [
      trip.destination,
      if (trip.days > 0) ...[
        '${_date(trip.start!, locale)} – ${_date(trip.end!, locale)}',
        tr(
          context,
          trip.days == 1 ? 'feed.tripDays.one' : 'feed.tripDays',
        ).replaceAll('{count}', '${trip.days}'),
      ],
    ].where((value) => value.isNotEmpty).join(' · ');
    return Container(
      key: const ValueKey('post-trip'),
      width: double.infinity,
      padding: const EdgeInsets.all(SocoTokens.space3),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: SocoTokens.space3,
        children: [
          AppIcon(
            LucideIcons.luggage,
            size: SocoTokens.iconMd,
            color: scheme.primary,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: SocoTokens.space1,
              children: [
                Text(
                  trip.title,
                  style: const TextStyle(
                    fontSize: SocoTokens.body,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (details.isNotEmpty)
                  Text(
                    details,
                    style: TextStyle(
                      fontSize: SocoTokens.caption,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                if (status != null)
                  Text(
                    tr(context, switch (status) {
                      TripStatus.past => 'feed.tripStatusPast',
                      TripStatus.ongoing => 'feed.tripStatusOngoing',
                      TripStatus.upcoming => 'feed.tripStatusUpcoming',
                    }),
                    style: TextStyle(
                      fontSize: SocoTokens.caption,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                if (trip.lookingForCompanion && status != TripStatus.past)
                  Row(
                    spacing: SocoTokens.space1,
                    children: [
                      AppIcon(
                        LucideIcons.users,
                        size: SocoTokens.iconSm,
                        color: scheme.primary,
                      ),
                      Flexible(
                        child: Text(
                          tr(context, 'feed.tripCompanion'),
                          style: TextStyle(
                            fontSize: SocoTokens.caption,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _date(DateTime date, String locale) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return switch (locale) {
      'zh' || 'ja' => '${date.year}/$month/$day',
      'ko' => '${date.year}.$month.$day',
      _ => '$day/$month/${date.year}',
    };
  }
}

class _RatingChip extends StatelessWidget {
  const _RatingChip({required this.rating});

  final String rating;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final value = double.parse(rating).toStringAsFixed(1);
    return Semantics(
      label: tr(
        context,
        'feed.experienceRatingValue',
      ).replaceAll('{value}', value),
      excludeSemantics: true,
      child: Container(
        key: const ValueKey('post-rating'),
        padding: const EdgeInsets.symmetric(
          horizontal: SocoTokens.space3,
          vertical: SocoTokens.space1,
        ),
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: SocoTokens.space1,
          children: [
            AppIcon(
              LucideIcons.star,
              size: SocoTokens.iconSm,
              color: scheme.onSecondaryContainer,
            ),
            Text(
              value,
              style: TextStyle(
                fontSize: SocoTokens.caption,
                fontWeight: FontWeight.w700,
                color: scheme.onSecondaryContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip({required this.tip});

  final String tip;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('post-tip'),
    width: double.infinity,
    padding: const EdgeInsets.all(SocoTokens.space3),
    decoration: BoxDecoration(
      // Tint from the text colour so the box shows on light and dark surfaces.
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .06),
      borderRadius: BorderRadius.circular(SocoTokens.radiusSm),
    ),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '${tr(context, 'feed.experienceTipLabel')}: ',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          TextSpan(text: tip),
        ],
      ),
      style: const TextStyle(fontSize: SocoTokens.body),
    ),
  );
}
