import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/sky_scene.dart';
import '../../../../widgets.dart';
import '../../../../core/theme/sovo_hues.dart';

/// One 24 hour story as a tilted travel postcard on the feed scene.
class StoryPostcard extends StatelessWidget {
  const StoryPostcard({
    super.key,
    required this.label,
    required this.author,
    required this.displayName,
    required this.onTap,
    this.media,
    this.colors = const [SovoHues.postcardIndigo, SovoHues.postcardViolet],
    this.text = '',
    this.tilt = 0,
    this.unseen = false,
    this.create = false,
    this.busy = false,
    this.fetchProfileImage = true,
  });

  static const width = 86.0;
  static const height = 108.0;

  final String label, author, displayName, text;
  final VoidCallback? onTap;
  final Widget? media;
  final List<Color> colors;

  /// Rotation in degrees.
  final double tilt;
  final bool unseen, create, busy, fetchProfileImage;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Transform.rotate(
      angle: tilt * 3.1415926535 / 180,
      child: SizedBox(
        width: width,
        height: height,
        child: Material(
          color: SkyColors.glassStrong,
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
          child: InkWell(
            onTap: onTap,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (!create) ...[
                  media ??
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: colors,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(8, 38, 8, 22),
                          child: Text(
                            text,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: SkyColors.ink,
                              fontSize: SocoTokens.caption,
                              height: 1.25,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.center,
                        end: Alignment.bottomCenter,
                        colors: [
                          SovoHues.nightScrimA00,
                          SovoHues.nightScrimAE6,
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 8,
                    top: 8,
                    child: UserAvatar(
                      name: displayName,
                      username: author,
                      size: 28,
                      circular: true,
                      showShadow: false,
                      fetchProfileImage: fetchProfileImage,
                    ),
                  ),
                ] else
                  Center(
                    child: busy
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: SkyColors.ink,
                            ),
                          )
                        : const AppIcon(
                            LucideIcons.plus,
                            size: 28,
                            color: SkyColors.ink,
                          ),
                  ),
                Positioned(
                  left: 8,
                  right: 6,
                  bottom: 7,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: create ? TextAlign.center : TextAlign.start,
                    style: const TextStyle(
                      color: SkyColors.ink,
                      fontSize: SocoTokens.caption,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                      border: Border.all(
                        // A seen story keeps its card but loses the bright frame.
                        color: create || unseen
                            ? SkyColors.ink
                            : SovoHues.whiteA99,
                        width: create ? 1.5 : 3,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
