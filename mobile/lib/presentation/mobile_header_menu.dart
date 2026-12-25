import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/soco_dark_theme.dart';
import '../core/theme/soco_tokens.dart';
import '../core/widgets/app_icon.dart';
import '../theme.dart';
import '../core/theme/sovo_hues.dart';

/// Shared mobile header menu: the same trigger and popover in every chat view.
class MobileHeaderMenu extends StatelessWidget {
  const MobileHeaderMenu({
    super.key,
    required this.tooltip,
    required this.title,
    required this.items,
    required this.onSelected,
    this.child,
    this.color,
  });

  final String tooltip;
  final String title;
  final List<MobileHeaderMenuItem> items;
  final ValueChanged<String> onSelected;
  final Widget? child;

  /// Trigger colour on a scene; the accent colour elsewhere.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = dark ? SocoDarkColors.accentText : socoBlue;
    final hover = dark ? SocoDarkColors.surfaceSoft : socoSoftBlue;
    final surface = dark ? SocoDarkColors.surface : Colors.white;
    final borderColor = dark ? SocoDarkColors.line : const Color(0xFFDCE5F4);
    final titleColor = dark ? SocoDarkColors.muted : const Color(0xFF70819A);
    final iconColor = dark
        ? SocoDarkColors.accentText
        : const Color(0xFF3971DC);
    final itemTextColor = dark ? SocoDarkColors.ink : const Color(0xFF263B55);
    return SizedBox.square(
      dimension: SocoTokens.touch,
      child: PopupMenuButton<String>(
        tooltip: tooltip,
        position: PopupMenuPosition.under,
        offset: const Offset(0, 6),
        padding: EdgeInsets.zero,
        iconSize: 24,
        icon: child == null
            ? AppIcon(LucideIcons.menu, color: color ?? accent, size: 22)
            : null,
        style: IconButton.styleFrom(
          foregroundColor: accent,
          backgroundColor: Colors.transparent,
          hoverColor: hover,
          minimumSize: const Size.square(SocoTokens.touch),
          maximumSize: const Size.square(SocoTokens.touch),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
          ),
        ),
        constraints: BoxConstraints.tightFor(
          width: math.min(
            292.0,
            math.max(0.0, MediaQuery.sizeOf(context).width - 24),
          ),
        ),
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shadowColor: dark ? SovoHues.blackA66 : SovoHues.shadowMenuA33,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(15),
          side: BorderSide(color: borderColor),
        ),
        menuPadding: const EdgeInsets.all(SocoTokens.space2),
        onSelected: onSelected,
        itemBuilder: (_) => [
          PopupMenuItem<String>(
            enabled: false,
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              title,
              style: TextStyle(
                fontSize: SocoTokens.caption,
                fontWeight: FontWeight.w700,
                color: titleColor,
              ),
            ),
          ),
          for (final item in items)
            PopupMenuItem<String>(
              key: item.key,
              value: item.value,
              height: SocoTokens.touch,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  Icon(item.icon, size: 18, color: iconColor),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      item.label,
                      style: TextStyle(
                        fontSize: SocoTokens.label,
                        fontWeight: FontWeight.w500,
                        color: itemTextColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
        child: child,
      ),
    );
  }
}

class MobileHeaderMenuItem {
  const MobileHeaderMenuItem(this.value, this.label, this.icon, {this.key});

  final String value;
  final String label;
  final IconData icon;
  final Key? key;
}
