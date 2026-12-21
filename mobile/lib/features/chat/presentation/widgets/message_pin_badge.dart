import 'package:flutter/material.dart';

/// A pushpin whose metal tip overlaps the message surface. An explicit start
/// time makes scrolling/rebuilding a message safe: old pins stay still.
class MessagePinBadge extends StatefulWidget {
  const MessagePinBadge({super.key, this.animationStartedAt});

  final DateTime? animationStartedAt;
  static const duration = Duration(milliseconds: 420);

  @override
  State<MessagePinBadge> createState() => _MessagePinBadgeState();
}

class _MessagePinBadgeState extends State<MessagePinBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: MessagePinBadge.duration,
    value: 1,
  );

  void _syncAnimation() {
    final start = widget.animationStartedAt;
    if (start == null || MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
      return;
    }
    final elapsed = DateTime.now().difference(start).inMilliseconds;
    final progress = (elapsed / MessagePinBadge.duration.inMilliseconds)
        .clamp(0.0, 1.0)
        .toDouble();
    if (progress >= 1) {
      _controller.value = 1;
    } else {
      _controller.forward(from: progress);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant MessagePinBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animationStartedAt != widget.animationStartedAt) {
      _syncAnimation();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _controller,
          child: const CustomPaint(
            size: Size(26, 28),
            painter: _PushpinPainter(),
          ),
          builder: (context, child) {
            final t = _controller.value;
            final approach = (t / .66).clamp(0.0, 1.0).toDouble();
            final travel = Curves.easeInCubic.transform(approach);
            final settle = ((t - .66) / .34).clamp(0.0, 1.0).toDouble();
            final bounce = t < .66
                ? 0.0
                : 3 *
                      (1 - settle) *
                      Curves.easeOut.transform(
                        (settle * 2).clamp(0.0, 1.0).toDouble(),
                      );
            return Opacity(
              opacity: (t * 8).clamp(0.0, 1.0).toDouble(),
              child: Transform.translate(
                offset: Offset(-14 * (1 - travel), -29 * (1 - travel) - bounce),
                child: Transform.rotate(
                  angle: -.28 * (1 - travel),
                  alignment: Alignment.bottomRight,
                  child: Transform.scale(
                    scale: .82 + .18 * travel,
                    alignment: Alignment.bottomRight,
                    child: child,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _PushpinPainter extends CustomPainter {
  const _PushpinPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 26, size.height / 28);
    // Tilt the entire pin so its needle penetrates down and right.
    canvas.translate(12, 12);
    canvas.rotate(-.65);
    canvas.translate(-12, -12);
    final needle = Path()
      ..moveTo(10.5, 15)
      ..lineTo(13, 15)
      ..lineTo(12, 26)
      ..close();
    canvas.drawPath(needle, Paint()..color = const Color(0xFF9AA3AF));
    final body = Path()
      ..moveTo(8, 6)
      ..lineTo(16, 6)
      ..lineTo(15, 11)
      ..quadraticBezierTo(19, 12, 19, 15)
      ..quadraticBezierTo(12, 19, 5, 15)
      ..quadraticBezierTo(5, 12, 9, 11)
      ..close();
    canvas.drawShadow(body, Colors.black45, 1.5, false);
    canvas.drawPath(
      body,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFFF6767), Color(0xFFC91428)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(const Rect.fromLTWH(5, 6, 14, 12)),
    );
    final head = Rect.fromLTWH(6, 2, 12, 7);
    canvas.drawOval(
      head,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFFF7777), Color(0xFFE32035), Color(0xFFB81120)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(head),
    );
    canvas.drawOval(
      const Rect.fromLTWH(8, 3, 5, 1.8),
      Paint()..color = const Color(0x88FFFFFF),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PushpinPainter oldDelegate) => false;
}
