import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../presentation/mobile_shell_state.dart';

/// Lucide glyphs used by the floating liquid navigation: outline when idle
/// and a tinted fill for the active destination (DS-004).
class SocoNavIcon extends StatelessWidget {
  const SocoNavIcon({
    super.key,
    required this.tab,
    required this.color,
    this.size = 24,
    this.filled = false,
  });

  final SocoTab tab;
  final Color color;
  final double size;
  final bool filled;

  static const _paths = <SocoTab, String>{
    SocoTab.chat: '<path d="M7.9 20A9 9 0 1 0 4 16.1L2 22Z"/>',
    SocoTab.contacts:
        '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/>',
    SocoTab.feed:
        '<path d="M4 22h16a2 2 0 0 0 2-2V4a2 2 0 0 0-2-2H8a2 2 0 0 0-2 2v16a2 2 0 0 1-2 2Zm0 0a2 2 0 0 1-2-2v-9c0-1.1.9-2 2-2h2"/><path d="M18 14h-8"/><path d="M15 18h-5"/><path d="M10 6h8v4h-8V6Z"/>',
    SocoTab.discover:
        '<circle cx="12" cy="12" r="10"/><path d="m16.24 7.76-2.12 6.36-6.36 2.12 2.12-6.36 6.36-2.12z"/>',
    SocoTab.market:
        '<path d="M6 2 3 6v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V6l-3-4Z"/><path d="M3 6h18"/><path d="M16 10a4 4 0 0 1-8 0"/>',
    SocoTab.profile:
        '<path d="M19 21v-2a4 4 0 0 0-4-4H9a4 4 0 0 0-4 4v2"/><circle cx="12" cy="7" r="4"/>',
  };

  @override
  Widget build(BuildContext context) {
    final hex = (color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0');
    final svg =
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" '
        '${filled ? 'fill="#$hex" fill-opacity="0.28"' : 'fill="none"'} '
        'stroke="#$hex" stroke-width="1.8" stroke-linecap="round" '
        'stroke-linejoin="round">${_paths[tab] ?? _paths[SocoTab.profile]!}</svg>';
    return SvgPicture.string(svg, width: size, height: size);
  }
}
