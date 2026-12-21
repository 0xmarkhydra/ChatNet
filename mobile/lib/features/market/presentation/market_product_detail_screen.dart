import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import '../../../theme.dart';
import '../../../widgets.dart';

import 'market_screen.dart';
import 'widgets/market_product_image.dart';

/// 10b Market — Chi tiết sản phẩm
class MarketProductDetailScreen extends StatelessWidget {
  const MarketProductDetailScreen({
    super.key,
    required this.api,
    required this.product,
    required this.allProducts,
    required this.onAddToCart,
    required this.onBuyNow,
    required this.onChatSeller,
  });

  final Api api;
  final Json product;
  final List<Json> allProducts;
  final VoidCallback onAddToCart;
  final VoidCallback onBuyNow;
  final VoidCallback onChatSeller;

  @override
  Widget build(BuildContext context) {
    final demo = api.isDemo;
    final stock = product['stock'];
    final sellerName =
        product['sellerName']?.toString() ??
        'Gian hàng #${product['sellerId']}';
    final sellerUsername = product['sellerUsername']?.toString() ?? '';
    final price = formatMarketPrice(
      (product['priceAmount'] as num?)?.toInt() ?? 0,
      product['priceUnit']?.toString() ?? 'VND',
    );
    final noPhoto = ColoredBox(
      color: socoSoftBlue,
      child: Center(
        child: Text(
          tr(context, 'market.photoUnavailable'),
          textAlign: TextAlign.center,
          style: const TextStyle(color: socoMuted),
        ),
      ),
    );
    // The demo hero already draws its share and heart decorations.
    Widget circle(
      IconData icon,
      VoidCallback? onTap, {
      String? tooltip,
      bool visible = false,
    }) => IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: visible ? Colors.white : Colors.transparent,
      ),
      icon: AppIcon(
        icon,
        size: 20,
        color: visible ? socoText : Colors.transparent,
      ),
    );
    return Scaffold(
      backgroundColor: Colors.white,
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          SizedBox(
            height: 300,
            child: Stack(
              fit: StackFit.expand,
              children: [
                MarketProductImage(
                  product: product,
                  fit: BoxFit.contain,
                  fallback: demo
                      ? Image.asset(
                          'assets/market-detail-hero.png',
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => noPhoto,
                        )
                      : noPhoto,
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 40, 12, 0),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Row(
                        children: [
                          circle(
                            LucideIcons.arrowLeft,
                            () => Navigator.of(context).maybePop(),
                            tooltip: tr(context, 'ui.back'),
                            visible: true,
                          ),
                          if (demo) ...[
                            const Spacer(),
                            circle(
                              LucideIcons.share2,
                              null,
                              tooltip: tr(context, 'ui.share'),
                            ),
                            const SizedBox(width: 8),
                            circle(
                              LucideIcons.heart,
                              null,
                              tooltip: tr(context, 'ui.favorite'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        price,
                        style: const TextStyle(
                          color: socoBlue,
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    if (demo)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          tr(context, 'market.condition'),
                          style: TextStyle(
                            color: Color(0xFF16A34A),
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  product['title']?.toString() ?? '',
                  style: const TextStyle(
                    color: socoNavy,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                if (demo)
                  Text(
                    tr(context, 'market.demoLocation'),
                    style: TextStyle(color: socoMuted, fontSize: 12),
                  ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: socoLine),
                  ),
                  child: Row(
                    children: [
                      UserAvatar(
                        name: sellerName,
                        username: sellerUsername.isEmpty
                            ? null
                            : sellerUsername,
                        size: 44,
                        fetchProfileImage: !api.isDemo,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              sellerName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: socoText,
                              ),
                            ),
                            if (demo) ...[
                              const SizedBox(height: 2),
                              const Text(
                                '4,9 ★ (34 đánh giá) · 98% phản hồi',
                                style: TextStyle(
                                  color: socoMuted,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Flexible(
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => MarketShopScreen(
                                api: api,
                                sellerName: sellerName,
                                sellerUsername: sellerUsername,
                                sellerId:
                                    (product['sellerId'] as num?)?.toInt() ?? 0,
                                products: allProducts
                                    .where(
                                      (p) =>
                                          p['sellerId'] == product['sellerId'],
                                    )
                                    .toList(),
                                onChatSeller: onChatSeller,
                              ),
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          child: Text(
                            tr(context, 'market.viewPage'),
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  product['description']?.toString().isNotEmpty == true
                      ? product['description'].toString()
                      : 'Sản phẩm được niêm yết trên Chợ Sovo.',
                  style: const TextStyle(color: socoMuted, height: 1.45),
                ),
                if (stock is num) ...[
                  const SizedBox(height: 4),
                  Text(
                    tr(
                      context,
                      'market.stockRemaining',
                    ).replaceFirst('{stock}', '$stock'),
                    style: const TextStyle(
                      color: socoMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: socoSoftBlue,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    tr(context, 'market.autoTranslate'),
                    style: TextStyle(color: socoBlue, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: socoLine)),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            children: [
              IconButton(
                key: const ValueKey('detail-add-cart'),
                tooltip: tr(context, 'market.addToCart'),
                onPressed: onAddToCart,
                icon: const AppIcon(LucideIcons.shoppingCart),
              ),
              OutlinedButton(
                onPressed: onChatSeller,
                child: Text(tr(context, 'market.messageShop')),
              ),
              FilledButton(
                onPressed: onBuyNow,
                child: Text(tr(context, 'market.buyNow')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 10c Market — Gian hàng người bán
