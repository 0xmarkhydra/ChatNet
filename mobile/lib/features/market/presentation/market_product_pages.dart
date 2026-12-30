import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../../../widgets.dart';
import 'widgets/market_product_card.dart';

class MarketProductDetailScreen extends StatelessWidget {
  const MarketProductDetailScreen({
    super.key,
    required this.api,
    required this.product,
    required this.allProducts,
    required this.onAddToCart,
    required this.onBuyNow,
    required this.onChatSeller,
  }) : readOnly = false;

  const MarketProductDetailScreen.readOnly({
    super.key,
    required this.api,
    required this.product,
  }) : allProducts = const [],
       onAddToCart = null,
       onBuyNow = null,
       onChatSeller = null,
       readOnly = true;

  final Api api;
  final Json product;
  final List<Json> allProducts;
  final VoidCallback? onAddToCart;
  final VoidCallback? onBuyNow;
  final VoidCallback? onChatSeller;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final sovo = context.sovo;
    final description = product['description']?.toString() ?? '';
    final stock = product['stock'];
    return Scaffold(
      key: const ValueKey('market-detail-canvas'),
      backgroundColor: sovo.bg,
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          _photo(context),
          Padding(
            padding: const EdgeInsets.all(SocoTokens.space4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        marketPriceOf(context, product),
                        style: TextStyle(
                          color: sovo.accent,
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (api.isDemo)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: sovo.primarySoft,
                          borderRadius: BorderRadius.circular(
                            SocoTokens.radiusFull,
                          ),
                        ),
                        child: Text(
                          tr(context, 'market.condition'),
                          style: TextStyle(
                            color: sovo.accent,
                            fontSize: SocoTokens.caption,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: SocoTokens.space2),
                Text(
                  product['title']?.toString() ?? '',
                  style: TextStyle(
                    color: sovo.text,
                    fontSize: SocoTokens.section,
                    height: 1.35,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (api.isDemo || stock is num) ...[
                  const SizedBox(height: SocoTokens.space1),
                  if (api.isDemo)
                    _muted(context, tr(context, 'market.demoLocation')),
                  if (stock is num)
                    _muted(
                      context,
                      tr(
                        context,
                        'market.stockRemaining',
                      ).replaceFirst('{stock}', '$stock'),
                    ),
                ],
                const SizedBox(height: SocoTokens.space3),
                _seller(context),
                const SizedBox(height: SocoTokens.space4),
                Text(
                  description.isEmpty
                      ? tr(context, 'market.noDescription')
                      : description,
                  style: TextStyle(color: sovo.text, height: 1.5),
                ),
                if (!readOnly) ...[
                  const SizedBox(height: SocoTokens.space4),
                  MarketNotice(
                    icon: LucideIcons.languages,
                    text: tr(context, 'market.autoTranslate'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: readOnly ? null : _actions(context),
    );
  }

  Widget _muted(BuildContext context, String text) => Text(
    text,
    style: TextStyle(color: context.sovo.text2, fontSize: 13, height: 1.45),
  );

  Widget _photo(BuildContext context) {
    final sovo = context.sovo;
    final noPhoto = ColoredBox(
      key: const ValueKey('market-detail-photo-placeholder'),
      color: sovo.surface2,
      child: Center(
        child: Text(
          tr(context, 'market.photoUnavailable'),
          textAlign: TextAlign.center,
          style: TextStyle(color: sovo.text2),
        ),
      ),
    );
    return SizedBox(
      height: 320,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipPath(
            clipper: const SkyWaveClipper(SkyBar.wave),
            child: api.isDemo
                ? Image.asset(
                    marketSamplePhoto(product),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => noPhoto,
                  )
                : noPhoto,
          ),
          SafeArea(
            child: Align(
              alignment: AlignmentDirectional.topStart,
              child: Padding(
                padding: const EdgeInsets.all(SocoTokens.space2),
                child: IconButton(
                  tooltip: tr(context, 'ui.back'),
                  onPressed: () => Navigator.of(context).maybePop(),
                  style: IconButton.styleFrom(
                    fixedSize: const Size.square(SocoTokens.touch),
                    backgroundColor: sovo.surface,
                    foregroundColor: sovo.text,
                    shape: const CircleBorder(),
                  ),
                  icon: const AppIcon(LucideIcons.chevronLeft),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _seller(BuildContext context) {
    final sovo = context.sovo;
    final name = marketSellerLabel(context, product);
    final username = product['sellerUsername']?.toString() ?? '';
    final open = readOnly
        ? null
        : FilledButton.tonal(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => MarketShopScreen(
                  api: api,
                  sellerName: name,
                  sellerUsername: username,
                  products: allProducts
                      .where((p) => p['sellerId'] == product['sellerId'])
                      .toList(),
                  onChatSeller: onChatSeller,
                ),
              ),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: sovo.primarySoft,
              foregroundColor: sovo.accent,
              minimumSize: const Size(SocoTokens.touch, SocoTokens.touch),
            ),
            child: Text(tr(context, 'market.openShop')),
          );
    final stacked = _stacked(context);
    return Container(
      key: const ValueKey('market-detail-seller-surface'),
      padding: const EdgeInsets.all(SocoTokens.space3),
      decoration: BoxDecoration(
        color: sovo.surface,
        borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
        border: Border.all(color: sovo.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              UserAvatar(
                name: name,
                username: username.isEmpty ? null : username,
                size: 44,
                fetchProfileImage: !api.isDemo,
              ),
              const SizedBox(width: SocoTokens.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: sovo.text,
                      ),
                    ),
                    if (api.isDemo)
                      _muted(context, tr(context, 'market.demoRating')),
                  ],
                ),
              ),
              if (open != null && !stacked) ...[
                const SizedBox(width: SocoTokens.space2),
                open,
              ],
            ],
          ),
          if (open != null && stacked) ...[
            const SizedBox(height: SocoTokens.space2),
            open,
          ],
        ],
      ),
    );
  }

  bool _stacked(BuildContext context) =>
      marketUsesNaturalCardHeight(context) &&
      MediaQuery.sizeOf(context).width <= 480;

  Widget _actions(BuildContext context) {
    final sovo = context.sovo;
    final cart = IconButton(
      key: const ValueKey('detail-add-cart'),
      tooltip: tr(context, 'market.addToCart'),
      onPressed: onAddToCart,
      icon: const AppIcon(LucideIcons.shoppingCart),
    );
    final chat = OutlinedButton.icon(
      onPressed: onChatSeller,
      style: OutlinedButton.styleFrom(foregroundColor: sovo.accent),
      icon: const AppIcon(LucideIcons.messageCircle, size: 18),
      label: Text(
        tr(context, 'market.messageShop'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
    final reserve = FilledButton(
      onPressed: onBuyNow,
      child: Text(tr(context, 'market.reserve')),
    );
    return Container(
      key: const ValueKey('market-detail-actions-surface'),
      decoration: BoxDecoration(
        color: sovo.surface,
        border: Border(top: BorderSide(color: sovo.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SocoTokens.space4,
            vertical: SocoTokens.space3,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: SocoTokens.space2,
            children: [
              Row(
                spacing: SocoTokens.space2,
                children: [
                  cart,
                  Expanded(child: chat),
                  if (!_stacked(context)) Expanded(child: reserve),
                ],
              ),
              if (_stacked(context)) reserve,
            ],
          ),
        ),
      ),
    );
  }
}

class MarketShopScreen extends StatelessWidget {
  const MarketShopScreen({
    super.key,
    required this.api,
    required this.sellerName,
    this.sellerUsername = '',
    this.products = const [],
    this.onChatSeller,
  });

  final Api api;
  final String sellerName;
  final String sellerUsername;
  final List<Json> products;
  final VoidCallback? onChatSeller;

  @override
  Widget build(BuildContext context) {
    final demo = api.isDemo;
    return Scaffold(
      key: const ValueKey('market-shop-canvas'),
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        scene: SkyScene.feed,
        title: tr(context, 'market.shop'),
        bodyHeight: demo ? 144 : 72,
        body: _seller(context),
      ),
      body: ListView(
        padding: const EdgeInsets.all(SocoTokens.space4),
        children: [
          if (demo || onChatSeller != null) ...[
            Row(
              spacing: SocoTokens.space2,
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: onChatSeller,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: context.sovo.accent,
                    ),
                    child: Text(tr(context, 'market.messageOwner')),
                  ),
                ),
                if (demo)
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
            ),
          ],
          SovoSectionTitle(tr(context, 'market.productsHeading')),
          if (products.isEmpty)
            EmptyState(
              icon: LucideIcons.store,
              title: tr(context, 'market.shopEmpty'),
              description: tr(context, 'market.shopEmptyHint'),
            )
          else
            MarketProductGrid(
              products: products,
              demo: demo,
              onOpen: (product) => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => MarketProductDetailScreen.readOnly(
                    api: api,
                    product: product,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _seller(BuildContext context) => Column(
    key: const ValueKey('market-shop-seller-panel'),
    children: [
      Row(
        children: [
          UserAvatar(
            name: sellerName,
            username: sellerUsername.isEmpty ? null : sellerUsername,
            size: 56,
            fetchProfileImage: !api.isDemo,
          ),
          const SizedBox(width: SocoTokens.space3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  sellerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: SkyColors.ink,
                    fontSize: SocoTokens.section,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (api.isDemo)
                  Text(
                    tr(context, 'market.demoRating'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: SkyColors.inkSoft,
                      fontSize: 13,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      if (api.isDemo) ...[
        const SizedBox(height: SocoTokens.space3),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: SkyColors.glassStrong,
            borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
          ),
          child: Row(
            children: [
              _stat('${products.length}', tr(context, 'market.onSale')),
              _stat('42', tr(context, 'market.sold')),
              _stat('98%', tr(context, 'market.responseRate')),
            ],
          ),
        ),
      ],
    ],
  );

  Widget _stat(String value, String label) => Expanded(
    child: Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            fontSize: SocoTokens.subtitle,
            height: 1.25,
            fontWeight: FontWeight.w700,
            color: SkyColors.ink,
          ),
        ),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: SocoTokens.caption,
            color: SkyColors.inkSoft,
          ),
        ),
      ],
    ),
  );
}
