import 'package:flutter/material.dart';

import '../../localization.dart';
import '../theme/soco_tokens.dart';
import 'app_icon.dart';
import 'sky_scene.dart';

/// Scene behind a 52 px bar with a wave edge. The wave is cut out, so it also
/// works above a chat wallpaper. Paints upwards behind the status bar.
class SkyBar extends StatelessWidget {
  const SkyBar({
    super.key,
    required this.child,
    this.scene = SkyScene.chat,
    this.barHeight = height,
    this.image,
  });

  /// Same as the title row of the main tabs, so nothing jumps between them.
  static const height = SocoTokens.touch + 2 * SocoTokens.space1;
  static const wave = 24.0;

  final Widget child;
  final SkyScene scene;
  final double barHeight;
  final Widget? image;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned.fill(
        top: -skyTopInset(context),
        child: ClipPath(
          clipper: const SkyWaveClipper(wave),
          child: SkyBackdrop(scene: scene, image: image, waveHeight: 0),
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
    this.backTooltip,
    this.onBack,
    this.body,
    this.bodyHeight = 0,
    this.image,
  });

  final String title;
  final String subtitle;
  final List<Widget> actions;
  final SkyScene scene;
  final Key? backKey;
  final String? backTooltip;
  final VoidCallback? onBack;

  /// Headline on the scene, below the title row.
  final Widget? body;
  final double bodyHeight;

  /// Replaces the scene photo, for example with a cover.
  final Widget? image;

  @override
  Size get preferredSize =>
      Size.fromHeight(SkyBar.height + SkyBar.wave + bodyHeight);

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: SkyBar(
      scene: scene,
      image: image,
      barHeight: SkyBar.height + bodyHeight,
      child: Column(
        children: [
          SizedBox(height: SkyBar.height, child: _bar(context)),
          if (body != null)
            Container(
              height: bodyHeight,
              padding: const EdgeInsets.symmetric(
                horizontal: SocoTokens.space4,
              ),
              alignment: AlignmentDirectional.topStart,
              child: body,
            ),
        ],
      ),
    ),
  );

  Widget _bar(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space1),
    child: Row(
      children: [
        IconButton(
          key: backKey,
          tooltip: backTooltip ?? tr(context, 'common.back'),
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
  );
}

/// Large headline with a supporting line and chips for [SkyAppBar.body].
class SkyHeadline extends StatelessWidget {
  const SkyHeadline({
    super.key,
    required this.title,
    this.caption = '',
    this.pills = const [],
  });

  final String title;
  final String caption;
  final List<(IconData, String)> pills;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: SkyColors.ink,
          fontSize: 28,
          height: 1.25,
          fontWeight: FontWeight.w700,
        ),
      ),
      if (caption.isNotEmpty)
        Text(
          caption,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: SkyColors.inkSoft,
            fontSize: SocoTokens.label,
            height: 1.4,
          ),
        ),
      if (pills.isNotEmpty) ...[
        const SizedBox(height: SocoTokens.space2),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (icon, label) in pills)
                Container(
                  margin: const EdgeInsetsDirectional.only(
                    end: SocoTokens.space2,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: SkyColors.glassStrong,
                    borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
                  ),
                  child: Row(
                    children: [
                      AppIcon(icon, size: 14, color: SkyColors.ink),
                      const SizedBox(width: 5),
                      Text(
                        label,
                        style: const TextStyle(
                          color: SkyColors.ink,
                          fontSize: SocoTokens.caption,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    ],
  );
}
