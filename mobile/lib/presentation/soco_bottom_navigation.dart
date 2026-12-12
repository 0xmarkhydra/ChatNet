import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../localization.dart';
import '../theme.dart';
import '../widgets.dart';
import 'mobile_shell_state.dart';
import 'soco_nav_icons.dart';

/// Native five-tab PWA navigation. A single animated indicator glides between
/// destinations; unchanged children retain their element identity and state.
class SocoBottomNavigationBar extends StatelessWidget {
  const SocoBottomNavigationBar({
    super.key,
    required this.selected,
    required this.onSelected,
    required this.unreadTotal,
    required this.compact,
    this.username = '',
    this.displayName = '',
    this.avatarUrl,
  });

  final SocoTab selected;
  final ValueChanged<SocoTab> onSelected;
  final int unreadTotal;
  final bool compact;
  final String username;
  final String displayName;
  final String? avatarUrl;

  static const _destinations =
      <({SocoTab tab, String label, SocoIconType icon})>[
        (tab: SocoTab.chat, label: 'nav.chat', icon: SocoIconType.chat),
        (
          tab: SocoTab.contacts,
          label: 'nav.contacts',
          icon: SocoIconType.contacts,
        ),
        (tab: SocoTab.feed, label: 'nav.feed', icon: SocoIconType.feed),
        (tab: SocoTab.market, label: 'nav.market', icon: SocoIconType.discover),
        (
          tab: SocoTab.profile,
          label: 'nav.profile',
          icon: SocoIconType.profile,
        ),
      ];

  @override
  Widget build(BuildContext context) {
    if (compact) return _buildFloatingBar(context);
    final index = selected.index;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Container(
      key: const ValueKey('bottom-navigation'),
      height: compact ? 69 : 74,
      decoration: const BoxDecoration(
        color: Color(0xFFFEFEFF),
        border: Border(top: BorderSide(color: socoLine)),
        boxShadow: [
          BoxShadow(
            color: Color(0x0B223E74),
            blurRadius: 12,
            offset: Offset(0, -2),
          ),
        ],
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: Stack(
            children: [
              AnimatedAlign(
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 520),
                curve: Curves.easeOutBack,
                alignment: Alignment(-1 + index * .5, 0),
                child: FractionallySizedBox(
                  widthFactor: 1 / _destinations.length,
                  child: Center(
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey('nav-pulse-$index'),
                      tween: Tween(begin: 0, end: 1),
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 520),
                      builder: (context, t, child) {
                        double x;
                        double y;
                        if (t <= .35) {
                          final p = t / .35;
                          x = 1 + .12 * p;
                          y = 1 - .08 * p;
                        } else if (t <= .65) {
                          final p = (t - .35) / .30;
                          x = 1.12 - .15 * p;
                          y = .92 + .12 * p;
                        } else if (t <= .85) {
                          final p = (t - .65) / .20;
                          x = .97 + .05 * p;
                          y = 1.04 - .05 * p;
                        } else {
                          final p = (t - .85) / .15;
                          x = 1.02 - .02 * p;
                          y = .99 + .01 * p;
                        }
                        return Transform.scale(
                          scaleX: reduceMotion ? 1 : x,
                          scaleY: reduceMotion ? 1 : y,
                          child: child,
                        );
                      },
                      child: Container(
                        key: const ValueKey('nav-selection-indicator'),
                        // The PWA liquid pill wraps the entire tab, including
                        // its icon and caption, rather than only the icon.
                        width: double.infinity,
                        height: compact ? 63 : 68,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE7EEFF),
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final item in _destinations)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: selected == item.tab,
                        label: tr(context, item.label),
                        child: InkWell(
                          key: ValueKey('nav-${item.tab.name}'),
                          onTap: () => onSelected(item.tab),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: compact ? 49 : 56,
                                height: 36,
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  alignment: Alignment.center,
                                  children: [
                                    IconTheme(
                                      data: IconThemeData(
                                        color: selected == item.tab
                                            ? socoBlue
                                            : const Color(0xFF8893A9),
                                        size: 25,
                                      ),
                                      child: item.tab == SocoTab.profile
                                          ? _profileAvatar(
                                              selected: selected == item.tab,
                                            )
                                          : SocoIcon(item.icon),
                                    ),
                                    if (item.tab == SocoTab.chat &&
                                        unreadTotal > 0)
                                      Positioned(
                                        right: -2,
                                        top: -3,
                                        child: Container(
                                          constraints: const BoxConstraints(
                                            minWidth: 18,
                                            minHeight: 18,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 3,
                                          ),
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFEA4759),
                                            border: Border.all(
                                              color: Colors.white,
                                              width: 2,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                          child: Text(
                                            unreadTotal > 99
                                                ? '99+'
                                                : '$unreadTotal',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 9,
                                              height: 1,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 3),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                child: Text(
                                  tr(context, item.label),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: compact ? 10 : 11,
                                    height: 1.1,
                                    color: selected == item.tab
                                        ? socoBlue
                                        : socoMuted,
                                    fontWeight: selected == item.tab
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Solid-water stretch: grows while the bubble is far from its slot.
  static const double _navInset = 42;

  static double _stretch(double distance) =>
      (distance.abs() * .32).clamp(0.0, 22.0).toDouble();

  Widget _buildFloatingBar(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final index = _destinations.indexWhere((item) => item.tab == selected);
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SizedBox(
          key: const ValueKey('bottom-navigation'),
          height: 74,
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 60,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    final cell = (width - 2 * _navInset) / _destinations.length;
                    final target = index < 0
                        ? -200.0
                        : _navInset + cell * index + cell / 2;
                    return TweenAnimationBuilder<double>(
                      tween: Tween(end: target),
                      duration: reducedMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 600),
                      curve: const Cubic(.22, 1, .36, 1),
                      builder: (context, cx, _) => CustomPaint(
                        key: const ValueKey('nav-capsule'),
                        painter: _NavCapsulePainter(
                          notchX: cx,
                          stretch: _stretch(target - cx),
                          toward: (target - cx).sign,
                        ),
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: _navInset),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final buttonWidth =
                        constraints.maxWidth / _destinations.length;
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(
                              end:
                                  buttonWidth * (index < 0 ? 0 : index) +
                                  buttonWidth / 2,
                            ),
                            duration: reducedMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 600),
                            curve: const Cubic(.22, 1, .36, 1),
                            builder: (context, cx, _) {
                              final target =
                                  buttonWidth * (index < 0 ? 0 : index) +
                                  buttonWidth / 2;
                              final stretch = _stretch(target - cx);
                              final toward = (target - cx).sign;
                              final width = 48 + stretch;
                              return Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Positioned(
                                    left: cx - 24 + toward * stretch / 2,
                                    top: 0,
                                    width: width,
                                    height: 48,
                                    child: Opacity(
                                      opacity: index < 0 ? 0 : 1,
                                      child: Container(
                                        key: const ValueKey(
                                          'nav-selection-indicator',
                                        ),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            24,
                                          ),
                                          gradient: const LinearGradient(
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                            colors: [
                                              Color(0xFF5B8DF5),
                                              Color(0xFF8B6CF0),
                                            ],
                                          ),
                                          boxShadow: const [
                                            BoxShadow(
                                              color: Color(0x595B6BFF),
                                              blurRadius: 24,
                                              offset: Offset(0, 8),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                        Positioned.fill(
                          child: Row(
                            children: [
                              for (final item in _destinations)
                                Expanded(
                                  child: Semantics(
                                    button: true,
                                    selected: selected == item.tab,
                                    label: tr(context, item.label),
                                    child: _DockButton(
                                      key: ValueKey('nav-${item.tab.name}'),
                                      onTap: () => onSelected(item.tab),
                                      reducedMotion: reducedMotion,
                                      child: Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          Positioned(
                                            left: 0,
                                            right: 0,
                                            top: selected == item.tab ? 0 : 26,
                                            height: selected == item.tab
                                                ? 48
                                                : 36,
                                            child: Center(
                                              child: AnimatedScale(
                                                scale: selected == item.tab
                                                    ? 1.04
                                                    : 1,
                                                duration: const Duration(
                                                  milliseconds: 260,
                                                ),
                                                curve: Curves.easeOutBack,
                                                child: SocoNavIcon(
                                                  tab: item.tab,
                                                  size: 24,
                                                  color: selected == item.tab
                                                      ? Colors.white
                                                      : const Color(0xFFB6C2D9),
                                                ),
                                              ),
                                            ),
                                          ),
                                          if (item.tab == SocoTab.chat &&
                                              unreadTotal > 0)
                                            Positioned(
                                              right:
                                                  buttonWidth / 2 -
                                                  (selected == item.tab
                                                      ? 29
                                                      : 21),
                                              top: selected == item.tab
                                                  ? -2
                                                  : 26,
                                              child: Container(
                                                constraints:
                                                    const BoxConstraints(
                                                      minWidth: 17,
                                                      minHeight: 17,
                                                    ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 4,
                                                    ),
                                                alignment: Alignment.center,
                                                decoration: BoxDecoration(
                                                  color: const Color(
                                                    0xFFEE416A,
                                                  ),
                                                  border: Border.all(
                                                    color: const Color(
                                                      0xFF0F172A,
                                                    ),
                                                    width: 1.5,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                ),
                                                child: Text(
                                                  unreadTotal > 99
                                                      ? '99+'
                                                      : '$unreadTotal',
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 9,
                                                    height: 1,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _profileAvatar({required bool selected}) {
    final name = displayName.trim().isNotEmpty ? displayName : username;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: selected
            ? const [
                BoxShadow(
                  color: Color(0xFF4338CA),
                  blurRadius: 0,
                  spreadRadius: 2,
                ),
              ]
            : const [],
      ),
      child: UserAvatar(
        key: const ValueKey('nav-profile-avatar'),
        name: name.isEmpty ? '?' : name,
        username: username.isNotEmpty ? username : name,
        imageUrl: avatarUrl,
        size: 26,
        circular: true,
        showShadow: false,
        fetchProfileImage: username.isNotEmpty,
      ),
    );
  }
}

class _DockButton extends StatefulWidget {
  const _DockButton({
    super.key,
    required this.onTap,
    required this.reducedMotion,
    required this.child,
  });
  final VoidCallback onTap;
  final bool reducedMotion;
  final Widget child;

  @override
  State<_DockButton> createState() => _DockButtonState();
}

class _DockButtonState extends State<_DockButton> {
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

/// Dark capsule with a smooth scoop under the raised active bubble.
class _NavCapsulePainter extends CustomPainter {
  const _NavCapsulePainter({
    required this.notchX,
    this.stretch = 0,
    this.toward = 0,
  });

  final double notchX;
  final double stretch;
  final double toward;

  @override
  void paint(Canvas canvas, Size size) {
    final capsule = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(size.height / 2),
        ),
      );
    final cx = notchX + toward * stretch / 2;
    // Broad bowl: horizontal tangents at both shoulders and at the bottom,
    // so the surface flows into the groove with no corners.
    const maxW = 68.0;
    const depth = 42.0;
    final half = math.max(stretch / 2, 14.0);
    // Same shoulder width on both sides so edge tabs stay symmetric.
    final room = math.min(
      cx - half - size.height * .5,
      size.width - size.height * .5 - cx - half,
    );
    final w = room.clamp(34.0, maxW).toDouble();
    final xl = cx - half - w;
    final xr = cx + half + w;
    final bl = cx - half;
    final br = cx + half;
    // Quintic smootherstep: zero slope and curvature at the rims and the
    // floor, so the bowl blends into the capsule with no visible edge.
    double ease(double t) => t * t * t * (t * (t * 6 - 15) + 10);
    const steps = 28;
    final scoop = Path()
      ..moveTo(xl, -8)
      ..lineTo(xl, 0);
    for (var k = 1; k <= steps; k++) {
      final t = k / steps;
      scoop.lineTo(xl + (bl - xl) * t, depth * ease(t));
    }
    scoop.lineTo(br, depth);
    for (var k = 1; k <= steps; k++) {
      final t = k / steps;
      scoop.lineTo(br + (xr - br) * t, depth * (1 - ease(t)));
    }
    scoop
      ..lineTo(xr, -8)
      ..close();
    final shape = Path.combine(PathOperation.difference, capsule, scoop);
    canvas.drawShadow(shape, const Color(0x400F172A), 10, true);
    canvas.drawPath(
      shape,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1C2846), Color(0xFF121B33)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x1AFFFFFF),
    );
  }

  @override
  bool shouldRepaint(covariant _NavCapsulePainter old) =>
      old.notchX != notchX || old.stretch != stretch;
}
