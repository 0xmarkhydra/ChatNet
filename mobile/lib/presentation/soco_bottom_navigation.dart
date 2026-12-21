import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../localization.dart';
import '../theme.dart';
import '../widgets.dart';
import 'mobile_shell_state.dart';
import '../core/widgets/soco_nav_icons.dart';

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
    final c = context.sovo;
    return Container(
      key: const ValueKey('bottom-navigation'),
      height: compact ? 69 : 74,
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.line)),
        boxShadow: [
          BoxShadow(
            color: c.isDark ? Colors.transparent : const Color(0x0B223E74),
            blurRadius: 12,
            offset: const Offset(0, -2),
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
                          color: c.primarySoft,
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
                                            ? c.accent
                                            : c.text2,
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
                                            color: c.badge,
                                            border: Border.all(
                                              color: c.surface,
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
                                    fontSize: 12,
                                    height: 1.1,
                                    color: selected == item.tab
                                        ? c.accent
                                        : c.text2,
                                    fontWeight: selected == item.tab
                                        ? FontWeight.w700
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

  /// Liquid glass: light blur keeps the page readable through the pane, a
  /// colour lift adds depth, and a slight magnification about the pane centre
  /// gives the lens-like refraction of the content under it.
  /// Lens follows the moving drop and swells while it travels, so the glass
  /// looks like liquid that bends around the indicator when the tab changes.
  static ImageFilter _glassFilter(double focus, double stretch) {
    final cx = focus;
    final cy = _capsuleTop + _capsuleHeight / 2;
    final lens = Matrix4.identity()
      ..translateByDouble(cx, cy, 0, 1)
      ..scaleByDouble(1.06 + .14 * stretch, 1.14 + .12 * stretch, 1, 1)
      ..translateByDouble(-cx, -cy, 0, 1);
    return ImageFilter.compose(
      outer: ImageFilter.matrix(lens.storage),
      inner: ImageFilter.compose(
        outer: const ColorFilter.matrix(<double>[
          1.3, -.15, -.15, 0, 0, //
          -.1, 1.25, -.15, 0, 0,
          -.1, -.15, 1.3, 0, 0,
          0, 0, 0, 1, 0,
        ]),
        inner: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
      ),
    );
  }

  static const double _capsuleTop = 14;
  static const double _capsuleHeight = 60;
  static const double _bubble = 48;
  static const Color _inactiveIcon = Color(0xFF3F4E6E);
  static const Color _inactiveIconDark = Color(0xFFC3CBDD);

  /// Same geometry in both modes; only the frame, icon and label colours
  /// follow the theme (frame #1C2438, icons #C3CBDD, selected label accent).
  static ({Color inactive, Color active, bool dark}) _navColors(
    BuildContext context,
  ) {
    final c = context.sovo;
    return (
      inactive: c.isDark ? _inactiveIconDark : _inactiveIcon,
      active: c.accent,
      dark: c.isDark,
    );
  }

  // Grow the label strip without moving the icon or the selection bubble.
  static double floatingHeight(BuildContext context) {
    final scaled = MediaQuery.textScalerOf(context).scale(12);
    return _capsuleTop + _capsuleHeight + (scaled - 12).clamp(0.0, 8.0);
  }

  // Leave space for the curved ends and distribute the rest across all tabs.
  static List<double> _centres(double width) {
    final margin = width * .135;
    final step = (width - 2 * margin) / (_destinations.length - 1);
    return [for (var i = 0; i < _destinations.length; i++) margin + step * i];
  }

  Widget _buildFloatingBar(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final colors = _navColors(context);
    final height = floatingHeight(context);
    final index = _destinations.indexWhere((item) => item.tab == selected);
    Duration ms(int value) =>
        reducedMotion ? Duration.zero : Duration(milliseconds: value);
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 358),
        child: SizedBox(
          key: const ValueKey('bottom-navigation'),
          height: height,
          child: RepaintBoundary(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final centres = _centres(constraints.maxWidth);
                final step = centres[1] - centres[0];
                final target = index < 0 ? -200.0 : centres[index];
                return TweenAnimationBuilder<double>(
                  tween: Tween(end: target),
                  duration: ms(620),
                  // Leading drop: quick start, small spring overshoot.
                  curve: const Cubic(.3, 1.3, .6, 1),
                  builder: (context, lead, _) => TweenAnimationBuilder<double>(
                    tween: Tween(end: target),
                    duration: ms(620),
                    // Trailing drop lags, stretching the water between them.
                    curve: const Interval(.12, 1, curve: Curves.easeInOutCubic),
                    builder: (context, tail, _) => Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: ClipPath(
                            clipper: _NavClipper(
                              lead: lead,
                              tail: tail,
                              show: index >= 0,
                            ),
                            child: BackdropFilter(
                              filter: _glassFilter(
                                lead,
                                ((lead - tail).abs() / 60).clamp(0.0, 1.0),
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: CustomPaint(
                            key: const ValueKey('nav-capsule'),
                            painter: _LiquidNavPainter(
                              lead: lead,
                              tail: tail,
                              show: index >= 0,
                              dark: colors.dark,
                            ),
                          ),
                        ),
                        for (var i = 0; i < _destinations.length; i++)
                          Positioned(
                            left: centres[i] - step / 2,
                            width: step,
                            top: _capsuleTop,
                            height: height - _capsuleTop,
                            child: Semantics(
                              button: true,
                              selected: i == index,
                              label: tr(context, _destinations[i].label),
                              child: _DockButton(
                                key: ValueKey(
                                  'nav-${_destinations[i].tab.name}',
                                ),
                                onTap: () => onSelected(_destinations[i].tab),
                                reducedMotion: reducedMotion,
                                child: Column(
                                  children: [
                                    SizedBox(
                                      height: 40,
                                      child: Center(
                                        child: AnimatedOpacity(
                                          opacity: i == index ? 0 : 1,
                                          duration: ms(220),
                                          child: _navGlyph(
                                            _destinations[i].tab,
                                            active: false,
                                            badge: i != index,
                                            keyed: i != index,
                                            colors: colors,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: _dockLabel(
                                        tr(context, _destinations[i].label),
                                        i == index,
                                        colors,
                                      ),
                                    ),
                                  ],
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
                                    colors: colors,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  // Keep the label below the moving drop. The button already announces it.
  // Label is 12px (was 11) to meet the type floor; it still fits the slot.
  Widget _dockLabel(
    String label,
    bool active,
    ({Color inactive, Color active, bool dark}) colors,
  ) => ExcludeSemantics(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(1, 1, 1, 3),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            fontSize: 12,
            height: 1.25,
            fontWeight: FontWeight.w600,
            color: active ? colors.active : colors.inactive,
          ),
        ),
      ),
    ),
  );

  Widget _navGlyph(
    SocoTab tab, {
    required bool active,
    required bool badge,
    required bool keyed,
    required ({Color inactive, Color active, bool dark}) colors,
  }) {
    if (tab == SocoTab.profile) {
      return _navAvatar(active: active, keyed: keyed, colors: colors);
    }
    final icon = SocoNavIcon(
      tab: tab,
      size: 23,
      color: active ? Colors.white : colors.inactive,
    );
    if (!badge || tab != SocoTab.chat || unreadTotal <= 0) return icon;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        icon,
        Positioned(
          left: active ? 18 : 16,
          top: active ? -12 : -9,
          child: Container(
            constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.dark
                  ? SovoColors.dark.badge
                  : SovoColors.light.badge,
              borderRadius: BorderRadius.circular(8),
              border: active
                  ? null
                  : Border.all(
                      color: colors.dark
                          ? SovoColors.dark.surface2
                          : Colors.white,
                      width: 1.5,
                    ),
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
  Widget _navAvatar({
    required bool active,
    required bool keyed,
    required ({Color inactive, Color active, bool dark}) colors,
  }) {
    final name = displayName.trim().isNotEmpty ? displayName : username;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: active ? Colors.white : colors.inactive.withValues(alpha: .4),
          width: active ? 2 : 1.5,
        ),
      ),
      child: UserAvatar(
        key: keyed ? const ValueKey('nav-profile-avatar') : null,
        name: name.isEmpty ? '?' : name,
        username: username.isNotEmpty ? username : name,
        imageUrl: avatarUrl,
        size: active ? 30 : 26,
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

/// Dark capsule with a U-shaped groove under the raised water drop. While
/// switching tabs the drop splits into a leading and a trailing blob joined
/// by a narrowing neck (metaball), and the groove stretches between them.
class _LiquidNavPainter extends CustomPainter {
  const _LiquidNavPainter({
    required this.lead,
    required this.tail,
    required this.show,
    this.dark = false,
  });

  final double lead;
  final double tail;
  final bool show;

  /// Dark mode paints the same frame in #1C2438 with softer glass highlights.
  final bool dark;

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
    final lo = math.min(lead, tail);
    final hi = math.max(lead, tail);
    final d = x < lo ? lo - x : (x > hi ? x - hi : 0.0);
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
      path.lineTo(xAt(i), size.height - cap(xAt(i)));
    }
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final path = this.path(size);
    // Dark glow hugging the frame, groove included, erased inside the glass
    // so the pane stays clear and the dent reads as pressed into the frame.
    canvas.saveLayer(
      Rect.fromLTWH(-40, -40, w + 80, size.height + 80),
      Paint(),
    );
    canvas.drawPath(
      path.shift(const Offset(0, 1)),
      Paint()
        ..color = const Color(0x700F172A)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawPath(path, Paint()..blendMode = BlendMode.clear);
    canvas.restore();
    final bounds = Rect.fromLTWH(0, _top, w, size.height - _top);
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0xF41C2438), Color(0xF01C2438)]
              : const [Color(0xF4FFFFFF), Color(0xF0FFFFFF)],
        ).createShader(bounds),
    );
    canvas.save();
    canvas.clipPath(path);
    // Refraction band: light gathers just inside the edge.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..color = dark ? const Color(0x14FFFFFF) : const Color(0x66FFFFFF)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    // Specular sheen over the upper half.
    canvas.drawRect(
      Rect.fromLTWH(0, _top, w, _height * .5),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0x0FFFFFFF), Color(0x00FFFFFF)]
              : const [Color(0x4DFFFFFF), Color(0x00FFFFFF)],
        ).createShader(Rect.fromLTWH(0, _top, w, _height * .5)),
    );
    if (show) {
      // Liquid highlight riding with the drop; brightens as the glass stretches.
      final pull = ((lead - tail).abs() / 60).clamp(0.0, 1.0);
      final centre = Offset(lead, _top + _height * .35);
      canvas.drawCircle(
        centre,
        52 + 18 * pull,
        Paint()
          ..shader =
              RadialGradient(
                colors: [
                  Color.fromRGBO(
                    255,
                    255,
                    255,
                    (dark ? .06 : .26) + (dark ? .08 : .26) * pull,
                  ),
                  const Color(0x00FFFFFF),
                ],
              ).createShader(
                Rect.fromCircle(center: centre, radius: 52 + 18 * pull),
              ),
      );
    }
    canvas.restore();
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0x40FFFFFF), Color(0x10FFFFFF), Color(0x26FFFFFF)]
              : const [Color(0xE6FFFFFF), Color(0x40FFFFFF), Color(0xB3FFFFFF)],
        ).createShader(bounds),
    );
    if (!show) return;

    final blob = _blob(_top - 10 + _radius);
    canvas.drawPath(
      blob.shift(const Offset(0, 6)),
      Paint()
        ..color = const Color(0x665A6CFF)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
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

  Path _blob(double cy) {
    final head = Path()
      ..addOval(Rect.fromCircle(center: Offset(lead, cy), radius: _radius));
    final dist = (lead - tail).abs();
    if (dist < 1) return head;
    final pull = (dist / 60).clamp(0.0, 1.0);
    final rt = _radius * (1 - .2 * pull);
    final neck = rt * (1 - .45 * pull);
    final a = tail;
    final b = lead;
    final m = (a + b) / 2;
    final l = b - a;
    // Horizontal tangents where the neck leaves each blob keep the join smooth.
    final bridge = Path()
      ..moveTo(a, cy - rt)
      ..cubicTo(a + l * .3, cy - rt, m - l * .2, cy - neck, m, cy - neck)
      ..cubicTo(
        m + l * .2,
        cy - neck,
        b - l * .3,
        cy - _radius,
        b,
        cy - _radius,
      )
      ..lineTo(b, cy + _radius)
      ..cubicTo(b - l * .3, cy + _radius, m + l * .2, cy + neck, m, cy + neck)
      ..cubicTo(m - l * .2, cy + neck, a + l * .3, cy + rt, a, cy + rt)
      ..close();
    final body = Path.combine(
      PathOperation.union,
      head,
      Path()..addOval(Rect.fromCircle(center: Offset(tail, cy), radius: rt)),
    );
    return Path.combine(PathOperation.union, body, bridge);
  }

  @override
  bool shouldRepaint(covariant _LiquidNavPainter old) =>
      old.lead != lead ||
      old.tail != tail ||
      old.show != show ||
      old.dark != dark;
}

class _NavClipper extends CustomClipper<Path> {
  const _NavClipper({
    required this.lead,
    required this.tail,
    required this.show,
  });

  final double lead;
  final double tail;
  final bool show;

  @override
  Path getClip(Size size) =>
      _LiquidNavPainter(lead: lead, tail: tail, show: show).path(size);

  @override
  bool shouldReclip(covariant _NavClipper old) =>
      old.lead != lead || old.tail != tail || old.show != show;
}
