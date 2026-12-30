import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/soco_tokens.dart';
import '../theme/sovo_colors.dart';
import 'app_icon.dart';
import '../theme/sovo_hues.dart';

/// The approved travel scenes behind the five main tabs.
enum SkyScene {
  chat('hanoi', [
    SovoHues.skyDuskABF,
    SovoHues.skyDuskA99,
    SovoHues.skyDuskAB3,
  ]),
  explore('tokyo', [
    SovoHues.skyDuskAB3,
    SovoHues.skyDuskA59,
    SovoHues.skyDuskA80,
  ]),
  feed('saigon', [
    SovoHues.skyDuskAE6,
    SovoHues.skyPlumA66,
    SovoHues.passportVioletA26,
  ]),
  profile('danang', [
    SovoHues.skyDuskAD9,
    SovoHues.skyDuskAB3,
    SovoHues.skyDuskA1A,
  ]),
  contacts('bay', [
    SovoHues.skyDuskAA6,
    SovoHues.skyTwilightA47,
    SovoHues.skyDuskA38,
  ]),

  /// Not a tab: the people looking for travel company.
  companions('kyoto', [
    SovoHues.skyDuskAD9,
    SovoHues.skyDuskAA6,
    SovoHues.skyDuskAB3,
  ]);

  const SkyScene(this.photo, this.overlay);
  final String photo;
  final List<Color> overlay;
}

/// Colours that sit on a scene. They are the same in light and dark mode.
abstract final class SkyColors {
  static const ink = SovoHues.white;
  static const inkSoft = SovoHues.skyInkSoft;
  static const gold = SovoHues.skyGold;
  static const coral = SovoHues.skyCoral;
  static const glass = SovoHues.nightScrimA59;
  static const glassStrong = SovoHues.nightScrimAB8;
  static const glassLine = SovoHues.whiteA40;
}

/// Height of the status bar, also below a [SafeArea] that already consumed it.
double skyTopInset(BuildContext context) =>
    MediaQueryData.fromView(View.of(context)).viewPadding.top;

/// Lets a scene paint behind the status bar while its slot still clips.
class SkySlotClipper extends CustomClipper<Rect> {
  const SkySlotClipper(this.top);
  final double top;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, -top, size.width, size.height);

  @override
  bool shouldReclip(SkySlotClipper oldClipper) => oldClipper.top != top;
}

/// Photo, colour wash and wave edge. Fills its parent and bleeds upwards
/// behind the status bar.
class SkyBackdrop extends StatelessWidget {
  const SkyBackdrop({
    super.key,
    required this.scene,
    this.image,
    this.waveHeight = 44,
  });

  final SkyScene scene;

  /// Replaces the scene photo, for example with the user's own cover.
  final Widget? image;
  final double waveHeight;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: ExcludeSemantics(
        child: CustomPaint(
          foregroundPainter: _WavePainter(context.sovo.bg, waveHeight),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Keeps the white title readable until the photo is there.
              const ColoredBox(color: SovoHues.skyDusk),
              image ??
                  Image.asset(
                    'assets/travel/scenes/${scene.photo}.jpg',
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: scene.overlay,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The wave edge, closed towards [close]: the bottom to paint it, the top to
/// cut it out.
Path _wavePath(Size size, double height, double close) {
  double x(double v) => v * size.width / 390;
  double y(double v) => size.height - height + v * height / 44;
  return Path()
    ..moveTo(-1, y(24))
    ..cubicTo(x(58), y(24), x(80), y(4), x(142), y(4))
    ..cubicTo(x(212), y(4), x(238), y(30), x(308), y(30))
    ..cubicTo(x(346), y(30), x(370), y(22), size.width + 1, y(14))
    ..lineTo(size.width + 1, close)
    ..lineTo(-1, close)
    ..close();
}

/// Cuts the wave out so that whatever is below the scene shows through.
class SkyWaveClipper extends CustomClipper<Path> {
  const SkyWaveClipper(this.height);
  final double height;

  @override
  Path getClip(Size size) => _wavePath(size, height, -1);

  @override
  bool shouldReclip(SkyWaveClipper oldClipper) => oldClipper.height != height;
}

class _WavePainter extends CustomPainter {
  const _WavePainter(this.color, this.height);
  final Color color;
  final double height;

  @override
  void paint(Canvas canvas, Size size) {
    if (height == 0) return;
    canvas.drawPath(
      _wavePath(size, height, size.height + 1),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.color != color || old.height != height;
}

/// A dotted flight path in local coordinates.
class FlightPathPainter extends CustomPainter {
  const FlightPathPainter(this.build, {this.color = SkyColors.ink});
  final Path Function(Size size) build;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (final metric in build(size).computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += 8) {
        canvas.drawPath(
          metric.extractPath(at, math.min(at + 2, metric.length)),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(FlightPathPainter old) => old.color != color;
}

/// 44 px hit area around a 40 px glass circle; [solid] is the main action.
ButtonStyle skyButtonStyle({bool solid = false}) => IconButton.styleFrom(
  fixedSize: const Size.square(SocoTokens.controlMd),
  minimumSize: const Size.square(SocoTokens.controlMd),
  tapTargetSize: MaterialTapTargetSize.padded,
  visualDensity: const VisualDensity(horizontal: -1, vertical: -1),
  padding: EdgeInsets.zero,
  iconSize: SocoTokens.iconMd,
  shape: const CircleBorder(),
  side: solid ? null : const BorderSide(color: SkyColors.glassLine),
  foregroundColor: solid ? SovoHues.blue600 : SkyColors.ink,
  backgroundColor: solid ? SkyColors.ink : SkyColors.glass,
);

/// The look of [skyButtonStyle] for a menu trigger, which is not an IconButton.
class SkyActionCircle extends StatelessWidget {
  const SkyActionCircle(this.icon, {super.key, this.solid = false});
  final IconData icon;
  final bool solid;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: SocoTokens.controlMd,
      height: SocoTokens.controlMd,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: solid ? SkyColors.ink : SkyColors.glass,
        shape: BoxShape.circle,
        border: solid ? null : Border.all(color: SkyColors.glassLine),
      ),
      child: AppIcon(
        icon,
        size: SocoTokens.iconMd,
        color: solid ? SovoHues.blue600 : SkyColors.ink,
      ),
    ),
  );
}

/// Small translucent label used on scenes and photos.
class GlassPill extends StatelessWidget {
  const GlassPill(this.label, {super.key, this.icon, this.height = 28});
  final String label;
  final IconData? icon;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    constraints: BoxConstraints(minHeight: height),
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(
      color: SkyColors.glassStrong,
      borderRadius: BorderRadius.circular(height / 2),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          AppIcon(icon!, size: SocoTokens.iconSm, color: SkyColors.ink),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: SkyColors.ink,
              fontSize: SocoTokens.caption,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}
