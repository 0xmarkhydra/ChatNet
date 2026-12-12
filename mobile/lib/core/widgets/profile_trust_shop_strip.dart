import 'package:flutter/material.dart';

import '../../localization.dart';
import '../../theme.dart';

/// Pen's trust/shop pills. Unknown identity status is not a verification claim.
class ProfileTrustShopStrip extends StatelessWidget {
  const ProfileTrustShopStrip({
    super.key,
    required this.hasShop,
    required this.verified,
    this.onOpenShop,
    this.rating,
    this.reviewCount,
  });

  final bool hasShop;
  final bool? verified;
  final VoidCallback? onOpenShop;
  final num? rating;
  final int? reviewCount;

  @override
  Widget build(BuildContext context) {
    final status = verified;
    final label = status == true
        ? tr(context, 'profile.verified')
        : tr(context, 'profile.unverified');
    return LayoutBuilder(
      builder: (context, constraints) {
        final showRating =
            rating != null &&
            rating!.isFinite &&
            rating! >= 0 &&
            rating! <= 5 &&
            constraints.maxWidth >= 220;
        return Wrap(
          alignment: WrapAlignment.end,
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (hasShop && onOpenShop != null)
              Semantics(
                button: true,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    key: const ValueKey('profile-shop-open'),
                    onTap: onOpenShop,
                    borderRadius: BorderRadius.circular(22),
                    child: SizedBox(
                      height: 44,
                      child: Center(
                        widthFactor: 1,
                        child: Container(
                          height: 30,
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                          decoration: BoxDecoration(
                            color: socoSurfaceMuted,
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(color: socoLine),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.storefront_outlined,
                                size: 13,
                                color: socoBlue,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                tr(context, 'profile.shop'),
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (showRating) ...[
                                const SizedBox(width: 5),
                                const SizedBox(
                                  height: 12,
                                  child: VerticalDivider(
                                    width: 1,
                                    thickness: 1,
                                    color: socoLine,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                const Icon(
                                  Icons.star_rounded,
                                  size: 12,
                                  color: Color(0xffff9f0e),
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  rating!.toStringAsFixed(1),
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (reviewCount != null &&
                                    reviewCount! >= 0) ...[
                                  const SizedBox(width: 3),
                                  Text(
                                    '($reviewCount)',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: socoMuted,
                                    ),
                                  ),
                                ],
                              ],
                              const SizedBox(width: 3),
                              const Icon(
                                Icons.chevron_right_rounded,
                                size: 12,
                                color: socoMuted,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (status != null)
              Semantics(
                label: label,
                child: ExcludeSemantics(
                  child: Container(
                    key: const ValueKey('profile-identity-status'),
                    height: 30,
                    width: hasShop ? 30 : null,
                    padding: hasShop
                        ? EdgeInsets.zero
                        : const EdgeInsets.symmetric(horizontal: 9),
                    decoration: BoxDecoration(
                      color: status ? socoSoftBlue : Colors.white,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(
                        color: status
                            ? socoBlue.withValues(alpha: .22)
                            : socoLine,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          status
                              ? Icons.verified_user_outlined
                              : Icons.shield_outlined,
                          size: 15,
                          color: status ? socoBlue : socoMuted,
                        ),
                        if (!hasShop) ...[
                          const SizedBox(width: 5),
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: status ? socoBlue : socoMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
