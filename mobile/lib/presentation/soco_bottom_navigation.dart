import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../core/theme/soco_dark_theme.dart';
import '../localization.dart';
import '../theme.dart';
import '../widgets.dart';
import 'mobile_shell_state.dart';
import 'package:soco/core/widgets/soco_nav_icons.dart';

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

  /// IA-001: Chat, Danh bạ, Khám phá, Bảng tin, Cá nhân, in this order.
  /// The market is reached inside Khám phá, so it highlights that tab.
  static const _destinations =
      <({SocoTab tab, String label, SocoIconType icon})>[
        (tab: SocoTab.chat, label: 'nav.chat', icon: SocoIconType.chat),
        (
          tab: SocoTab.contacts,
          label: 'nav.contactsTab',
          icon: SocoIconType.contacts,
        ),
        (
          tab: SocoTab.discover,
          label: 'nav.exploreTab',
          icon: SocoIconType.discover,
        ),
        (tab: SocoTab.feed, label: 'nav.feed', icon: SocoIconType.feed),
        (
          tab: SocoTab.profile,
          label: 'nav.profile',
          icon: SocoIconType.profile,
        ),
      ];

  SocoTab get _current =>
      selected == SocoTab.market ? SocoTab.discover : selected;

  int get _currentIndex =>
      _destinations.indexWhere((item) => item.tab == _current);

  String? _unreadSemanticsValue(BuildContext context, SocoTab tab) {
    if (tab != SocoTab.chat || unreadTotal <= 0) return null;
    final key = unreadTotal == 1 ? 'nav.unreadOne' : 'nav.unreadCount';
    return tr(context, key).replaceAll('{count}', '$unreadTotal');
  }

  @override
  Widget build(BuildContext context) {
    if (compact) return _buildFloatingBar(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final activeColor = dark ? SocoDarkColors.accentText : socoBlue;
    final index = _currentIndex;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Container(
      key: const ValueKey('bottom-navigation'),
      height: compact ? 69 : 74,
      decoration: BoxDecoration(
        color: dark ? SocoDarkColors.surface : const Color(0xFFFEFEFF),
        border: Border(
          top: BorderSide(color: dark ? SocoDarkColors.line : socoLine),
        ),
        boxShadow: const [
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
                          color: dark
                              ? SocoDarkColors.surfaceSoft
                              : const Color(0xFFE7EEFF),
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
                        selected: _current == item.tab,
                        label: tr(context, item.label),
                        value: _unreadSemanticsValue(context, item.tab),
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
                                        color: _current == item.tab
                                            ? activeColor
                                            : dark
                                            ? SocoDarkColors.navMuted
                                            : const Color(0xFF8893A9),
                                        size: 25,
                                      ),
                                      child: item.tab == SocoTab.profile
                                          ? _profileAvatar(
                                              selected: _current == item.tab,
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
                                          child: ExcludeSemantics(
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
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 3),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                child: ExcludeSemantics(
                                  child: Text(
                                    tr(context, item.label),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: compact ? 10 : 11,
                                      height: 1.1,
                                      color: _current == item.tab
                                          ? activeColor
                                          : dark
                                          ? SocoDarkColors.navMuted
                                          : socoMuted,
                                      fontWeight: _current == item.tab
                                          ? FontWeight.w800
                                          : FontWeight.w600,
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
            ],
          ),
        ),
      ),
    );
  }

  /// FigCraft BN-L1/L2: keep the outer slot for the scroll animation; the
  /// 64px glass dock and its selection fill the available five tab slots.
  Widget _buildFloatingBar(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final index = _currentIndex;
    final tint = dark
        ? (highContrast ? const Color(0xFF0F172A) : SocoDarkColors.navSurface)
        : (highContrast ? Colors.white : const Color(0xccffffff));
    final inactive = dark ? SocoDarkColors.navMuted : const Color(0xff3f4e6e);
    final selection = dark && highContrast
        ? const [SocoDarkColors.primary, SocoDarkColors.primary]
        : dark
        ? const [Color(0xFF1D4ED8), SocoDarkColors.primary, Color(0xFF4338CA)]
        : const [Color(0xFF2563EB), Color(0xFF4267FD), Color(0xFF6366F1)];

    return SizedBox(
      key: const ValueKey('bottom-navigation'),
      height: 74,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 358),
          child: SizedBox(
            height: 64,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (!highContrast)
                    BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                      child: const SizedBox.expand(),
                    ),
                  DecoratedBox(
                    key: const ValueKey('nav-capsule'),
                    decoration: BoxDecoration(
                      color: tint,
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(
                        color: dark
                            ? (highContrast
                                  ? SocoDarkColors.navMuted
                                  : SocoDarkColors.line)
                            : (highContrast ? socoLine : Colors.white70),
                        width: highContrast ? 1.5 : 1,
                      ),
                    ),
                  ),
                  if (!highContrast)
                    Positioned(
                      top: 1,
                      left: 24,
                      right: 24,
                      height: 1.5,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                const Color(0x00FFFFFF),
                                dark ? Colors.white24 : Colors.white,
                                const Color(0x00FFFFFF),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(5),
                    child: Stack(
                      children: [
                        if (index >= 0)
                          TweenAnimationBuilder<double>(
                            tween: Tween(end: -1 + index * .5),
                            duration: reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 240),
                            curve: Curves.easeInOutCubic,
                            builder: (_, position, child) => Align(
                              alignment: Alignment(position, 0),
                              child: child,
                            ),
                            child: FractionallySizedBox(
                              widthFactor: 1 / 5,
                              child: DecoratedBox(
                                key: const ValueKey('nav-selection-indicator'),
                                decoration: BoxDecoration(
                                  borderRadius: const BorderRadius.all(
                                    Radius.circular(27),
                                  ),
                                  gradient: LinearGradient(colors: selection),
                                ),
                                child: const SizedBox(height: 54),
                              ),
                            ),
                          ),
                        Row(
                          children: [
                            for (final item in _destinations)
                              Expanded(
                                child: Semantics(
                                  button: true,
                                  selected: _current == item.tab,
                                  label: tr(context, item.label),
                                  value: _unreadSemanticsValue(
                                    context,
                                    item.tab,
                                  ),
                                  child: _DockButton(
                                    key: ValueKey('nav-${item.tab.name}'),
                                    onTap: () => onSelected(item.tab),
                                    reducedMotion: reduceMotion,
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        _navGlyph(
                                          item.tab,
                                          active: _current == item.tab,
                                          inactive: inactive,
                                        ),
                                        const SizedBox(height: 2),
                                        Flexible(
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 2,
                                            ),
                                            child: ExcludeSemantics(
                                              child: Text(
                                                tr(context, item.label),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: _current == item.tab
                                                      ? Colors.white
                                                      : inactive,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w600,
                                                ),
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
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _navGlyph(
    SocoTab tab, {
    required bool active,
    required Color inactive,
  }) {
    if (tab == SocoTab.profile) return _navAvatar(active: active);
    final icon = SocoNavIcon(
      tab: tab,
      size: 23,
      color: active ? Colors.white : inactive,
      filled: active,
    );
    if (tab != SocoTab.chat || unreadTotal <= 0) return icon;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        icon,
        Positioned(
          left: 16,
          top: -4,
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
            child: ExcludeSemantics(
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
        ),
      ],
    );
  }

  /// The account tab shows the user's own avatar, like other social apps.
  Widget _navAvatar({required bool active}) {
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
        key: const ValueKey('nav-profile-avatar'),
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
