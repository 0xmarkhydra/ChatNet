import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/sky_scene.dart';
import '../../../../localization.dart';
import '../journey_widgets.dart';
import '../trip_cover_art.dart';
import '../../../../core/theme/sovo_hues.dart';

/// A trip as a boarding pass. A trip under way also shows its day.
class ProfileTripTicket extends StatelessWidget {
  const ProfileTripTicket({super.key, required this.trip, required this.onTap});
  final Json trip;
  final VoidCallback onTap;

  /// Day number and length of a trip that covers [today].
  static (int, int)? _day(Json trip, String today) {
    final start = journeyDate(trip['startDate']);
    final end = journeyDate(trip['endDate']);
    final now = journeyDate(today);
    if (start == null || end == null || now == null) return null;
    if (now.isBefore(start) || now.isAfter(end)) return null;
    // Rounded, because a day has 23 or 25 hours when the clock changes.
    int days(DateTime to) => (to.difference(start).inHours / 24).round() + 1;
    return (days(now), days(end));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.sovo;
    final destination = trip['destination']?.toString() ?? '';
    final title = trip['title']?.toString() ?? '';
    final dates = journeyDateRange(context, trip['startDate'], trip['endDate']);
    final detail = [
      if (title.isNotEmpty) destination,
      dates,
    ].where((part) => part.isNotEmpty).join(' · ');
    final members = trip['memberCount'];
    final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
    final day = _day(trip, today);
    final ongoing = trip['current'] == true || day != null;
    final (caption, soon) = journeyTripCaption(context, trip, today);
    final status = day != null
        ? tr(context, 'profile.tripOngoingDay')
              .replaceFirst('{day}', '${day.$1}')
              .replaceFirst('{total}', '${day.$2}')
        : ongoing
        ? tr(context, 'profile.tripOngoing')
        : caption;
    final cover = trip['cover'] is Json ? trip['cover'] as Json : null;
    return Semantics(
      button: true,
      child: Material(
        color: colors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: colors.line),
        ),
        child: InkWell(
          key: const ValueKey('profile-current-trip'),
          onTap: onTap,
          child: CustomPaint(
            foregroundPainter: _TearPainter(colors.bg, colors.line),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 96),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 88,
                      child: ColoredBox(
                        color: colors.primarySoft,
                        child: TripCoverArt.available(cover)
                            ? TripCoverArt(cover: cover)
                            : Center(
                                child: AppIcon(
                                  LucideIcons.mapPin,
                                  size: SocoTokens.iconLg,
                                  color: colors.accent,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(width: SocoTokens.space4),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: SocoTokens.space3,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: SocoTokens.space1,
                          children: [
                            Text(
                              status,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ongoing
                                    ? Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? SovoHues.emerald400
                                          : SovoHues.emerald700
                                    : soon
                                    ? colors.accent
                                    : colors.text2,
                                fontSize: SocoTokens.caption,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              title.isEmpty ? destination : title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.text,
                                fontSize: SocoTokens.subtitle,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (detail.isNotEmpty)
                              Text(
                                detail,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.text3,
                                  fontSize: SocoTokens.caption,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            if (members is int && members > 0)
                              Text(
                                tr(
                                  context,
                                  'feedx.members',
                                ).replaceFirst('{n}', '$members'),
                                style: TextStyle(
                                  color: colors.text2,
                                  fontSize: SocoTokens.caption,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            if (day != null && day.$2 > 1)
                              _DayProgress(day: day.$1, total: day.$2),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: SocoTokens.space3),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One dash for each day with a plane on today; a long trip is scaled down.
class _DayProgress extends StatelessWidget {
  const _DayProgress({required this.day, required this.total});
  final int day, total;

  @override
  Widget build(BuildContext context) {
    final colors = context.sovo;
    final slots = total.clamp(2, 7);
    final at = ((day - 1) * (slots - 1) / (total - 1)).round();
    return ExcludeSemantics(
      child: Row(
        key: const ValueKey('profile-trip-progress'),
        spacing: SocoTokens.space1,
        children: [
          for (var i = 0; i < slots; i++)
            if (i == at)
              AppIcon(
                LucideIcons.plane,
                size: SocoTokens.iconSm,
                color: colors.accent,
              )
            else
              Flexible(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 28),
                  height: 4,
                  decoration: BoxDecoration(
                    color: i < at ? colors.accent : colors.line,
                    borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _TearPainter extends CustomPainter {
  const _TearPainter(this.background, this.line);
  final Color background, line;

  @override
  void paint(Canvas canvas, Size size) {
    const x = 88.0;
    FlightPathPainter(
      (size) => Path()
        ..moveTo(x, 12)
        ..lineTo(x, size.height - 12),
      color: line,
    ).paint(canvas, size);
    for (final y in [0.0, size.height]) {
      final notch = Offset(x, y);
      canvas.drawCircle(notch, 8, Paint()..color = background);
      canvas.drawCircle(
        notch,
        8,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_TearPainter old) =>
      old.background != background || old.line != line;
}
