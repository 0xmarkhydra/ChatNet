import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Profile cover and avatar share one coordinate system (ChatNet.pen 06a/06c).
/// The requested circular cutout has a uniform 10 px gap around the 104 px frame.
class ProfileHeroGeometry {
  const ProfileHeroGeometry({
    required this.avatarTop,
    required this.coverBottom,
    required this.imageHeight,
  });

  static const own = ProfileHeroGeometry(
    avatarTop: 160,
    coverBottom: 222,
    imageHeight: 272,
  );
  static const visitor = ProfileHeroGeometry(
    avatarTop: 178,
    coverBottom: 238,
    imageHeight: 288,
  );
  static const double avatarLeft = 16;
  static const double avatarSize = 104;
  static const double photoSize = avatarSize - 16;
  static const double cutoutRadius = avatarSize / 2 + 10;

  final double avatarTop;
  final double coverBottom;
  final double imageHeight;
  Offset get avatarCenter =>
      Offset(avatarLeft + avatarSize / 2, avatarTop + avatarSize / 2);
  double get height => avatarTop + avatarSize + 4;
}

/// Concentric circular arc, with tangent transitions into the card surface.
class ProfileCoverWaveClipper extends CustomClipper<Path> {
  const ProfileCoverWaveClipper({required this.geometry});
  final ProfileHeroGeometry geometry;

  @override
  Path getClip(Size size) {
    final center = geometry.avatarCenter;
    const radius = ProfileHeroGeometry.cutoutRadius;
    final bottom = geometry.coverBottom.clamp(0.0, size.height).toDouble();
    final circle = Rect.fromCircle(center: center, radius: radius);
    const joinAngle = -math.pi / 4;
    final join =
        center + Offset(math.cos(joinAngle), math.sin(joinAngle)) * radius;
    final end = center.dx + radius * 1.95;
    final start = 2 * center.dx - end;
    final leftJoin = 2 * center.dx - join.dx;
    final cutout = Path()
      ..moveTo(start, bottom)
      // Mirror the right shoulder; the viewport naturally clips its left edge.
      ..cubicTo(
        start + 28,
        bottom,
        leftJoin - 22,
        join.dy + 22,
        leftJoin,
        join.dy,
      )
      ..arcTo(circle, math.pi * 1.25, math.pi * .5, false)
      ..cubicTo(join.dx + 22, join.dy + 22, end - 28, bottom, end, bottom)
      ..lineTo(size.width, bottom)
      ..close();
    return Path.combine(
      PathOperation.difference,
      Path()..addRect(Rect.fromLTWH(0, 0, size.width, bottom)),
      cutout,
    );
  }

  @override
  bool shouldReclip(ProfileCoverWaveClipper oldClipper) =>
      oldClipper.geometry != geometry;
}
