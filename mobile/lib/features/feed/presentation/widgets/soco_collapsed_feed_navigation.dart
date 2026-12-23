import 'package:flutter/material.dart';

import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/localization.dart';
import 'package:soco/presentation/mobile_shell_state.dart';
import 'package:soco/core/widgets/soco_nav_icons.dart';

/// The compact Feed dock reveals the existing five tabs without navigation.
class SocoCollapsedFeedNavigation extends StatelessWidget {
  const SocoCollapsedFeedNavigation({super.key, required this.onExpand});

  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final expand = tr(context, 'nav.expand');
    return SizedBox(
      width: 190,
      child: Semantics(
        button: true,
        label: expand,
        child: Material(
          color: colors.surface,
          elevation: 2,
          shape: StadiumBorder(
            side: BorderSide(
              color: dark ? SocoDarkColors.line : colors.outline,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onExpand,
            child: ExcludeSemantics(
              child: Container(
                constraints: const BoxConstraints(minHeight: 56),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                alignment: Alignment.center,
                child: Row(
                  children: [
                    SocoNavIcon(
                      tab: SocoTab.feed,
                      size: 20,
                      color: dark ? SocoDarkColors.accentText : colors.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr(context, 'nav.feed'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                          Text(
                            expand,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall,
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
      ),
    );
  }
}

/// BN-03: the compact Feed pill takes over from the expanded dock, rather
/// than painting another surface on top of it while the dock is still visible.
class SocoFeedDockHandoff extends StatelessWidget {
  const SocoFeedDockHandoff({
    super.key,
    required this.collapsed,
    required this.travel,
    required this.pillBottom,
    required this.dock,
    required this.onExpand,
  });

  final bool collapsed;
  final double travel;
  final double pillBottom;
  final Widget dock;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final target = collapsed ? 1.0 : 0.0;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: target, end: target),
      duration: const Duration(milliseconds: 320),
      builder: (context, progress, _) {
        final outgoing = (progress * 2).clamp(0.0, 1.0).toDouble();
        final incoming = (progress * 2 - 1).clamp(0.0, 1.0).toDouble();
        final dockInteractive = !collapsed && outgoing < 1;
        final pillInteractive = collapsed && incoming > 0;
        return Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            IgnorePointer(
              ignoring: !dockInteractive,
              child: ExcludeSemantics(
                excluding: !dockInteractive,
                child: Transform.translate(
                  offset: Offset(
                    0,
                    Curves.easeInOutCubic.transform(outgoing) * travel,
                  ),
                  child: Opacity(
                    key: const ValueKey('feed-dock-expanded-opacity'),
                    opacity: 1 - outgoing,
                    child: dock,
                  ),
                ),
              ),
            ),
            if (incoming > 0)
              OverflowBox(
                alignment: Alignment.bottomCenter,
                minHeight: 0,
                maxHeight: double.infinity,
                child: Padding(
                  padding: EdgeInsets.only(bottom: pillBottom),
                  child: IgnorePointer(
                    ignoring: !pillInteractive,
                    child: ExcludeSemantics(
                      excluding: !pillInteractive,
                      child: Opacity(
                        key: const ValueKey('feed-dock-collapsed-opacity'),
                        opacity: incoming,
                        child: SocoCollapsedFeedNavigation(
                          key: const ValueKey('feed-collapsed-navigation'),
                          onExpand: onExpand,
                        ),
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
}
