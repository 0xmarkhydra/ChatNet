import 'package:soco/core/widgets/app_icon.dart';
import 'package:flutter/material.dart';

import '../../localization.dart';
import '../utils/locale_number.dart';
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
    final sovo = context.sovo;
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
                            color: sovo.surface2,
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(color: sovo.line),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AppIcon(
                                LucideIcons.store,
                                size: 13,
                                color: sovo.accent,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                tr(context, 'profile.shop'),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: sovo.text,
                                ),
                              ),
                              if (showRating) ...[
                                const SizedBox(width: 5),
                                SizedBox(
                                  height: 12,
                                  child: VerticalDivider(
                                    width: 1,
                                    thickness: 1,
                                    color: sovo.line,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                const AppIcon(
                                  LucideIcons.star,
                                  size: 12,
                                  color: Color(0xffff9f0e),
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  localeDecimal(context, rating!),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: sovo.text,
                                  ),
                                ),
                                if (reviewCount != null &&
                                    reviewCount! >= 0) ...[
                                  const SizedBox(width: 3),
                                  Text(
                                    '($reviewCount)',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: sovo.text2,
                                    ),
                                  ),
                                ],
                              ],
                              const SizedBox(width: 3),
                              AppIcon(
                                LucideIcons.chevronRight,
                                size: 12,
                                color: sovo.text2,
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
                      color: status ? sovo.primarySoft : sovo.surface,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(
                        color: status
                            ? sovo.accent.withValues(alpha: .22)
                            : sovo.line,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AppIcon(
                          status ? LucideIcons.shieldCheck : LucideIcons.shield,
                          size: 15,
                          color: status ? sovo.accent : sovo.text2,
                        ),
                        if (!hasShop) ...[
                          const SizedBox(width: 5),
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: status ? sovo.onPrimarySoft : sovo.text2,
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
