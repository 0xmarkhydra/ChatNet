import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/sky_scene.dart';
import '../../../../localization.dart';
import '../journey_widgets.dart';
import '../../../../core/theme/sovo_hues.dart';

/// The current trip as a boarding pass.
class ProfileTripTicket extends StatelessWidget {
  const ProfileTripTicket({super.key, required this.trip, required this.onTap});
  final Json trip;
  final VoidCallback onTap;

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
                      child: Image.asset(
                        'assets/travel/scenes/tokyo.jpg',
                        fit: BoxFit.cover,
                        excludeFromSemantics: true,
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
                              tr(context, 'profile.travelTripActive'),
                              style: TextStyle(
                                color:
                                    Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? SovoHues.emerald400
                                    : SovoHues.emerald700,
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
