import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/sky_scene.dart';

/// Round postmark with the place and day of a post that has a check-in.
class PostStamp extends StatelessWidget {
  const PostStamp({super.key, required this.place, required this.date});
  final String place;
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final color = context.sovo.accent;
    final day = MaterialLocalizations.of(context).formatShortMonthDay(date);
    final style = TextStyle(
      color: color,
      fontSize: SocoTokens.caption,
      height: 1.15,
      fontWeight: FontWeight.w600,
    );
    return ExcludeSemantics(
      child: CustomPaint(
        painter: FlightPathPainter(
          (size) => Path()..addOval((Offset.zero & size).deflate(1)),
          color: color,
        ),
        child: SizedBox.square(
          dimension: 60,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: MediaQuery.withNoTextScaling(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    // "Shibuya Sky, Tokyo" keeps the city.
                    place.split(',').last.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.copyWith(fontWeight: FontWeight.w700),
                  ),
                  Text(day, maxLines: 1, style: style),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
