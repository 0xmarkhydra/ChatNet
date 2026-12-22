import 'package:flutter/gestures.dart'
    show DeviceGestureSettings, DragStartBehavior;
import 'package:flutter/material.dart';

import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';

/// Floating live-interpretation button. Drag it anywhere inside the shell;
/// on release it settles against the nearest side edge so it never sits over
/// the middle of messages or posts.
///
/// The shell owns [position] so the spot survives tab switches. A null
/// position means the default: right edge, just above the dock.
class InterpretationShortcut extends StatefulWidget {
  const InterpretationShortcut({
    super.key,
    required this.topInset,
    required this.bottomInset,
    required this.position,
    required this.onMoved,
    required this.onPressed,
    required this.tooltip,
    this.tucked = false,
  });

  /// Space reserved at the top (the header) and bottom (the dock).
  final double topInset;
  final double bottomInset;
  final Offset? position;
  final ValueChanged<Offset> onMoved;
  final VoidCallback onPressed;
  final String tooltip;

  /// Slides the button off its edge while the user scrolls down to read,
  /// together with the header and dock, so it does not sit on top of a post
  /// or a product card. It comes back as soon as the bars do.
  final bool tucked;

  static const double size = 48;
  static const double margin = 12;

  @override
  State<InterpretationShortcut> createState() => _InterpretationShortcutState();
}

class _InterpretationShortcutState extends State<InterpretationShortcut> {
  Offset? _drag;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    const size = InterpretationShortcut.size;
    const margin = InterpretationShortcut.margin;
    final c = context.sovo;
    final media = MediaQuery.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (context, area) {
        if (area.maxHeight < size * 2 || area.maxWidth < size * 2) {
          return const SizedBox.shrink();
        }
        final minX = margin;
        final maxX = area.maxWidth - size - margin;
        final minY = widget.topInset + margin;
        final maxY = (area.maxHeight - widget.bottomInset - size - margin)
            .clamp(minY, area.maxHeight - size)
            .toDouble();
        Offset clampPoint(Offset p) => Offset(
          p.dx.clamp(minX, maxX).toDouble(),
          p.dy.clamp(minY, maxY).toDouble(),
        );
        Offset snap(Offset p) {
          final point = clampPoint(p);
          final centre = point.dx + size / 2;
          return Offset(centre < area.maxWidth / 2 ? minX : maxX, point.dy);
        }

        final resting = snap(widget.position ?? Offset(maxX, maxY));
        final pos = _drag == null ? resting : clampPoint(_drag!);
        final tucked = widget.tucked && !_dragging;
        final towardLeft = pos.dx + size / 2 < area.maxWidth / 2;
        final motion = reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 220);
        final button = MediaQuery(
          // A small touch slop lets a short drag move the button, while a
          // tap still opens interpretation.
          data: media.copyWith(
            gestureSettings: const DeviceGestureSettings(touchSlop: 4),
          ),
          child: GestureDetector(
            key: const ValueKey('global-interpretation-drag'),
            // Count the drag from the touch point, so the button follows the
            // finger exactly instead of lagging by the slop.
            dragStartBehavior: DragStartBehavior.down,
            onPanStart: (_) => setState(() {
              _dragging = true;
              _drag = pos;
            }),
            onPanUpdate: (event) => setState(() {
              _drag = clampPoint((_drag ?? pos) + event.delta);
            }),
            onPanEnd: (_) => _release(snap),
            onPanCancel: () => _release(snap),
            child: MediaQuery(
              data: media,
              child: Tooltip(
                message: widget.tooltip,
                child: Material(
                  key: const ValueKey('global-interpretation-shortcut'),
                  color: c.primary,
                  shape: const CircleBorder(),
                  elevation: _dragging ? 8 : 4,
                  shadowColor: c.elevatedShadow,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: widget.onPressed,
                    child: const Center(
                      child: AppIcon(
                        LucideIcons.languages,
                        size: 22,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        return Stack(
          children: [
            AnimatedPositioned(
              duration: _dragging ? Duration.zero : motion,
              curve: Curves.easeOutCubic,
              left: pos.dx,
              top: pos.dy,
              width: size,
              height: size,
              child: IgnorePointer(
                ignoring: tucked,
                child: ExcludeSemantics(
                  excluding: tucked,
                  child: AnimatedSlide(
                    key: const ValueKey('global-interpretation-tuck'),
                    duration: motion,
                    curve: Curves.easeOutCubic,
                    offset: tucked
                        ? Offset(towardLeft ? -1.6 : 1.6, 0)
                        : Offset.zero,
                    child: AnimatedOpacity(
                      duration: motion,
                      opacity: tucked ? 0 : 1,
                      child: button,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _release(Offset Function(Offset) snap) {
    final dropped = _drag;
    setState(() {
      _dragging = false;
      _drag = null;
    });
    if (dropped != null) widget.onMoved(snap(dropped));
  }
}
