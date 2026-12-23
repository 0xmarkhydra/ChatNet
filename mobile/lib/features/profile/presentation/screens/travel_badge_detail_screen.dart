import 'package:flutter/material.dart';

import '../../../../core/widgets/sky_scene.dart';
import '../../../../core/widgets/sky_app_bar.dart';
import '../../../../core/theme/dark_mode.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../localization.dart';
import '../../models/travel_badge_models.dart';
import '../widgets/travel_badge_art.dart';
import '../widgets/travel_badge_card.dart';

/// Badge detail (page 07b, BG-02): the animated badge, how it is earned and
/// the pin action. Only an unlocked badge can be pinned.
class TravelBadgeDetailScreen extends StatefulWidget {
  const TravelBadgeDetailScreen({
    super.key,
    required this.badge,
    required this.pinnedId,
    required this.onPin,
  });

  final TravelBadge badge;
  final String? Function() pinnedId;

  /// Pins the badge id, or clears the pin with null; false when it failed.
  final Future<bool> Function(String? id) onPin;

  @override
  State<TravelBadgeDetailScreen> createState() =>
      _TravelBadgeDetailScreenState();
}

class _TravelBadgeDetailScreenState extends State<TravelBadgeDetailScreen> {
  bool _saving = false;

  Future<void> _togglePin() async {
    final pinned = widget.pinnedId() == widget.badge.id;
    setState(() => _saving = true);
    await widget.onPin(pinned ? null : widget.badge.id);
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final badge = widget.badge;
    final pinned = widget.pinnedId() == badge.id && badge.unlocked;
    final rarity = tr(context, 'travel.rarity.${badge.rarity.name}');
    final at = badge.unlockedAt;
    final sub = [
      '${TravelBadgeCard.stars(badge.rarity)} $rarity',
      '+${badge.xp} XP',
      if (badge.unlocked && at != null)
        tr(context, 'travel.badges.unlockedOn').replaceAll(
          '{date}',
          MaterialLocalizations.of(context).formatMediumDate(at.toLocal()),
        ),
    ].join(' · ');
    final done = badge.unlocked;
    final ruleKey = badge.rulePending
        ? 'travel.badges.rulePending'
        : 'travel.badge.${badge.id}.rule';
    return Scaffold(
      key: ValueKey('travel-badge-detail-${badge.id}'),
      appBar: SkyAppBar(
        scene: SkyScene.explore,
        title: tr(context, 'travel.badges.detailTitle'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(SocoTokens.space4),
          children: [
            DarkImageGuard(
              child: Container(
                padding: const EdgeInsets.all(SocoTokens.space4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF0F172A),
                      Color(0xFF1E1B4B),
                      Color(0xFF312E81),
                    ],
                    stops: [0, 0.6, 1],
                  ),
                ),
                child: Column(
                  children: [
                    TravelBadgeArt(badge: badge, size: 136, animate: true),
                    const SizedBox(height: SocoTokens.space3),
                    Text(
                      tr(context, 'travel.badge.${badge.id}'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: SocoTokens.section,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: SocoTokens.space1),
                    Text(
                      sub,
                      key: const ValueKey('travel-badge-detail-sub'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFDDD6FD),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: SocoTokens.space4),
            Container(
              padding: const EdgeInsets.all(SocoTokens.space3),
              decoration: BoxDecoration(
                color: const Color(0xFFF7FAFD),
                borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(context, 'travel.badges.criteria'),
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF687894),
                    ),
                  ),
                  const SizedBox(height: SocoTokens.space2),
                  Row(
                    key: const ValueKey('travel-badge-criteria'),
                    children: [
                      Container(
                        width: 20,
                        height: 20,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: done
                              ? const Color(0xFF10B981)
                              : const Color(0xFFF4F3FF),
                        ),
                        child: Text(
                          done ? '✓' : '★',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: done
                                ? Colors.white
                                : const Color(0xFF7B39ED),
                          ),
                        ),
                      ),
                      const SizedBox(width: SocoTokens.space2),
                      Expanded(
                        child: Text(
                          tr(context, ruleKey),
                          style: const TextStyle(
                            fontSize: SocoTokens.caption,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF111B33),
                          ),
                        ),
                      ),
                      if (!badge.rulePending)
                        Text(
                          '${badge.current}/${badge.target}',
                          key: const ValueKey('travel-badge-criteria-count'),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: done
                                ? const Color(0xFF059668)
                                : const Color(0xFF7B39ED),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: SocoTokens.space4),
            if (badge.unlocked)
              SizedBox(
                height: SocoTokens.touch,
                child: pinned
                    ? OutlinedButton(
                        key: const ValueKey('travel-badge-unpin'),
                        onPressed: _saving ? null : _togglePin,
                        child: Text(tr(context, 'travel.badges.unpin')),
                      )
                    : FilledButton(
                        key: const ValueKey('travel-badge-pin'),
                        onPressed: _saving ? null : _togglePin,
                        child: Text(tr(context, 'travel.badges.pin')),
                      ),
              )
            else
              Text(
                tr(context, 'travel.badges.pinLocked'),
                key: const ValueKey('travel-badge-pin-locked'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF687894)),
              ),
          ],
        ),
      ),
    );
  }
}
