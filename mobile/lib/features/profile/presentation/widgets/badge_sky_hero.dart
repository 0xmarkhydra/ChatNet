import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/sky_scene.dart';

/// Badge art with its name and state on the scene of a badge screen.
class BadgeSkyHero extends StatelessWidget {
  const BadgeSkyHero({
    super.key,
    required this.art,
    required this.title,
    required this.caption,
    this.titleKey,
    this.captionKey,
    this.pill,
  });

  final Widget art;
  final String title;
  final String caption;
  final Key? titleKey;
  final Key? captionKey;
  final String? pill;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width - 2 * SocoTokens.space4,
        ),
        child: Column(
          children: [
            art,
            const SizedBox(height: SocoTokens.space2),
            Text(
              title,
              key: titleKey,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: SkyColors.ink,
                fontSize: 22,
                height: 1.25,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              caption,
              key: captionKey,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: SkyColors.inkSoft,
                fontSize: SocoTokens.label,
                height: 1.4,
              ),
            ),
            if (pill case final label?)
              Container(
                margin: const EdgeInsets.only(top: SocoTokens.space2),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: SkyColors.glassStrong,
                  borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const AppIcon(
                      LucideIcons.pin,
                      size: 14,
                      color: SkyColors.ink,
                    ),
                    const SizedBox(width: 6),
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
    ),
  );
}
