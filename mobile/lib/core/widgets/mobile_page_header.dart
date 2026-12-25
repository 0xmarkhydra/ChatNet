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
    this.waveHeight = 18,
    this.body,
    this.transparent = false,
  });

  static const height = SocoTokens.touch + 2 * SocoTokens.space1;

  /// The search box under every tab header: a little lower than a touch
  /// row so more of the page shows, and still easy to hit at full width.
  static const searchHeight = SocoTokens.controlMd;
  static const withSearch = height + SocoTokens.space2 + searchHeight;

  /// Title row plus the wave edge.
  static const shortScene = 70.0;

  /// Search row below a scene.
  static const searchRow = searchHeight + SocoTokens.space2;

  /// One look for every tab's search box, typed into or tapped to open.
  static Color searchFill(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? SocoDarkColors.surface
      : Colors.white;

  static Color searchLine(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? SocoDarkColors.line
      : socoLine;

  static Color searchHint(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? SocoDarkColors.muted
      : const Color(0xFF64748B);

  static const searchRadius = BorderRadius.all(
    Radius.circular(SocoTokens.radiusMd),
  );

  /// Scene shared by Chat, Contacts, Explore and Feed, so that the search box
  /// below it stays at one place when the user switches tabs.
  static const tabScene = 160.0;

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

  /// Same size as [skyButtonStyle], for a bar without a scene.
  static ButtonStyle actionStyle(BuildContext context, {bool primary = false}) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IconButton.styleFrom(
      fixedSize: const Size.square(SocoTokens.controlMd),
      minimumSize: const Size.square(SocoTokens.controlMd),
      tapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: const VisualDensity(horizontal: -1, vertical: -1),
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
                // Larger text would not fit the bar.
                textScaler: MediaQuery.textScalerOf(
                  context,
                ).clamp(maxScaleFactor: 1.3),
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
            ...actions,
          ],
        ),
      ),
    );
    final barPadding = EdgeInsets.fromLTRB(
      // The back button of the opened search has its own inner space.
      expanded == null ? SocoTokens.space4 : 6,
      SocoTokens.space1,
      // The last 40 px button sits in a 44 px hit area, so its circle ends as
      // far from the edge as the logo starts.
      expanded == null
          ? SocoTokens.space4 - (SocoTokens.touch - SocoTokens.controlMd) / 2
          : SocoTokens.space4,
      SocoTokens.space1,
    );
    final searchBox = search == null
        ? null
        : SizedBox(height: searchHeight, child: search);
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
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: searchBox,
              ),
            ),
        ],
      );
    }
    final canvas = expanded != null
        ? context.sovo.bg
        : dark
        ? SocoDarkColors.canvas
        : socoCanvas;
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
    return InkWell(
      borderRadius: MobilePageHeader.searchRadius,
      onTap: onTap,
      child: Container(
        height: MobilePageHeader.searchHeight,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: MobilePageHeader.searchFill(context),
          borderRadius: MobilePageHeader.searchRadius,
          border: Border.all(color: MobilePageHeader.searchLine(context)),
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
                  color: MobilePageHeader.searchHint(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
