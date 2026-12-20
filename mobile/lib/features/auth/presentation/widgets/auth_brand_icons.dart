part of '../../../../auth_screen.dart';

// Brand marks drawn on the sign-in screen.
class _AuthBrandIcon extends StatelessWidget {
  const _AuthBrandIcon();
  @override
  Widget build(BuildContext context) => const SocoLogo(size: 46);
}

class _GoogleAuthIcon extends CustomPainter {
  const _GoogleAuthIcon();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    void draw(Path p, int color) =>
        canvas.drawPath(p, Paint()..color = Color(color));
    draw(
      Path()
        ..moveTo(22.56, 12.25)
        ..relativeCubicTo(0, -.78, -.07, -1.53, -.2, -2.25)
        ..lineTo(12, 10)
        ..relativeLineTo(0, 4.26)
        ..relativeLineTo(5.92, 0)
        ..relativeCubicTo(-.26, 1.37, -1.04, 2.53, -2.21, 3.31)
        ..relativeLineTo(0, 2.77)
        ..relativeLineTo(3.57, 0)
        ..relativeCubicTo(2.08, -1.92, 3.28, -4.74, 3.28, -8.09)
        ..close(),
      0xff4285f4,
    );
    draw(
      Path()
        ..moveTo(12, 23)
        ..relativeCubicTo(2.97, 0, 5.46, -.98, 7.28, -2.66)
        ..relativeLineTo(-3.57, -2.77)
        ..relativeCubicTo(-.98, .66, -2.23, 1.06, -3.71, 1.06)
        ..relativeCubicTo(-2.86, 0, -5.29, -1.93, -6.16, -4.53)
        ..lineTo(2.18, 14.1)
        ..relativeLineTo(0, 2.84)
        ..cubicTo(3.99, 20.53, 7.7, 23, 12, 23)
        ..close(),
      0xff34a853,
    );
    draw(
      Path()
        ..moveTo(5.84, 14.09)
        ..relativeCubicTo(-.22, -.66, -.35, -1.36, -.35, -2.09)
        ..relativeCubicTo(0, -.73, .13, -1.43, .35, -2.09)
        ..lineTo(5.84, 7.06)
        ..lineTo(2.18, 7.06)
        ..cubicTo(1.43, 8.55, 1, 10.22, 1, 12)
        ..relativeCubicTo(0, 1.78, .43, 3.45, 1.18, 4.94)
        ..relativeLineTo(2.85, -2.22)
        ..relativeLineTo(.81, -.63)
        ..close(),
      0xfffbbc05,
    );
    draw(
      Path()
        ..moveTo(12, 5.38)
        ..relativeCubicTo(1.62, 0, 3.06, .56, 4.21, 1.64)
        ..relativeLineTo(3.15, -3.15)
        ..cubicTo(17.45, 2.09, 14.97, 1, 12, 1)
        ..cubicTo(7.7, 1, 3.99, 3.47, 2.18, 7.06)
        ..relativeLineTo(3.66, 2.84)
        ..relativeCubicTo(.87, -2.6, 3.3, -4.52, 6.16, -4.52)
        ..close(),
      0xffea4335,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GoogleAuthIcon oldDelegate) => false;
}
