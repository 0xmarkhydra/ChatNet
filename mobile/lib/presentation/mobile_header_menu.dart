import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/soco_tokens.dart';
import '../theme.dart';
import '../core/widgets/mobile_page_header.dart';

/// Shared mobile header menu: the same trigger and popover in every chat view.
class MobileHeaderMenu extends StatelessWidget {
  const MobileHeaderMenu({
    super.key,
    required this.tooltip,
    required this.title,
    required this.items,
    required this.onSelected,
    this.child,
    this.triggerIcon,
  });

  final String tooltip;
  final String title;
  final List<MobileHeaderMenuItem> items;
  final ValueChanged<String> onSelected;
  final Widget? child;
  final Widget? triggerIcon;

  @override
  Widget build(BuildContext context) {
    final c = context.sovo;
    return SizedBox.square(
      dimension: SocoTokens.touch,
      child: PopupMenuButton<String>(
        tooltip: tooltip,
        position: PopupMenuPosition.under,
        offset: const Offset(0, 6),
        padding: EdgeInsets.zero,
        iconSize: 24,
        icon: child == null
            ? triggerIcon ?? Icon(Icons.menu_rounded, color: c.text, size: 24)
            : null,
        style: triggerIcon != null
            ? MobilePageHeader.actionStyle
            : IconButton.styleFrom(
                foregroundColor: c.text,
                backgroundColor: Colors.transparent,
                hoverColor: c.surface2,
                minimumSize: const Size.square(SocoTokens.touch),
                maximumSize: const Size.square(SocoTokens.touch),
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: const CircleBorder(),
              ),
        constraints: BoxConstraints.tightFor(
          width: math.min(
            292.0,
            math.max(0.0, MediaQuery.sizeOf(context).width - 24),
          ),
        ),
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: c.isDark ? 0 : 8,
        shadowColor: const Color(0x332B3152),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
          side: BorderSide(color: c.line),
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
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: c.text2,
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
                  Icon(item.icon, size: SocoTokens.iconMd, color: c.accent),
                  const SizedBox(width: SocoTokens.space3),
                  Expanded(
                    child: Text(
                      item.label,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: c.text,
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
