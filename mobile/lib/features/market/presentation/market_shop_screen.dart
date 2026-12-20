import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import '../../../theme.dart';
import '../../../widgets.dart';

import 'market_screen.dart';
import 'widgets/market_product_card.dart';

/// 10c Market — Gian hàng người bán
class MarketShopScreen extends StatelessWidget {
  const MarketShopScreen({
    super.key,
    required this.api,
    required this.sellerName,
    this.sellerUsername = '',
    this.sellerId = 0,
    this.products = const [],
    this.onChatSeller,
  });

  final Api api;
  final String sellerName;
  final String sellerUsername;
  final int sellerId;
  final List<Json> products;
  final VoidCallback? onChatSeller;

  @override
  Widget build(BuildContext context) {
    final demo = api.isDemo;
    Widget stat(String value, String label) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: socoText,
            ),
          ),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 11, color: socoMuted)),
        ],
      ),
    );
    return Scaffold(
      backgroundColor: socoCanvas,
      appBar: AppBar(title: Text(tr(context, 'market.shop'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: socoLine),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    UserAvatar(
                      name: sellerName,
                      username: sellerUsername.isEmpty ? null : sellerUsername,
                      size: 52,
                      fetchProfileImage: !api.isDemo,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sellerName,
                            style: const TextStyle(
                              color: socoText,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (demo) ...[
                            const SizedBox(height: 2),
                            const Text(
                              '4,9 ★ (34 đánh giá) · Phản hồi trong 1 giờ',
                              style: TextStyle(
                                color: socoMuted,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (demo) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      stat('${products.length}', 'Đang bán'),
                      stat('42', 'Đã bán'),
                      stat('98%', 'Phản hồi'),
                    ],
                  ),
                ],
                if (demo || onChatSeller != null) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: onChatSeller,
                          child: Text(tr(context, 'market.messageOwner')),
                        ),
                      ),
                      if (demo) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            onPressed: () =>
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(tr(context, 'ui.comingSoon')),
                                  ),
                                ),
                            child: Text(tr(context, 'market.followShop')),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (demo)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (i, label) in [
                    'Đang bán (${products.length})',
                    'Đánh giá (26)',
                    'Giới thiệu',
                  ].indexed)
                    Container(
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: i == 0 ? socoBlue : Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: i == 0 ? socoBlue : socoLine),
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: i == 0 ? Colors.white : socoMuted,
                        ),
                      ),
                    ),
                ],
              ),
            )
          else
            Semantics(
              header: true,
              child: Text(
                tr(context, 'market.productsHeading'),
                style: const TextStyle(
                  color: socoText,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          const SizedBox(height: 12),
          if (products.isEmpty)
            const EmptyState(
              icon: LucideIcons.store,
              title: 'Chưa có sản phẩm công khai',
              description: 'Gian hàng này hiện chưa đăng bán mặt hàng nào.',
            )
          else
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              // Keep space for price, title and seller below the fixed media
              // header on compact storefronts.
              childAspectRatio: MediaQuery.sizeOf(context).width <= 360
                  ? .58
                  : .68,
              children: [
                for (final p in products)
                  MarketProductCard(
                    product: p,
                    showSamplePhoto: api.isDemo,
                    formattedPrice: formatMarketPrice(
                      (p['priceAmount'] as num?)?.toInt() ?? 0,
                      p['priceUnit']?.toString() ?? 'VND',
                    ),
                    onTap: () {},
                    onQuickCart: () {},
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// 10g Market — Theo dõi đơn hàng kiểu Shopee
