import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/sovo_tokens.dart';
import '../theme.dart';

/// Shared mobile header menu: the same trigger and popover in every chat view.
class MobileHeaderMenu extends StatelessWidget {
  const MobileHeaderMenu({
    super.key,
    required this.tooltip,
    required this.title,
    required this.items,
    required this.onSelected,
    this.child,
  });

  final String tooltip;
  final String title;
  final List<MobileHeaderMenuItem> items;
  final ValueChanged<String> onSelected;
  final Widget? child;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    // One touch target, like the other header actions.
    dimension: SovoSize.touch,
    child: PopupMenuButton<String>(
      tooltip: tooltip,
      position: PopupMenuPosition.under,
      offset: const Offset(0, 6),
      padding: EdgeInsets.zero,
      iconSize: 24,
      icon: child == null
          ? const Icon(Icons.menu_rounded, color: socoBlue, size: 24)
          : null,
      child: child,
      style: IconButton.styleFrom(
        foregroundColor: socoBlue,
        backgroundColor: Colors.transparent,
        hoverColor: socoSoftBlue,
        minimumSize: const Size.square(SovoSize.touch),
        maximumSize: const Size.square(SovoSize.touch),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      constraints: BoxConstraints.tightFor(
        width: math.min(
          292.0,
          math.max(0.0, MediaQuery.sizeOf(context).width - 24),
        ),
      ),
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: const Color(0x332B3152),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(15),
        side: const BorderSide(color: Color(0xFFDCE5F4)),
      ),
      menuPadding: const EdgeInsets.all(8),
      onSelected: onSelected,
      itemBuilder: (_) => [
        PopupMenuItem<String>(
          enabled: false,
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF70819A),
            ),
          ),
        ),
        for (final item in items)
          PopupMenuItem<String>(
            key: item.key,
            value: item.value,
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                Icon(item.icon, size: 18, color: const Color(0xFF3971DC)),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    item.label,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF263B55),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class MobileHeaderMenuItem {
  const MobileHeaderMenuItem(this.value, this.label, this.icon, {this.key});

  final String value;
  final String label;
  final IconData icon;
  final Key? key;
}
