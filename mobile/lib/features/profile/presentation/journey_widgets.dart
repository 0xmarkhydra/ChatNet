import 'package:flutter/material.dart';
import 'package:soco/core/theme/sovo_font.dart';

import '../../../api.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import 'trip_cover_art.dart';
import '../../../core/theme/soco_tokens.dart';

/// Shared building blocks for the Sovo journey screens (overview, trips,
/// itinerary). Colours come from [SovoColors] so light and dark both work.

DateTime? journeyDate(Object? raw) {
  final text = raw?.toString() ?? '';
  if (text.length != 10) return null;
  final date = DateTime.tryParse(text);
  if (date == null || date.toIso8601String().substring(0, 10) != text) {
    return null;
  }
  return date;
}

String journeyShortDate(BuildContext context, Object? raw) {
  final date = journeyDate(raw);
  return date == null
      ? ''
      : MaterialLocalizations.of(context).formatShortMonthDay(date);
}

/// "20 thg 12 – 24 thg 12" style range; a single day when both match.
String journeyDateRange(BuildContext context, Object? start, Object? end) {
  final a = journeyShortDate(context, start);
  final b = journeyShortDate(context, end);
  if (a.isEmpty) return b;
  if (b.isEmpty || a == b) return a;
  return '$a – $b';
}

/// Countdown or status caption for a trip relative to [today] (YYYY-MM-DD).
(String, bool) journeyTripCaption(
  BuildContext context,
  Json trip,
  String today,
) {
  String t(String key) => tr(context, 'profile.travel$key');
  final start = journeyDate(trip['startDate']);
  final end = journeyDate(trip['endDate']);
  final now = journeyDate(today);
  if (start == null || now == null) return (t('NoDates'), false);
  if (end != null && end.isBefore(now)) return (t('TripPast'), false);
  final days = start.difference(now).inDays;
  if (days <= 0) return (t('TripActive'), true);
  return (t('DaysLeft').replaceAll('{n}', '$days'), true);
}

ButtonStyle journeyPillButton(BuildContext context) {
  final s = context.sovo;
  return FilledButton.styleFrom(
    backgroundColor: s.primary,
    foregroundColor: Colors.white,
    minimumSize: const Size(0, 44),
    padding: const EdgeInsets.symmetric(horizontal: 14),
    shape: const StadiumBorder(),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    textStyle: const TextStyle(
      fontFamily: kSovoFontFamily,
      fontSize: 13,
      fontWeight: FontWeight.w700,
    ),
  );
}

class JourneyIconTile extends StatelessWidget {
  const JourneyIconTile(this.icon, {super.key, this.size = 36});
  final IconData icon;
  final double size;
  @override
  Widget build(BuildContext context) {
    final s = context.sovo;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: s.primarySoft,
        borderRadius: BorderRadius.circular(size * .3),
      ),
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: AppIcon(icon, size: size * .52, color: s.accent),
        ),
      ),
    );
  }
}

class JourneyCoverChip extends StatelessWidget {
  const JourneyCoverChip(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0x730b1020),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: const Color(0x40ffffff)),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: const BoxDecoration(
              color: Color(0xff4ade80),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class JourneyStatusChip extends StatelessWidget {
  const JourneyStatusChip(this.label, {super.key, this.strong = true});
  final String label;
  final bool strong;
  @override
  Widget build(BuildContext context) {
    final s = context.sovo;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: strong ? s.primarySoft : s.surface2,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        child: Text(
          label,
          maxLines: 1,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: strong ? s.onPrimarySoft : s.text2,
          ),
        ),
      ),
    );
  }
}

class JourneyStatTile extends StatelessWidget {
  const JourneyStatTile({
    super.key,
    required this.value,
    required this.label,
    this.onTap,
  });
  final String value, label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final s = context.sovo;
    return Material(
      color: s.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: s.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  value,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.4,
                    color: s.text,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: SocoTokens.caption, color: s.text2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class JourneyCoverThumb extends StatelessWidget {
  const JourneyCoverThumb(this.trip, {super.key, this.size = 56, this.photo});
  final Json trip;
  final double size;
  final String? photo;
  @override
  Widget build(BuildContext context) {
    final raw = trip['cover'];
    final cover = raw is Json ? raw : null;
    if (!TripCoverArt.available(cover) && photo == null) {
      return JourneyIconTile(LucideIcons.mapPin, size: size);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * .25),
      child: SizedBox.square(
        dimension: size,
        child: TripCoverArt(cover: cover, fallbackUrl: photo),
      ),
    );
  }
}

class JourneyTripRow extends StatelessWidget {
  const JourneyTripRow({
    super.key,
    required this.trip,
    required this.today,
    this.onTap,
  });
  final Json trip;
  final String today;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final s = context.sovo;
    final (caption, strong) = journeyTripCaption(context, trip, today);
    final meta = [
      (trip['destination'] ?? '').toString().trim(),
      journeyDateRange(context, trip['startDate'], trip['endDate']),
    ].where((v) => v.isNotEmpty).join(' · ');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          children: [
            JourneyCoverThumb(trip),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (trip['title'] ?? '').toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: s.text,
                    ),
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: s.text2),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            JourneyStatusChip(caption, strong: strong),
          ],
        ),
      ),
    );
  }
}

/// Dashed call-to-action used for "create trip" and empty itinerary days.
class JourneyDashedButton extends StatelessWidget {
  const JourneyDashedButton({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
    this.height = 48,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final double height;
  @override
  Widget build(BuildContext context) {
    final s = context.sovo;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: CustomPaint(
          painter: _DashedBorder(s.text3),
          child: SizedBox(
            height: height,
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIcon(icon, size: 18, color: s.accent),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: s.accent,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  const _DashedBorder(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: .55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          const Radius.circular(14),
        ).deflate(.7),
      );
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 9) {
        canvas.drawPath(metric.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}

class JourneyShortcutTile extends StatelessWidget {
  const JourneyShortcutTile({
    super.key,
    required this.icon,
    required this.label,
    this.iconKey,
    this.onTap,
  });
  final IconData icon;
  final String label;
  final Key? iconKey;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final s = context.sovo;
    return Material(
      color: s.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: s.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 92),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                JourneyIconTile(icon, key: iconKey),
                const SizedBox(height: 8),
                Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                    color: s.text,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
