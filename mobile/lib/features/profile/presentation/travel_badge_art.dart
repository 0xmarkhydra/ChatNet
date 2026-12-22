import 'package:flutter/material.dart';

/// Level 0 is locked and previews the bronze frame.
class TravelBadgeArt extends StatelessWidget {
  const TravelBadgeArt({
    super.key,
    required this.code,
    required this.level,
    required this.size,
  });

  final String code;
  final int level;
  final double size;

  @override
  Widget build(BuildContext context) {
    final frame = level < 1 ? 1 : level;
    // The diamond shield has a smaller, slightly lower opening.
    final art = size * (frame == 5 ? .443 : .5316);
    final top = frame == 5 ? size * .2848 : (size - art) / 2;
    Widget image(String name, double side) => Image.asset(
      'assets/travel/badges/$name.webp',
      width: side,
      height: side,
      excludeFromSemantics: true,
    );
    return SizedBox.square(
      dimension: size,
      child: Stack(
        children: [
          image('frame-$frame', size),
          Positioned(
            left: (size - art) / 2,
            top: top,
            child: image(frame > 2 ? '$code-rays' : code, art),
          ),
        ],
      ),
    );
  }
}
