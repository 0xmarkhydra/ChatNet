import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/soco_tokens.dart';

export 'package:lucide_icons_flutter/lucide_icons.dart' show LucideIcons;

/// Use the same Lucide names as the React client.
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.icon, {
    super.key,
    this.size = SocoTokens.iconMd,
    this.color,
    this.selected = false,
  });

  final IconData icon;
  final double size;
  final Color? color;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    // The Lucide font is outline-only. Retain filled glyphs for active
    // reactions/bookmarks until a shared filled asset is approved.
    final glyph = selected && icon == LucideIcons.heart
        ? Icons.favorite
        : selected && icon == LucideIcons.bookmark
        ? Icons.bookmark
        : icon;
    return Icon(glyph, size: size, color: color);
  }
}
