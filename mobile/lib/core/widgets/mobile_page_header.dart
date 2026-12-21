import 'package:flutter/material.dart';

import '../theme/soco_tokens.dart';
import '../../theme.dart';

/// Primary mobile toolbar: page title on the screen background, round 44px
/// actions on the right. Search shortcuts and filters live below this row.
class MobilePageHeader extends StatelessWidget {
  const MobilePageHeader({
    super.key,
    required this.title,
    required this.actions,
    this.leading,
    this.search,
  });

  /// Neutral round action. Colours come from the theme's [IconButtonTheme]
  /// (text on surface2), so they follow light and dark mode.
  static final actionStyle = IconButton.styleFrom(
    shape: const CircleBorder(),
    minimumSize: const Size.square(SocoTokens.touch),
    maximumSize: const Size.square(SocoTokens.touch),
    visualDensity: VisualDensity.standard,
    padding: EdgeInsets.zero,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    iconSize: SocoTokens.iconMd,
  );

  /// The one primary action a screen may have (e.g. compose).
  static ButtonStyle primaryActionStyle(BuildContext context) =>
      actionStyle.merge(
        IconButton.styleFrom(
          foregroundColor: Colors.white,
          backgroundColor: context.sovo.primary,
        ),
      );

  final String title;
  final List<Widget> actions;
  final Widget? leading;
  final Widget? search;

  @override
  Widget build(BuildContext context) {
    final c = context.sovo;
    return Container(
      key: const ValueKey('web-appbar'),
      height: mobileToolbarHeight,
      color: c.bg,
      padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space4),
      child:
          search ??
          Row(
            children: [
              if (leading != null) ...[
                leading!,
                const SizedBox(width: SocoTokens.space3),
              ],
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              for (final (index, action) in actions.indexed) ...[
                if (index > 0) const SizedBox(width: SocoTokens.space2),
                action,
              ],
            ],
          ),
    );
  }
}
