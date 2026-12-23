import 'package:flutter/material.dart';

import '../../../../core/widgets/sky_scene.dart';
import '../../../../core/widgets/sky_app_bar.dart';
import '../../../../api.dart';
import '../../../../core/theme/dark_mode.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/soco_skeleton.dart';
import '../../../../localization.dart';
import '../../data/travel_badge_repository.dart';
import '../../models/travel_badge_models.dart';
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
        actions: [
          if (board != null)
            Padding(
              padding: const EdgeInsets.only(right: SocoTokens.space4),
              child: Center(
                child: Container(
                  key: const ValueKey('travel-badges-count'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: SocoTokens.space3,
                    vertical: SocoTokens.space1,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF4FF),
                    borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                  ),
                  child: Text(
                    tr(context, 'travel.badges.unlockedCount')
                        .replaceAll('{count}', '${board.unlockedCount}')
                        .replaceAll('{total}', '${board.badges.length}'),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF2563EB),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(child: _body(context, board)),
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
          _hero(context, board),
          const SizedBox(height: SocoTokens.space4),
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
    final level = board.level;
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
    const sub = TextStyle(color: Color(0xFFCBD4E1), fontSize: 11.5);
    // The hero is dark in both themes, as in the design.
    return DarkImageGuard(
      child: Container(
        key: const ValueKey('travel-badges-hero'),
        padding: const EdgeInsets.all(SocoTokens.space4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0x666366F1)),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0F172A), Color(0xFF1E1B4B), Color(0xFF312E81)],
            stops: [0, 0.6, 1],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (pinned != null)
                  TravelBadgeArt(badge: pinned, size: 92, animate: true),
                if (pinned != null) const SizedBox(width: SocoTokens.space3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: SocoTokens.space2,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF7B39ED),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          pinned != null
                              ? '★ ${tr(context, 'travel.badges.pinnedHero')}'
                              : tr(context, 'travel.badges.noPin'),
                          style: const TextStyle(
                            color: Color(0xFFDDD6FD),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: SocoTokens.space2),
                      Text(
                        pinned != null
                            ? tr(context, 'travel.badge.${pinned.id}')
                            : tr(context, 'travel.badges.noPinHint'),
                        key: const ValueKey('travel-badges-hero-name'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: SocoTokens.subtitle,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (pinned != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          tr(context, 'travel.badge.${pinned.id}.rule'),
                          style: sub,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: SocoTokens.space3),
            Row(
              children: [
                Expanded(
                  child: Text(
                    levelName,
                    key: const ValueKey('travel-badges-level'),
                    style: const TextStyle(
                      color: Color(0xFF60A5FA),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  xpLine,
                  key: const ValueKey('travel-badges-xp'),
                  style: sub,
                ),
              ],
            ),
            const SizedBox(height: SocoTokens.space1),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: level.progress,
                minHeight: 6,
                backgroundColor: const Color(0x33FFFFFF),
                color: const Color(0xFF60A5FA),
              ),
            ),
          ],
        ),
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
      _BadgeFilter.rare: '★ ${tr(context, 'travel.badges.filterRare')}',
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
            showCheckmark: false,
            materialTapTargetSize: MaterialTapTargetSize.padded,
            onSelected: (_) => setState(() => _filter = entry.key),
          ),
      ],
    );
  }
}
