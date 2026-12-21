import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../../../theme.dart';
import '../../../../widgets.dart';
import 'market_product_image.dart';

class MarketProductCard extends StatelessWidget {
  const MarketProductCard({
    super.key,
    required this.product,
    required this.showSamplePhoto,
    required this.formattedPrice,
    required this.onTap,
    required this.onQuickCart,
  });

  final Json product;
  final bool showSamplePhoto;
  final String formattedPrice;
  final VoidCallback onTap;
  final VoidCallback onQuickCart;

  @override
  Widget build(BuildContext context) {
    final imageIndex = ((product['id'] as num?)?.toInt() ?? 0).abs() % 6 + 1;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: socoLine),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                AspectRatio(
                  aspectRatio: 4 / 3,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFFEFF4FF), Color(0xFFF3EEFF)],
                      ),
                    ),
                    child: MarketProductImage(
                      product: product,
                      fallback: showSamplePhoto
                          ? Image.asset(
                              'assets/market-$imageIndex.png',
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const Center(
                                child: AppIcon(
                                  LucideIcons.shoppingBag,
                                  size: 36,
                                  color: socoBlue,
                                ),
                              ),
                            )
                          : KeyedSubtree(
                              key: const ValueKey('market-image-placeholder'),
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  child: Text(
                                    tr(context, 'market.photoUnavailable'),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: socoMuted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
                PositionedDirectional(
                  top: 1,
                  end: 1,
                  child: Tooltip(
                    message: tr(context, 'market.addToCart'),
                    child: InkWell(
                      key: ValueKey('market-card-cart-${product['id']}'),
                      onTap: onQuickCart,
                      customBorder: const CircleBorder(),
                      child: SizedBox.square(
                        dimension: 44,
                        child: Center(
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                            child: const AppIcon(
                              LucideIcons.shoppingCart,
                              size: 16,
                              color: socoBlue,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    formattedPrice,
                    style: const TextStyle(
                      color: socoBlue,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    product['title']?.toString() ?? '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                      color: socoText,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      UserAvatar(
                        name: product['sellerName']?.toString() ?? 'Shop',
                        size: 18,
                        fetchProfileImage: false,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          product['sellerName']?.toString() ??
                              'Shop #${product['sellerId']}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: socoMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
