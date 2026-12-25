import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme.dart';
import '../../widgets.dart';
import '../theme/soco_dark_theme.dart';
import '../theme/soco_tokens.dart';
import 'sky_scene.dart';

/// The toolbar shared by the compact primary destinations. With a [scene] it
/// becomes the travel header: photo, white title, glass actions and wave edge.
class MobilePageHeader extends StatelessWidget {
  const MobilePageHeader({
    super.key,
    required this.title,
    required this.actions,
    this.leading,
    this.search,
    this.expandedSearch,
    this.scene,
    this.sceneHeight = shortScene,
    this.waveHeight = 44,
    this.body,
    this.transparent = false,
  });

  static const height = SocoTokens.touch + 2 * SocoTokens.space2;
  static const withSearch = height + SocoTokens.space2 + SocoTokens.touch;

  /// Title row plus the wave edge.
  static const shortScene = 92.0;

  /// Search row below a scene.
  static const searchRow = SocoTokens.touch + SocoTokens.space3;

  /// Scene shared by Chat, Contacts, Explore and Feed, so that the search box
  /// below it stays at one place when the user switches tabs.
  static const tabScene = 238.0;

  /// Whether the screen has room for the full [tabScene].
  static bool fitsTabScene(BuildContext context) =>
      MediaQuery.sizeOf(context).height >= 560;

  final String title;
  final List<Widget> actions;
  final Widget? leading;
  final Widget? search;
  final Widget? expandedSearch;
  final SkyScene? scene;

  /// Scene height below the status bar.
  final double sceneHeight;
  final double waveHeight;

  /// Content on the scene, below the title row.
  final Widget? body;

  /// White title and glass actions over a scene painted by the page itself.
  final bool transparent;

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
    final expanded = expandedSearch;
    final onScene = expanded == null && (scene != null || transparent);
    final inset = skyTopInset(context);
    final bar = SizedBox(
      height: SocoTokens.touch,
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: onScene ? skyButtonStyle() : actionStyle(context),
        ),
        child: Row(
          children: [
            leading ??
                (title.startsWith('@')
                    ? const SizedBox.shrink()
                    : const SocoLogo(size: 32)),
            if (leading != null || !title.startsWith('@'))
              const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: title.startsWith('@')
                      ? SocoTokens.section
                      : SocoTokens.display,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.4,
                  color: onScene
                      ? SkyColors.ink
                      : dark
                      ? SocoDarkColors.ink
                      : socoNavy,
                ),
              ),
            ),
            for (final (index, action) in actions.indexed) ...[
              if (index > 0 && !onScene)
                const SizedBox(width: SocoTokens.space2),
              action,
            ],
          ],
        ),
      ),
    );
    final barPadding = EdgeInsets.fromLTRB(
      SocoTokens.space4,
      SocoTokens.space2,
      onScene ? 10 : SocoTokens.space4,
      SocoTokens.space2,
    );
    final searchBox = search == null
        ? null
        : SizedBox(height: SocoTokens.touch, child: search);
    if (onScene) {
      return Column(
        key: const ValueKey('web-appbar'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: transparent ? height : sceneHeight,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (scene != null)
                  Positioned.fill(
                    top: -inset,
                    child: SkyBackdrop(scene: scene!, waveHeight: waveHeight),
                  ),
                Positioned.fill(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(padding: barPadding, child: bar),
                      if (body != null)
                        Expanded(
                          child: MediaQuery.withClampedTextScaling(
                            maxScaleFactor: 1.3,
                            child: body!,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (searchBox != null)
            ColoredBox(
              color: context.sovo.bg,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: searchBox,
              ),
            ),
        ],
      );
    }
    final canvas = dark ? SocoDarkColors.canvas : socoCanvas;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          top: -inset,
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: dark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark,
            child: ColoredBox(color: canvas),
          ),
        ),
        Padding(
          key: const ValueKey('web-appbar'),
          padding: barPadding,
          child: expanded != null
              ? SizedBox(height: SocoTokens.touch, child: expanded)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    bar,
                    if (searchBox != null) ...[
                      const SizedBox(height: SocoTokens.space2),
                      searchBox,
                    ],
                  ],
                ),
        ),
      ],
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
    const radius = BorderRadius.all(Radius.circular(SocoTokens.radiusMd));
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
