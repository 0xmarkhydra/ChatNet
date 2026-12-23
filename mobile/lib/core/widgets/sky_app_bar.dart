import 'package:flutter/material.dart';

import '../../localization.dart';
import '../theme/soco_tokens.dart';
import 'app_icon.dart';
import 'sky_scene.dart';

/// Scene behind a 60 px bar with a wave edge. The wave is cut out, so it also
/// works above a chat wallpaper. Paints upwards behind the status bar.
class SkyBar extends StatelessWidget {
  const SkyBar({
    super.key,
    required this.child,
    this.scene = SkyScene.chat,
    this.barHeight = height,
  });

  static const height = 60.0;
  static const wave = 24.0;

  final Widget child;
  final SkyScene scene;
  final double barHeight;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned.fill(
        top: -skyTopInset(context),
        child: ClipPath(
          clipper: const SkyWaveClipper(wave),
          child: SkyBackdrop(scene: scene, waveHeight: 0),
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: wave),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: barHeight),
          child: IconButtonTheme(
            data: IconButtonThemeData(style: skyBarButtonStyle),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: child,
            ),
          ),
        ),
      ),
    ],
  );
}

/// Plain white 44 px icon button for a [SkyBar].
final skyBarButtonStyle = IconButton.styleFrom(
  fixedSize: const Size.square(SocoTokens.touch),
  minimumSize: const Size.square(SocoTokens.touch),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  visualDensity: VisualDensity.standard,
  padding: EdgeInsets.zero,
  iconSize: SocoTokens.iconLg,
  shape: const CircleBorder(),
  side: BorderSide.none,
  foregroundColor: SkyColors.ink,
  backgroundColor: Colors.transparent,
);

/// App bar of the sub-screens: back, title, optional subtitle and actions.
class SkyAppBar extends StatelessWidget implements PreferredSizeWidget {
  const SkyAppBar({
    super.key,
    required this.title,
    this.subtitle = '',
    this.actions = const [],
    this.scene = SkyScene.chat,
    this.backKey,
    this.onBack,
  });

  final String title;
  final String subtitle;
  final List<Widget> actions;
  final SkyScene scene;
  final Key? backKey;
  final VoidCallback? onBack;

  @override
  Size get preferredSize => const Size.fromHeight(SkyBar.height + SkyBar.wave);

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: SkyBar(
      scene: scene,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space1),
        child: Row(
          children: [
            IconButton(
              key: backKey,
              tooltip: tr(context, 'common.back'),
              onPressed: onBack ?? () => Navigator.of(context).maybePop(),
              icon: const AppIcon(LucideIcons.chevronLeft),
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SkyColors.ink,
                        fontSize: SocoTokens.section,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SkyColors.inkSoft,
                        fontSize: SocoTokens.caption,
                        height: 1.3,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                ],
              ),
            ),
            if (actions.isEmpty)
              const SizedBox(width: SocoTokens.space3)
            else
              ...actions,
          ],
        ),
      ),
    ),
  );
}
