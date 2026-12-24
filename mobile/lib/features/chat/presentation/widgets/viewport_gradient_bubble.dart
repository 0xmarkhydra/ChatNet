import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Paints a rounded fill whose gradient spans the whole screen, so each
/// outgoing bubble shows the slice behind it: violet near the top, the
/// primary colour near the composer. The fill shifts as the list scrolls.
class ViewportGradientBubble extends SingleChildRenderObjectWidget {
  const ViewportGradientBubble({
    super.key,
    required this.base,
    required this.borderRadius,
    super.child,
  });

  /// Colour at the bottom of the screen; the top is the same colour turned
  /// 30° towards violet, which keeps white text at least as readable.
  final Color base;
  final BorderRadius borderRadius;

  /// Top-to-bottom colours of the screen-wide gradient.
  static List<Color> colorsFor(Color base) {
    final hsl = HSLColor.fromColor(base);
    Color turn(double degrees) =>
        hsl.withHue((hsl.hue + degrees) % 360).toColor();
    return [turn(30), turn(12), base];
  }

  @override
  RenderViewportGradientBubble createRenderObject(BuildContext context) =>
      RenderViewportGradientBubble(
        colors: colorsFor(base),
        borderRadius: borderRadius,
        screenHeight: MediaQuery.sizeOf(context).height,
        scroll: Scrollable.maybeOf(context)?.position,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderViewportGradientBubble renderObject,
  ) {
    renderObject
      ..colors = colorsFor(base)
      ..borderRadius = borderRadius
      ..screenHeight = MediaQuery.sizeOf(context).height
      ..scroll = Scrollable.maybeOf(context)?.position;
  }
}

class RenderViewportGradientBubble extends RenderProxyBox {
  RenderViewportGradientBubble({
    required List<Color> colors,
    required BorderRadius borderRadius,
    required double screenHeight,
    ScrollPosition? scroll,
  }) : _colors = colors,
       _borderRadius = borderRadius,
       _screenHeight = screenHeight,
       _scroll = scroll;

  List<Color> _colors;
  List<Color> get colors => _colors;
  set colors(List<Color> value) {
    if (listEquals(value, _colors)) return;
    _colors = value;
    markNeedsPaint();
  }

  BorderRadius _borderRadius;
  set borderRadius(BorderRadius value) {
    if (value == _borderRadius) return;
    _borderRadius = value;
    markNeedsPaint();
  }

  double _screenHeight;
  set screenHeight(double value) {
    if (value == _screenHeight) return;
    _screenHeight = value;
    markNeedsPaint();
  }

  ScrollPosition? _scroll;
  set scroll(ScrollPosition? value) {
    if (identical(value, _scroll)) return;
    if (attached) _scroll?.removeListener(markNeedsPaint);
    _scroll = value;
    if (attached) _scroll?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  /// The screen-wide gradient, in this box's own coordinates.
  Rect gradientRect() {
    final top = localToGlobal(Offset.zero).dy;
    return Rect.fromLTWH(0, -top, size.width, _screenHeight);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _scroll?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _scroll?.removeListener(markNeedsPaint);
    super.detach();
  }

  // Like a decorated box, the whole painted bubble takes taps, not only
  // its text, so a double tap or long press on the padding still lands.
  @override
  bool hitTestSelf(Offset position) =>
      _borderRadius.toRRect(Offset.zero & size).contains(position);

  @override
  void paint(PaintingContext context, Offset offset) {
    final shape = _borderRadius.toRRect(offset & size);
    final shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: _colors,
    ).createShader(gradientRect().shift(offset));
    context.canvas.drawRRect(shape, Paint()..shader = shader);
    super.paint(context, offset);
  }
}
