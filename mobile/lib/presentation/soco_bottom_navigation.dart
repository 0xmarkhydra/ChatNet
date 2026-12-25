import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/soco_dark_theme.dart';
import '../localization.dart';
import '../theme.dart';
import '../widgets.dart';
import 'mobile_shell_state.dart';
import 'package:soco/core/widgets/soco_nav_icons.dart';

/// Y of the bar's top edge inside the widget; the space above it is only for
/// the floating ball and the unread badge.
const _edgeY = 22.0;
const _ballRadius = 24.0;
const _durationMs = 560.0;

double _unit(double value) => value.clamp(0.0, 1.0).toDouble();

/// Sovo Wave Nav (FigCraft page 01d): five tabs on a bar whose top edge dips
/// to hold the selected one. On a tab change the ball sinks behind the bar,
/// the dip glides to the new tab and the ball rises there.
class SocoBottomNavigationBar extends StatefulWidget {
  const SocoBottomNavigationBar({
    super.key,
    required this.selected,
    required this.onSelected,
    required this.unreadTotal,
    this.bleed = EdgeInsets.zero,
    this.username = '',
    this.displayName = '',
    this.avatarUrl,
  });

  static const height = 88.0;

  final SocoTab selected;
  final ValueChanged<SocoTab> onSelected;
  final int unreadTotal;

  /// Display insets around the bar that its surface is painted into.
  final EdgeInsets bleed;
  final String username;
  final String displayName;
  final String? avatarUrl;

  @override
  State<SocoBottomNavigationBar> createState() =>
      _SocoBottomNavigationBarState();
}

class _SocoBottomNavigationBarState extends State<SocoBottomNavigationBar>
    with SingleTickerProviderStateMixin {
  /// Chat, Danh bạ, Khám phá, Bảng tin, Cá nhân, in this order.
  static const _destinations = <({SocoTab tab, String label})>[
    (tab: SocoTab.chat, label: 'nav.chatTab'),
    (tab: SocoTab.contacts, label: 'nav.contactsTab'),
    (tab: SocoTab.discover, label: 'nav.exploreTab'),
    (tab: SocoTab.feed, label: 'nav.feed'),
    (tab: SocoTab.profile, label: 'nav.profile'),
  ];

  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _durationMs.toInt()),
    value: 1,
  );
  late int _to = _index(widget.selected);
  late int _previous = _to;

  /// Start of the glide, in tab slots.
  late double _from = _to.toDouble();

  /// The market is reached inside Khám phá, so it highlights that tab.
  static int _index(SocoTab tab) => _destinations.indexWhere(
    (item) => item.tab == (tab == SocoTab.market ? SocoTab.discover : tab),
  );

  _WaveFrame get _frame =>
      _WaveFrame.at(_motion.value * _durationMs, _from, _to);

  @override
  void didUpdateWidget(SocoBottomNavigationBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _index(widget.selected);
    if (next == _to) return;
    final frame = _frame;
    _previous = frame.landed ? _to : _previous;
    _to = next;
    if (MediaQuery.disableAnimationsOf(context)) {
      _from = next.toDouble();
      _motion.value = 1;
      return;
    }
    // Continue from where an interrupted move is: same ball height, same x.
    final start = 90 * math.sqrt(_unit(1 - frame.rise));
    final eased = _WaveFrame.glide(start);
    _from = (frame.slot - next * eased) / (1 - eased);
    _motion.forward(from: start / _durationMs);
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  String? _unreadSemanticsValue(BuildContext context, SocoTab tab) {
    final count = widget.unreadTotal;
    if (tab != SocoTab.chat || count <= 0) return null;
    final key = count == 1 ? 'nav.unreadOne' : 'nav.unreadCount';
    return tr(context, key).replaceAll('{count}', '$count');
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final muted = dark ? SocoDarkColors.muted : socoMuted;
    final active = dark ? SocoDarkColors.accentText : socoBlue;
    final ball = dark ? SocoDarkColors.primary : socoBlue;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: SizedBox(
        key: const ValueKey('bottom-navigation'),
        height: SocoBottomNavigationBar.height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final slot = math.min(width, 800.0) / _destinations.length;
            final left = (width - slot * _destinations.length) / 2;
            double center(num index) => left + slot * (index + .5);
            final row = Positioned(
              left: left,
              right: left,
              top: _edgeY,
              bottom: 0,
              child: Row(
                children: [
                  for (final (index, item) in _destinations.indexed)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: index == _to,
                        label: tr(context, item.label),
                        value: _unreadSemanticsValue(context, item.tab),
                        child: _NavButton(
                          key: ValueKey('nav-${item.tab.name}'),
                          onTap: () => widget.onSelected(item.tab),
                          reducedMotion: reduceMotion,
                          child: ExcludeSemantics(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(2, 44, 2, 4),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  tr(context, item.label),
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 11,
                                    height: 1.25,
                                    fontWeight: index == _to
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: index == _to ? active : muted,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
            return AnimatedBuilder(
              animation: _motion,
              child: row,
              builder: (context, row) {
                final frame = _frame;
                final x = center(frame.slot);
                final shown = frame.landed ? _to : _previous;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: x - _ballRadius,
                      top: frame.ballY - _ballRadius,
                      width: _ballRadius * 2,
                      height: _ballRadius * 2,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          key: const ValueKey('nav-selection-indicator'),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: ball,
                          ),
                          child: Center(
                            child: Opacity(
                              opacity: frame.landed ? 1 : 1 - frame.sink,
                              child: ClipPath(
                                clipper: _DrawInClipper(
                                  frame.landed ? frame.draw : 1,
                                ),
                                child: _glyph(shown, Colors.white, true),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          key: const ValueKey('nav-capsule'),
                          painter: _WavePainter(
                            x: x,
                            depth: frame.depth,
                            stretch: frame.stretch,
                            bleed: widget.bleed,
                            surface: dark
                                ? SocoDarkColors.surface
                                : Colors.white,
                            line: highContrast
                                ? muted
                                : dark
                                ? SocoDarkColors.line
                                : socoLine,
                            accent: active,
                            violet: dark ? SocoDarkColors.violet : socoViolet,
                          ),
                        ),
                      ),
                    ),
                    for (var i = 0; i < _destinations.length; i++)
                      if (_clearOfDip(center(i) - x) case final opacity
                          when opacity > 0)
                        Positioned(
                          left: center(i) - 14,
                          top: _edgeY + 14,
                          width: 28,
                          height: 28,
                          child: IgnorePointer(
                            child: Opacity(
                              opacity: opacity,
                              child: Center(child: _glyph(i, muted, false)),
                            ),
                          ),
                        ),
                    row!,
                    if (widget.unreadTotal > 0)
                      _badge(center(0), _badgeOnBall(frame)),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  /// Icons fade out while the dip passes over them.
  static double _clearOfDip(double distance) =>
      _unit((distance.abs() - 22) / 34);

  /// 1 when the badge sits on Chat's ball, 0 when it rides the bar's edge.
  double _badgeOnBall(_WaveFrame frame) {
    if (_to == 0) return frame.draw;
    return _previous == 0 && !frame.landed ? 1 - frame.sink : 0;
  }

  Widget _badge(double chatX, double onBall) => Positioned(
    left: chatX + 18 * onBall - 20,
    top: _edgeY - 7 * onBall - 8,
    width: 40,
    height: 16,
    child: IgnorePointer(
      child: ExcludeSemantics(
        child: Center(
          child: Container(
            constraints: const BoxConstraints(minWidth: 20),
            padding: const EdgeInsets.symmetric(horizontal: 5),
            decoration: const BoxDecoration(
              color: socoRed,
              borderRadius: BorderRadius.all(Radius.circular(8)),
            ),
            child: Center(
              widthFactor: 1,
              child: Text(
                widget.unreadTotal > 99 ? '99+' : '${widget.unreadTotal}',
                textScaler: TextScaler.noScaling,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  height: 1,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// The account tab shows the user's own avatar, like other social apps.
  Widget _glyph(int index, Color color, bool onBall) {
    final tab = _destinations[index].tab;
    if (tab != SocoTab.profile) {
      return SocoNavIcon(tab: tab, size: 23, color: color);
    }
    final name = widget.displayName.trim().isNotEmpty
        ? widget.displayName
        : widget.username;
    return UserAvatar(
      key: const ValueKey('nav-profile-avatar'),
      name: name.isEmpty ? '?' : name,
      username: widget.username.isNotEmpty ? widget.username : name,
      imageUrl: widget.avatarUrl,
      size: onBall ? 40 : 26,
      circular: true,
      showShadow: false,
      fetchProfileImage: widget.username.isNotEmpty,
    );
  }
}

/// One moment of the 560 ms move. Positions along the bar are in tab slots.
class _WaveFrame {
  const _WaveFrame({
    required this.slot,
    required this.depth,
    required this.stretch,
    required this.rise,
    required this.sink,
    required this.landed,
    required this.draw,
  });

  factory _WaveFrame.at(double ms, double from, int to) {
    final travel = _unit((ms - 40) / 300);
    final settle = _unit((ms - 360) / 200);
    final sink = _unit(ms / 90);
    final distance = to - from;
    final wave = math.sin(math.pi * travel);
    return _WaveFrame(
      slot: from + distance * glide(ms),
      depth: 1 - .28 * wave + .1 * math.sin(math.pi * settle),
      stretch: wave * 26 * (distance / 2).clamp(-1.0, 1.0),
      rise: ms < 230 ? 1 - sink * sink : _overshoot(_unit((ms - 230) / 200)),
      sink: sink,
      landed: ms >= 160,
      draw: _unit((ms - 330) / 230),
    );
  }

  static double glide(double ms) =>
      Curves.easeInOutCubic.transform(_unit((ms - 40) / 300));

  static double _overshoot(double t) =>
      1 + 2.2 * math.pow(t - 1, 3) + 1.2 * math.pow(t - 1, 2);

  final double slot;
  final double depth;

  /// How far the trailing side of the dip lags; positive when moving right.
  final double stretch;

  /// 1 = ball afloat, 0 = hidden behind the bar.
  final double rise;
  final double sink;

  /// The ball already carries the new tab's icon.
  final bool landed;
  final double draw;

  double get ballY => _edgeY + 8 + 52 * (1 - rise);
}

class _WavePainter extends CustomPainter {
  const _WavePainter({
    required this.x,
    required this.depth,
    required this.stretch,
    required this.bleed,
    required this.surface,
    required this.line,
    required this.accent,
    required this.violet,
  });

  final double x;
  final double depth;
  final double stretch;
  final EdgeInsets bleed;
  final Color surface;
  final Color line;
  final Color accent;
  final Color violet;

  @override
  void paint(Canvas canvas, Size size) {
    final l = math.max(0.0, stretch);
    final r = math.max(0.0, -stretch);
    final start = math.min(-bleed.left, x - 52 - l);
    final end = math.max(size.width + bleed.right, x + 52 + r);
    final bottom = size.height + bleed.bottom;
    double y(double value) => _edgeY + value * depth;
    final edge = Path()
      ..moveTo(start, _edgeY)
      ..lineTo(x - 52 - l, _edgeY)
      ..cubicTo(
        x - 36 - l,
        _edgeY,
        x - 33 - l * .4,
        y(3),
        x - 31.5 - l * .3,
        y(12),
      )
      ..cubicTo(x - 28 - l * .1, y(30), x - 15, y(40), x, y(40))
      ..cubicTo(x + 15, y(40), x + 28 + r * .1, y(30), x + 31.5 + r * .3, y(12))
      ..cubicTo(x + 33 + r * .4, y(3), x + 36 + r, _edgeY, x + 52 + r, _edgeY)
      ..lineTo(end, _edgeY);
    canvas.drawPath(
      Path.from(edge)
        ..lineTo(end, bottom)
        ..lineTo(start, bottom)
        ..close(),
      Paint()..color = surface,
    );
    canvas.drawPath(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..shader = LinearGradient(
          colors: [line, accent, violet, line],
          stops: const [0, 38 / 140, 102 / 140, 1],
        ).createShader(Rect.fromLTRB(x - 70, 0, x + 70, size.height)),
    );
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      x != old.x ||
      depth != old.depth ||
      stretch != old.stretch ||
      bleed != old.bleed ||
      surface != old.surface ||
      line != old.line ||
      accent != old.accent ||
      violet != old.violet;
}

/// Reveals the shared Lucide glyph clockwise so it looks drawn by hand.
class _DrawInClipper extends CustomClipper<Path> {
  const _DrawInClipper(this.progress);

  final double progress;

  @override
  Path getClip(Size size) {
    final bounds = Offset.zero & size;
    if (progress >= 1) return Path()..addRect(bounds.inflate(2));
    return Path()
      ..moveTo(bounds.center.dx, bounds.center.dy)
      ..arcTo(
        Rect.fromCircle(center: bounds.center, radius: size.longestSide),
        -math.pi / 2,
        math.pi * 2 * progress,
        false,
      )
      ..close();
  }

  @override
  bool shouldReclip(_DrawInClipper old) => progress != old.progress;
}

class _NavButton extends StatefulWidget {
  const _NavButton({
    super.key,
    required this.onTap,
    required this.reducedMotion,
    required this.child,
  });
  final VoidCallback onTap;
  final bool reducedMotion;
  final Widget child;

  @override
  State<_NavButton> createState() => _NavButtonState();
}

class _NavButtonState extends State<_NavButton> {
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: widget.onTap,
    onHighlightChanged: (pressed) => setState(() => _pressed = pressed),
    onFocusChange: (focused) => setState(() => _focused = focused),
    overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    splashFactory: NoSplash.splashFactory,
    child: AnimatedScale(
      scale: _pressed && !widget.reducedMotion ? .97 : 1,
      duration: widget.reducedMotion
          ? Duration.zero
          : const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(23),
          border:
              _focused &&
                  FocusManager.instance.highlightMode ==
                      FocusHighlightMode.traditional
              ? Border.all(color: const Color(0xFF4F46E5), width: 2)
              : null,
        ),
        child: widget.child,
      ),
    ),
  );
}
