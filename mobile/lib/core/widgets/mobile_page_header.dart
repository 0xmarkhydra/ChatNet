import 'package:flutter/material.dart';

import '../../theme.dart';
import '../../widgets.dart';
import '../theme/soco_dark_theme.dart';
import '../theme/soco_tokens.dart';

/// The inbox toolbar shared by the compact primary destinations.
class MobilePageHeader extends StatelessWidget {
  const MobilePageHeader({
    super.key,
    required this.title,
    required this.actions,
    this.leading,
    this.search,
    this.banner,
    this.expandedSearch,
    this.inset = true,
  });

  static const height = SocoTokens.touch + 2 * SocoTokens.space2;
  static const withSearch = height + SocoTokens.space2 + SocoTokens.touch;

  final String title;
  final List<Widget> actions;
  final Widget? leading;
  final Widget? banner;
  final Widget? search;
  final Widget? expandedSearch;
  final bool inset;

  static ButtonStyle actionStyle(BuildContext context, {bool primary = false}) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IconButton.styleFrom(
      fixedSize: const Size.square(SocoTokens.touch),
      minimumSize: const Size.square(SocoTokens.touch),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      padding: EdgeInsets.zero,
      iconSize: SocoTokens.iconMd,
      shape: const CircleBorder(),
      side: primary
          ? null
          : BorderSide(color: dark ? SocoDarkColors.line : socoLine),
      foregroundColor: primary
          ? Colors.white
          : dark
          ? SocoDarkColors.accentText
          : socoBlue,
      backgroundColor: primary
          ? socoBlue
          : dark
          ? SocoDarkColors.surface
          : Colors.white,
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      key: const ValueKey('web-appbar'),
      color: dark ? SocoDarkColors.canvas : socoCanvas,
      padding: inset
          ? const EdgeInsets.symmetric(
              horizontal: SocoTokens.space4,
              vertical: SocoTokens.space2,
            )
          : EdgeInsets.zero,
      child: expandedSearch != null
          ? SizedBox(height: SocoTokens.touch, child: expandedSearch)
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: SocoTokens.touch,
                  child: IconButtonTheme(
                    data: IconButtonThemeData(style: actionStyle(context)),
                    child: Row(
                      children: [
                        leading ?? const SocoLogo(size: 32),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: SocoTokens.display,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -.4,
                              color: dark ? SocoDarkColors.ink : socoNavy,
                            ),
                          ),
                        ),
                        for (final (index, action) in actions.indexed) ...[
                          if (index > 0)
                            const SizedBox(width: SocoTokens.space2),
                          action,
                        ],
                      ],
                    ),
                  ),
                ),
                if (banner != null) ...[
                  const SizedBox(height: SocoTokens.space2),
                  banner!,
                ],
                if (search != null) ...[
                  const SizedBox(height: SocoTokens.space2),
                  SizedBox(height: SocoTokens.touch, child: search),
                ],
              ],
            ),
    );
  }
}

class MobileHeaderSearchPrompt extends StatelessWidget {
  const MobileHeaderSearchPrompt({
    super.key,
    required this.label,
    required this.onTap,
  });
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    const radius = BorderRadius.all(Radius.circular(SocoTokens.radiusXl));
    return InkWell(
      borderRadius: radius,
      onTap: onTap,
      child: Container(
        height: SocoTokens.touch,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: dark ? SocoDarkColors.surface : Colors.white,
          borderRadius: radius,
          border: Border.all(color: dark ? SocoDarkColors.line : socoLine),
        ),
        child: Row(
          children: [
            const SocoIcon(SocoIconType.search, size: 19),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: SocoTokens.body,
                  color: dark ? SocoDarkColors.muted : const Color(0xFF64748B),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
