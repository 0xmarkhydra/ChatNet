import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import '../../../theme.dart';
import '../models/travel_badge_level.dart';
import 'travel_badge_art.dart';
import 'travel_badge_detail_screen.dart';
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

  Widget _guide(BuildContext context, TravelBadgeLevel badge) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(context, 'travel.badgeCondition'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(tr(context, 'travel.badgeRule_${badge.code}')),
        const SizedBox(height: 12),
        if (badge.level < badge.goals.length) ...[
          LinearProgressIndicator(
            value: badge.value / badge.goals[badge.level],
            semanticsLabel: tr(context, 'travel.badge_${badge.code}'),
          ),
          const SizedBox(height: 6),
          Text(
            '${badge.value} / ${badge.goals[badge.level]}',
            textAlign: TextAlign.center,
          ),
        ] else
          Text(
            tr(context, 'travel.badgeMaxLevel'),
            textAlign: TextAlign.center,
          ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (index, goal) in badge.goals.indexed)
              Expanded(
                child: Column(
                  children: [
                    Opacity(
                      opacity: badge.level > index ? 1 : .45,
                      child: TravelBadgeArt(
                        code: badge.code,
                        level: index + 1,
                        size: 56,
                      ),
                    ),
                    Text(
                      '$goal',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      tr(
                        context,
                        'travel.badge${TravelBadgeLevel.names[index]}',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: muted),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          tr(context, 'travel.badgeEvidence'),
          style: TextStyle(fontSize: 12, color: muted),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  void _detail(String id) {
    final earned = _earned(id);
    final meta = travelBadgeCatalog[id];
    setState(() => _selected = id);
    if (meta != null) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TravelBadgeDetailScreen(meta: meta, earned: earned),
        ),
      );
      return;
    }
    final leveled = _leveled(id);
    final label = _label(id);
    final status = _state(id);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: SkyAppBar(
            scene: SkyScene.explore,
            title: tr(context, 'travel.badgeDetails'),
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _hero(id, detail: true),
                const SizedBox(height: 16),
                if (leveled != null) _guide(context, leveled),
                if (earned)
                  Builder(
                    builder: (button) => FilledButton.icon(
                      icon: const AppIcon(LucideIcons.share2),
                      label: Text(tr(context, 'travel.share')),
                      onPressed: () async {
                        final box = button.findRenderObject() as RenderBox;
                        final origin =
                            box.localToGlobal(Offset.zero) & box.size;
                        try {
                          await SharePlus.instance.share(
                            ShareParams(
                              text:
                                  '${tr(context, 'travel.passportTitle')} · $label · $status',
                              sharePositionOrigin: origin,
                            ),
                          );
                        } catch (_) {
                          if (button.mounted) {
                            ScaffoldMessenger.of(button).showSnackBar(
                              SnackBar(
                                content: Text(tr(button, 'travel.shareFailed')),
                              ),
                            );
                          }
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _hero(String id, {bool detail = false}) {
    final copy = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: detail
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          _label(id),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 19,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _state(id),
          style: const TextStyle(color: Colors.white, fontSize: 13),
        ),
      ],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          colors: [Color(0xFF101429), Color(0xFF332075)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: detail
            ? Column(
                children: [_image(id, 140), const SizedBox(height: 12), copy],
              )
            : Row(
                children: [
                  _image(id, 92),
                  const SizedBox(width: 14),
                  Expanded(child: copy),
                ],
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
                    showCheckmark: false,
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
                      color: scheme.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: id == focus ? socoBlue : scheme.outlineVariant,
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
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                _state(id),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: scheme.onSurfaceVariant,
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
