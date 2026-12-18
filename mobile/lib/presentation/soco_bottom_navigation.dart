import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../localization.dart';
import '../theme.dart';
import '../widgets.dart';
import 'mobile_shell_state.dart';
import '../core/widgets/soco_nav_icons.dart';
import '../core/widgets/app_icon.dart';

/// Native six-tab icon-only PWA navigation. A single animated indicator glides between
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
          tab: SocoTab.travel,
          label: 'profile.travelJourney',
          icon: SocoIconType.discover,
        ),
        (
          tab: SocoTab.profile,
          label: 'nav.profile',
          icon: SocoIconType.profile,
        ),
      ];

  @override
  Widget build(BuildContext context) {
    if (compact) return _buildFloatingBar(context);
    final index = _destinations.indexWhere((item) => item.tab == selected);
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
              if (index >= 0)
                AnimatedAlign(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 520),
                  curve: Curves.easeOutBack,
                  alignment: Alignment(
                    -1 + 2 * index / (_destinations.length - 1),
                    0,
                  ),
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
                          // The PWA liquid pill wraps the entire tab.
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
                                          : item.tab == SocoTab.travel
                                          ? AppIcon(
                                              LucideIcons.mapPin,
                                              size: 25,
                                              color: selected == item.tab
                                                  ? socoBlue
                                                  : const Color(0xFF8893A9),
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

  static const double _capsuleTop = 14;
  static const double _capsuleHeight = 60;
  static const double _bubble = 48;
  static const Color _inactiveIcon = Color(0xFF3F4E6E);

  /// Equal-width targets keep all six destinations accessible.
  static List<double> _centres(double width) {
    final step = width / _destinations.length;
    return [for (var i = 0; i < _destinations.length; i++) step * (i + .5)];
  }

  Widget _buildFloatingBar(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final index = _destinations.indexWhere((item) => item.tab == selected);
    Duration ms(int value) =>
        reducedMotion ? Duration.zero : Duration(milliseconds: value);
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 358),
        child: SizedBox(
          key: const ValueKey('bottom-navigation'),
          height: 74,
          child: RepaintBoundary(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final centres = _centres(constraints.maxWidth);
                final step = centres[1] - centres[0];
                final target = index < 0 ? -200.0 : centres[index];
                return TweenAnimationBuilder<double>(
                  tween: Tween(end: target),
                  duration: ms(620),
                  curve: Curves.easeOutCubic,
                  builder: (context, lead, _) => Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: ClipPath(
                          clipper: _NavClipper(lead: lead, show: index >= 0),
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: CustomPaint(
                          key: const ValueKey('nav-capsule'),
                          painter: _LiquidNavPainter(
                            lead: lead,
                            show: index >= 0,
                          ),
                        ),
                      ),
                      for (var i = 0; i < _destinations.length; i++)
                        Positioned(
                          left: centres[i] - step / 2,
                          width: step,
                          top: _capsuleTop,
                          height: _capsuleHeight,
                          child: Semantics(
                            button: true,
                            selected: i == index,
                            label: tr(context, _destinations[i].label),
                            child: _DockButton(
                              key: ValueKey('nav-${_destinations[i].tab.name}'),
                              onTap: () => onSelected(_destinations[i].tab),
                              reducedMotion: reducedMotion,
                              child: Center(
                                child: AnimatedOpacity(
                                  opacity: i == index ? 0 : 1,
                                  duration: ms(220),
                                  child: _navGlyph(
                                    _destinations[i].tab,
                                    active: false,
                                    badge: i != index,
                                    keyed: i != index,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (index >= 0)
                        Positioned(
                          left: lead - _bubble / 2,
                          top: _capsuleTop - 10,
                          width: _bubble,
                          height: _bubble,
                          child: IgnorePointer(
                            child: SizedBox(
                              key: const ValueKey('nav-selection-indicator'),
                              child: Center(
                                child: _navGlyph(
                                  _destinations[index].tab,
                                  active: true,
                                  badge: true,
                                  keyed: true,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _navGlyph(
    SocoTab tab, {
    required bool active,
    required bool badge,
    required bool keyed,
  }) {
    if (tab == SocoTab.profile) return _navAvatar(active: active, keyed: keyed);
    final color = active ? Colors.white : _inactiveIcon;
    final icon = tab == SocoTab.travel
        ? AppIcon(LucideIcons.mapPin, size: 20, color: color)
        : SocoNavIcon(tab: tab, size: 20, color: color);
    if (!badge || tab != SocoTab.chat || unreadTotal <= 0) return icon;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        icon,
        Positioned(
          left: active ? 15 : 13,
          top: active ? -12 : -9,
          child: Container(
            constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFEE416A),
              borderRadius: BorderRadius.circular(8),
              border: active
                  ? null
                  : Border.all(color: Colors.white, width: 1.5),
            ),
            child: Text(
              unreadTotal > 99 ? '99+' : '$unreadTotal',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 9,
                height: 1,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The account tab shows the user's own avatar, like other social apps.
  Widget _navAvatar({required bool active, required bool keyed}) {
    final name = displayName.trim().isNotEmpty ? displayName : username;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: active ? Colors.white : const Color(0x663F4E6E),
          width: active ? 2 : 1.5,
        ),
      ),
      child: UserAvatar(
        key: keyed ? const ValueKey('nav-profile-avatar') : null,
        name: name.isEmpty ? '?' : name,
        username: username.isNotEmpty ? username : name,
        imageUrl: avatarUrl,
        size: active ? 26 : 22,
        circular: true,
        showShadow: false,
        fetchProfileImage: username.isNotEmpty,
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

/// Glass capsule with a concave groove around the active indicator.
class _LiquidNavPainter extends CustomPainter {
  const _LiquidNavPainter({required this.lead, required this.show});

  final double lead;
  final bool show;

  static const _top = SocoBottomNavigationBar._capsuleTop;
  static const _height = SocoBottomNavigationBar._capsuleHeight;
  static const _radius = SocoBottomNavigationBar._bubble / 2;

  // The groove bottom is an arc concentric with the drop (centre 14px below
  // the capsule top), so the gap around the drop stays even and round.
  static const _arcCentre = 14.0;
  static const _arcRadius = _radius + 7;
  static const _rim = 50.0;
  static final _arcEnd = _arcRadius * math.sin(50 * math.pi / 180);
  static final _arcEndY =
      _arcCentre + _arcRadius * math.cos(50 * math.pi / 180);
  static final _arcEndSlope = -math.tan(50 * math.pi / 180);
  static const _step = 1.0;
  static final _kernel = [
    for (var j = -6; j <= 6; j++) math.exp(-(j * j) / 18),
  ];

  double _groove(double x) {
    if (!show) return 0;
    final d = (x - lead).abs();
    if (d <= _arcEnd) {
      return _arcCentre + math.sqrt(_arcRadius * _arcRadius - d * d);
    }
    if (d >= _rim) return 0;
    // Hermite shoulder: leaves the arc with its slope, lands flat on the rim.
    final span = _rim - _arcEnd;
    final t = (d - _arcEnd) / span;
    final t2 = t * t;
    final t3 = t2 * t;
    return (2 * t3 - 3 * t2 + 1) * _arcEndY +
        (t3 - 2 * t2 + t) * _arcEndSlope * span;
  }

  Path path(Size size) {
    final w = size.width;
    const r = _height / 2;
    double cap(double x) {
      final e = x < r ? r - x : (x > w - r ? x - (w - r) : 0.0);
      return r - math.sqrt(math.max(0, r * r - e * e));
    }

    final n = (w / _step).ceil();
    double xAt(int i) => math.min(i * _step, w);
    final raw = [
      for (var i = 0; i <= n; i++) math.max(cap(xAt(i)), _groove(xAt(i))),
    ];
    final path = Path()..moveTo(0, _top + r);
    for (var i = 0; i <= n; i++) {
      final x = xAt(i);
      // A light blur rounds the crest where the groove meets an end cap;
      // it fades out at the very ends so the caps stay exact.
      final mix = ((math.min(x, w - x) - 4) / 8).clamp(0.0, 1.0);
      var y = raw[i];
      if (mix > 0) {
        var sum = 0.0;
        var weight = 0.0;
        for (var j = 0; j < _kernel.length; j++) {
          final k = i + j - 6;
          if (k < 0 || k > n) continue;
          sum += raw[k] * _kernel[j];
          weight += _kernel[j];
        }
        y += (sum / weight - y) * mix;
      }
      path.lineTo(x, _top + y);
    }
    for (var i = n; i >= 0; i--) {
      path.lineTo(xAt(i), _top + _height - cap(xAt(i)));
    }
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final path = this.path(size);
    final bounds = Rect.fromLTWH(0, _top, w, _height);
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xC0FFFFFF), Color(0xB8FFFFFF)],
        ).createShader(bounds),
    );
    canvas.save();
    canvas.clipPath(path);
    // Keep the glass sheen uniform; no moving edge glow.
    canvas.drawRect(
      Rect.fromLTWH(0, _top, w, _height * .5),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x18FFFFFF), Color(0x00FFFFFF)],
        ).createShader(Rect.fromLTWH(0, _top, w, _height * .5)),
    );
    canvas.restore();
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = socoMuted.withAlpha(85),
    );
    if (!show) return;

    final blob = Path()
      ..addOval(
        Rect.fromCircle(
          center: Offset(lead, _top - 10 + _radius),
          radius: _radius,
        ),
      );
    canvas.drawPath(
      blob,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF3F6FF7), Color(0xFF7B52EE)],
        ).createShader(blob.getBounds()),
    );
  }

  @override
  bool shouldRepaint(covariant _LiquidNavPainter old) =>
      old.lead != lead || old.show != show;
}

class _NavClipper extends CustomClipper<Path> {
  const _NavClipper({required this.lead, required this.show});

  final double lead;
  final bool show;

  @override
  Path getClip(Size size) =>
      _LiquidNavPainter(lead: lead, show: show).path(size);

  @override
  bool shouldReclip(covariant _NavClipper old) =>
      old.lead != lead || old.show != show;
}
