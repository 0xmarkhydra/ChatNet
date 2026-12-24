import 'package:flutter/material.dart';

import '../../../localization.dart';
import '../../../theme.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/sovo_card.dart';
import '../models/travel_badge_level.dart';
import 'screens/travel_badge_detail_screen.dart';
import 'travel_badge_art.dart';
import 'travel_badge_models.dart';

class TravelBadgeGallery extends StatefulWidget {
  const TravelBadgeGallery({
    super.key,
    required this.earned,
    required this.preview,
    this.levels = const [],
  });
  final Set<String> earned;
  final List<TravelBadgeLevel> levels;
  final bool preview;
  @override
  State<TravelBadgeGallery> createState() => _TravelBadgeGalleryState();
}

class _TravelBadgeGalleryState extends State<TravelBadgeGallery> {
  static const _art = {
    'first_checkin': 'departure',
    'ten_provinces': 'vietnam',
    'all_vietnam': 'global',
    'three_countries': 'world',
    'five_shared_trips': 'departure',
    'east_asia': 'east',
    'ten_countries': 'world',
    'food': 'food',
    'global': 'global',
  };
  String _filter = 'all';
  String? _selected;

  TravelBadgeLevel? _leveled(String id) =>
      widget.levels.where((badge) => badge.code == id).firstOrNull;
  bool _earned(String id) =>
      (_leveled(id)?.level ?? 0) > 0 || widget.earned.contains(id);
  Widget _image(String id, double size) {
    final leveled = _leveled(id);
    if (leveled != null) {
      return TravelBadgeArt(code: id, level: leveled.level, size: size);
    }
    return Image.asset(
      'assets/travel/${_art[id]}.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
    );
  }

  String _label(String id) =>
      tr(context, _leveled(id) == null ? 'travel.$id' : 'travel.badge_$id');
  String _state(String id) {
    final level = _leveled(id)?.level ?? 0;
    return level > 0
        ? tr(context, 'travel.badge${TravelBadgeLevel.names[level - 1]}')
        : _label(_earned(id) ? 'unlocked' : 'locked');
  }

  void _detail(String id) {
    final earned = _earned(id);
    final meta = travelBadgeCatalog[id];
    setState(() => _selected = id);
    if (meta != null) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              TravelBadgeDetailScreen.catalog(meta: meta, earned: earned),
        ),
      );
      return;
    }
    final leveled = _leveled(id);
    final label = _label(id);
    final status = _state(id);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TravelBadgeDetailScreen.leveled(
          artId: id,
          earned: earned,
          label: label,
          status: status,
          level: leveled,
        ),
      ),
    );
  }

  Widget _hero(String id) => SovoCard(
    padding: const EdgeInsets.all(SocoTokens.space4),
    child: Row(
      children: [
        _image(id, 92),
        const SizedBox(width: SocoTokens.space3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _label(id),
                style: TextStyle(
                  color: context.sovo.text,
                  fontSize: SocoTokens.section,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: SocoTokens.space1),
              Text(
                _state(id),
                style: TextStyle(
                  color: context.sovo.text2,
                  fontSize: SocoTokens.label,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final ids = widget.preview
        ? [
            'first_checkin',
            'ten_provinces',
            'east_asia',
            'ten_countries',
            'food',
            'global',
          ]
        : [
            for (final badge in widget.levels) badge.code,
            'first_checkin',
            'ten_provinces',
            'three_countries',
            'five_shared_trips',
            'all_vietnam',
          ];
    final visible = ids
        .where(
          (id) => _filter == 'all' || _earned(id) == (_filter == 'unlocked'),
        )
        .toList();
    final focus = visible.contains(_selected)
        ? _selected
        : visible.where(_earned).firstOrNull ?? visible.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (focus != null)
          InkWell(onTap: () => _detail(focus), child: _hero(focus)),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final key in ['all', 'unlocked', 'locked'])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(_label(key)),
                    selected: _filter == key,
                    onSelected: (_) => setState(() => _filter = key),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (visible.isEmpty) Text(_label('emptyBadges')),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns =
                constraints.maxWidth < 310 ||
                    MediaQuery.textScalerOf(context).scale(12) > 16
                ? 2
                : 3;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final id in visible)
                  SizedBox(
                    width: (constraints.maxWidth - (columns - 1) * 8) / columns,
                    child: Material(
                      color: context.sovo.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: id == focus
                              ? context.sovo.primary
                              : context.sovo.line,
                        ),
                      ),
                      child: InkWell(
                        key: ValueKey('badge-$id'),
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => _detail(id),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 10,
                          ),
                          child: Column(
                            children: [
                              Opacity(
                                opacity: _earned(id) ? 1 : .45,
                                child: _image(id, 74),
                              ),
                              Text(
                                _label(id),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                _state(id),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: SocoTokens.caption,
                                  color: context.sovo.text2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
