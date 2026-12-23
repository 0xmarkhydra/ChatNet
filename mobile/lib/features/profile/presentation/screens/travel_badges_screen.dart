import 'package:flutter/material.dart';

import '../../../../core/widgets/sky_scene.dart';
import '../../../../core/widgets/sky_app_bar.dart';
import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/sovo_card.dart';
import '../../../../core/widgets/soco_skeleton.dart';
import '../../../../localization.dart';
import '../../data/travel_badge_repository.dart';
import '../../models/travel_badge_models.dart';
import '../widgets/badge_sky_hero.dart';
import '../widgets/travel_badge_art.dart';
import '../widgets/travel_badge_card.dart';
import 'travel_badge_detail_screen.dart';

enum _BadgeFilter { all, unlocked, progress, rare }

/// Travel badges tab (page 07b, BG-01): the pinned badge, the travel level,
/// filters and the six badges. Owner only; it never asks for location.
class TravelBadgesScreen extends StatefulWidget {
  const TravelBadgesScreen({super.key, required this.api});

  final Api api;

  @override
  State<TravelBadgesScreen> createState() => _TravelBadgesScreenState();
}

class _TravelBadgesScreenState extends State<TravelBadgesScreen> {
  late final _repo = TravelBadgeRepository(widget.api);
  TravelBadgeBoard? _board;
  bool _loading = true;
  bool _failed = false;
  _BadgeFilter _filter = _BadgeFilter.all;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    TravelBadgeBoard? board;
    var failed = false;
    try {
      board = await _repo.load();
      failed = board == null;
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _board = board;
      _failed = failed;
      _loading = false;
    });
  }

  /// Optimistic pin: the card and hero change at once and roll back if the
  /// service refuses.
  Future<bool> _pin(String? id) async {
    final before = _board;
    if (before == null) return false;
    setState(() => _board = before.withPinned(id));
    try {
      await _repo.pin(id);
      return true;
    } catch (_) {
      if (!mounted) return false;
      setState(() => _board = before);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, 'travel.badges.pinFailed'))),
      );
      return false;
    }
  }

  void _open(TravelBadge badge) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TravelBadgeDetailScreen(
          badge: badge,
          pinnedId: () => _board?.pinnedId,
          onPin: _pin,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final board = _board;
    return Scaffold(
      key: const ValueKey('travel-badges-screen'),
      appBar: SkyAppBar(
        scene: SkyScene.explore,
        title: tr(context, 'travel.badges.title'),
        subtitle: board == null
            ? ''
            : tr(context, 'travel.badges.unlockedCount')
                  .replaceAll('{count}', '${board.unlockedCount}')
                  .replaceAll('{total}', '${board.badges.length}'),
        bodyHeight: board == null
            ? 0
            : board.pinned == null
            ? 72
            : 196,
        body: board == null ? null : _hero(context, board),
      ),
      body: SafeArea(top: false, child: _body(context, board)),
    );
  }

  Widget _body(BuildContext context, TravelBadgeBoard? board) {
    if (_loading && board == null) {
      return SocoSkeletonScope(
        key: const ValueKey('travel-badges-loading'),
        // Short screens clip the placeholder instead of overflowing.
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          child: Padding(
            padding: const EdgeInsets.all(SocoTokens.space4),
            child: Column(
              children: [
                const SocoSkeletonBox(height: 126),
                const SizedBox(height: SocoTokens.space4),
                Wrap(
                  spacing: SocoTokens.space2,
                  runSpacing: SocoTokens.space2,
                  children: [
                    for (var i = 0; i < 6; i++)
                      const SocoSkeletonBox(width: 100, height: 136),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (_failed || board == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(SocoTokens.space5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tr(context, 'travel.badges.loadFailed'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: SocoTokens.space3),
              OutlinedButton(
                key: const ValueKey('travel-badges-retry'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(SocoTokens.touch, SocoTokens.touch),
                ),
                onPressed: _load,
                child: Text(tr(context, 'common.retry')),
              ),
            ],
          ),
        ),
      );
    }
    final shown = board.badges
        .where(
          (b) => switch (_filter) {
            _BadgeFilter.all => true,
            _BadgeFilter.unlocked => b.unlocked,
            _BadgeFilter.progress => !b.unlocked && !b.rulePending,
            _BadgeFilter.rare => b.isRare,
          },
        )
        .toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(SocoTokens.space4),
        children: [
          if (!board.geographyReady)
            Padding(
              padding: const EdgeInsets.only(bottom: SocoTokens.space3),
              child: Text(tr(context, 'travel.geographyUnavailable')),
            ),
          _level(context, board.level),
          const SizedBox(height: SocoTokens.space3),
          _filters(context, board),
          const SizedBox(height: SocoTokens.space3),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.all(SocoTokens.space5),
              child: Text(
                tr(context, 'travel.badges.filterEmpty'),
                key: const ValueKey('travel-badges-filter-empty'),
                textAlign: TextAlign.center,
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth < 330 ? 2 : 3;
                final width =
                    (constraints.maxWidth - SocoTokens.space2 * (columns - 1)) /
                    columns;
                return Wrap(
                  spacing: SocoTokens.space2,
                  runSpacing: SocoTokens.space2,
                  children: [
                    for (final badge in shown)
                      SizedBox(
                        width: width,
                        child: TravelBadgeCard(
                          badge: badge,
                          state: badge.stateFor(board.pinnedId),
                          onTap: () => _open(badge),
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _hero(BuildContext context, TravelBadgeBoard board) {
    final pinned = board.pinned;
    return KeyedSubtree(
      key: const ValueKey('travel-badges-hero'),
      child: BadgeSkyHero(
        art: pinned == null
            ? const SizedBox.shrink()
            : TravelBadgeArt(badge: pinned, size: 92, animate: true),
        titleKey: const ValueKey('travel-badges-hero-name'),
        title: pinned == null
            ? tr(context, 'travel.badges.noPin')
            : tr(context, 'travel.badge.${pinned.id}'),
        caption: pinned == null
            ? tr(context, 'travel.badges.noPinHint')
            : tr(context, 'travel.badge.${pinned.id}.rule'),
        pill: pinned == null ? null : tr(context, 'travel.badges.pinnedHero'),
      ),
    );
  }

  Widget _level(BuildContext context, TravelLevel level) {
    final levelName = level.level == 0
        ? tr(context, 'travel.badges.levelNone')
        : tr(context, 'travel.badges.level')
              .replaceAll('{level}', '${level.level}')
              .replaceAll('{name}', tr(context, 'travel.level.${level.level}'));
    final xpLine = level.nextLevelAt == null
        ? tr(context, 'travel.badges.xpMax').replaceAll('{xp}', '${level.xp}')
        : tr(context, 'travel.badges.xp')
              .replaceAll('{xp}', '${level.xp}')
              .replaceAll('{next}', '${level.nextLevelAt}');
    return SovoCard(
      padding: const EdgeInsets.all(SocoTokens.space4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: SocoTokens.space2,
            children: [
              Text(
                levelName,
                key: const ValueKey('travel-badges-level'),
                style: TextStyle(
                  color: context.sovo.text,
                  fontSize: SocoTokens.subtitle,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                xpLine,
                key: const ValueKey('travel-badges-xp'),
                style: TextStyle(
                  color: context.sovo.accent,
                  fontSize: SocoTokens.label,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: SocoTokens.space2),
          LinearProgressIndicator(
            value: level.progress,
            minHeight: 6,
            borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
            backgroundColor: context.sovo.primarySoft,
            color: context.sovo.primary,
          ),
        ],
      ),
    );
  }

  Widget _filters(BuildContext context, TravelBadgeBoard board) {
    int count(bool Function(TravelBadge) test) =>
        board.badges.where(test).length;
    final labels = {
      _BadgeFilter.all: tr(
        context,
        'travel.badges.filterAll',
      ).replaceAll('{count}', '${board.badges.length}'),
      _BadgeFilter.unlocked: tr(
        context,
        'travel.badges.filterUnlocked',
      ).replaceAll('{count}', '${count((b) => b.unlocked)}'),
      _BadgeFilter.progress: tr(
        context,
        'travel.badges.filterProgress',
      ).replaceAll('{count}', '${count((b) => !b.unlocked && !b.rulePending)}'),
      _BadgeFilter.rare: tr(context, 'travel.badges.filterRare'),
    };
    return Wrap(
      spacing: SocoTokens.space2,
      runSpacing: SocoTokens.space2,
      children: [
        for (final entry in labels.entries)
          ChoiceChip(
            key: ValueKey('travel-badges-filter-${entry.key.name}'),
            label: Text(entry.value),
            selected: _filter == entry.key,
            materialTapTargetSize: MaterialTapTargetSize.padded,
            onSelected: (_) => setState(() => _filter = entry.key),
          ),
      ],
    );
  }
}
