import 'package:flutter/material.dart';

import '../theme/soco_tokens.dart';
import '../../theme.dart';
import '../../widgets.dart';

/// Primary mobile toolbar. Search shortcuts and filters live below this row.
class MobilePageHeader extends StatelessWidget {
  const MobilePageHeader({
    super.key,
    required this.title,
    required this.actions,
    this.leading,
    this.search,
  });

  static final actionStyle = IconButton.styleFrom(
    foregroundColor: socoBlue,
    backgroundColor: Colors.white,
    hoverColor: socoSoftBlue,
    shape: const CircleBorder(),
    side: const BorderSide(color: socoLine),
    minimumSize: const Size.square(SocoTokens.touch),
    maximumSize: const Size.square(SocoTokens.touch),
    visualDensity: VisualDensity.standard,
    padding: EdgeInsets.zero,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    iconSize: SocoTokens.iconMd,
  );

  final String title;
  final List<Widget> actions;
  final Widget? leading;
  final Widget? search;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('web-appbar'),
    height: mobileToolbarHeight,
    color: mobileHeaderSurface,
    padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space4),
    child:
        search ??
        Row(
          children: [
            leading ?? const SocoLogo(size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: SocoTokens.section,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.4,
                  color: socoNavy,
                ),
              ),
            ),
            for (final (index, action) in actions.indexed) ...[
              if (index > 0) const SizedBox(width: SocoTokens.space1),
              action,
            ],
          ],
        ),
  );
}
