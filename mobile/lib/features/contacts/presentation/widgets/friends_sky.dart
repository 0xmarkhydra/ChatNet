import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/sky_scene.dart';
import '../../../../localization.dart';
import '../../../../widgets.dart';

/// Up to three friends, online ones first, joined by a flight path.
class FriendsSky extends StatelessWidget {
  const FriendsSky({
    super.key,
    required this.friends,
    required this.onOpen,
    this.showPeople = true,
    this.fetchProfileImage = true,
  });

  final List<Json> friends;
  final ValueChanged<Json> onOpen;
  final bool showPeople, fetchProfileImage;

  static const _stops = [(62.0, 77.0), (196.0, 37.0), (330.0, 39.0)];

  static String _name(Json person) =>
      [person['nickname'], person['displayName'], person['username']]
          .map((value) => value?.toString().trim() ?? '')
          .firstWhere((value) => value.isNotEmpty, orElse: () => '');

  @override
  Widget build(BuildContext context) {
    final online = friends.where((f) => f['online'] == true).toList();
    final shown = [
      ...online,
      ...friends.where((f) => f['online'] != true),
    ].take(3).toList();
    return LayoutBuilder(
      builder: (context, box) {
        double x(double value) => value * box.maxWidth / 390;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (online.isNotEmpty)
              Positioned(
                left: 16,
                right: 16,
                top: 0,
                child: Text(
                  tr(
                    context,
                    'contacts.onlineCount',
                  ).replaceAll('{count}', '${online.length}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: SkyColors.inkSoft,
                    fontSize: SocoTokens.label,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            if (showPeople && shown.length > 1) ...[
              Positioned.fill(
                child: CustomPaint(
                  painter: FlightPathPainter((size) {
                    final path = Path()
                      ..moveTo(x(62), 102)
                      ..quadraticBezierTo(x(120), -8, x(196), 52);
                    if (shown.length > 2) {
                      path.quadraticBezierTo(x(262), -18, x(330), 54);
                    }
                    return path;
                  }),
                ),
              ),
              Positioned(left: x(116), top: 24, child: const _Plane(.4)),
              if (shown.length > 2)
                Positioned(left: x(254), top: 9, child: const _Plane(.8)),
            ],
            if (showPeople)
              for (final (index, person) in shown.indexed)
                Positioned(
                  left: x(_stops[index].$1) - 50,
                  top: _stops[index].$2,
                  width: 100,
                  child: _stop(person),
                ),
          ],
        );
      },
    );
  }

  Widget _stop(Json person) => InkWell(
    onTap: () => onOpen(person),
    borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 50,
          height: 50,
          padding: const EdgeInsets.all(1),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: SkyColors.ink, width: 2),
          ),
          child: UserAvatar(
            name: _name(person),
            username: person['username']?.toString(),
            size: 44,
            showShadow: false,
            online: person['online'] == true,
            fetchProfileImage: fetchProfileImage,
          ),
        ),
        const SizedBox(height: 4),
        GlassPill(_name(person), height: 24),
      ],
    ),
  );
}

class _Plane extends StatelessWidget {
  const _Plane(this.angle);
  final double angle;

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: angle,
    child: const AppIcon(LucideIcons.plane, size: 18, color: SkyColors.ink),
  );
}
