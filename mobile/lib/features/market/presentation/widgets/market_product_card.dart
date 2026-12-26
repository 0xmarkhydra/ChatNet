import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show Intl, NumberFormat;

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../../../widgets.dart';

String formatMarketPrice(BuildContext context, int amount, String unit) {
  final locale = Intl.verifiedLocale(
    UiTranslations.localeOf(context),
    NumberFormat.localeExists,
    onFailure: (_) => 'en',
  );
  final number = NumberFormat.decimalPattern(locale).format(amount);
  return unit.toUpperCase() == 'VND' ? '${number}đ' : '$number $unit';
}

/// Price of a product, cart line or order, read from [field].
String marketPriceOf(
  BuildContext context,
  Json item, [
  String field = 'priceAmount',
]) => formatMarketPrice(
  context,
  (item[field] as num?)?.toInt() ?? 0,
  item['priceUnit']?.toString() ?? 'VND',
);

String marketSellerLabel(BuildContext context, Json product) {
  final name = product['sellerName']?.toString().trim() ?? '';
  if (name.isNotEmpty) return name;
  final label = tr(context, 'market.shop');
  final id = product['sellerId'];
  return id is int && id > 0 ? '$label #$id' : label;
}

/// Illustrative photo. Only the demo may use it.
String marketSamplePhoto(Json item) =>
    'assets/market-${(((item['id'] as num?)?.toInt() ?? 1) - 1).abs() % 6 + 1}.png';

bool marketUsesNaturalCardHeight(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(15) > 15;

class MarketProductGrid extends StatelessWidget {
  const MarketProductGrid({
    super.key,
    required this.products,
    required this.demo,
    required this.onOpen,
    this.onQuickCart,
  });

  final List<Json> products;
  final bool demo;
  final ValueChanged<Json> onOpen;
  final ValueChanged<Json>? onQuickCart;

  Widget _card(Json product) => _ProductCard(
    product: product,
    showSamplePhoto: demo,
    onTap: () => onOpen(product),
    onQuickCart: onQuickCart == null ? null : () => onQuickCart!(product),
  );

  @override
  Widget build(BuildContext context) {
    if (!marketUsesNaturalCardHeight(context)) {
      return GridView.builder(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: products.length,
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 240,
          mainAxisSpacing: SocoTokens.space3,
          crossAxisSpacing: SocoTokens.space3,
          mainAxisExtent: 256,
        ),
        itemBuilder: (_, i) => _card(products[i]),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = SocoTokens.space3;
        final columns = (constraints.maxWidth / 252).ceil().clamp(
          1,
          products.length,
        );
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final product in products)
              SizedBox(width: width, child: _card(product)),
          ],
        );
      },
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.product,
    required this.showSamplePhoto,
    required this.onTap,
    required this.onQuickCart,
  });

  final Json product;
  final bool showSamplePhoto;
  final VoidCallback onTap;
  final VoidCallback? onQuickCart;

  @override
  Widget build(BuildContext context) {
    final sovo = context.sovo;
    final natural = marketUsesNaturalCardHeight(context);
    final sellerLabel = marketSellerLabel(context, product);
    final details = Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisSize: natural ? MainAxisSize.min : MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            marketPriceOf(context, product),
            maxLines: natural ? null : 1,
            overflow: natural ? null : TextOverflow.ellipsis,
            style: TextStyle(
              color: sovo.accent,
              fontWeight: FontWeight.w700,
              fontSize: SocoTokens.body,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            product['title']?.toString() ?? '',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 13,
              height: 1.35,
              color: sovo.text,
            ),
          ),
          if (natural) const SizedBox(height: 8) else const Spacer(),
          Row(
            children: [
              UserAvatar(name: sellerLabel, size: 18, fetchProfileImage: false),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  sellerLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: SocoTokens.caption,
                    color: sovo.text2,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
      child: Container(
        key: ValueKey("market-card-surface-${product['id']}"),
        decoration: BoxDecoration(
          color: sovo.surface,
          borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
          border: Border.all(color: sovo.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                Container(
                  height: 136,
                  width: double.infinity,
                  color: sovo.surface2,
                  child: showSamplePhoto
                      ? Image.asset(
                          marketSamplePhoto(product),
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Center(
                            child: AppIcon(
                              LucideIcons.shoppingBag,
                              size: 36,
                              color: sovo.accent,
                            ),
                          ),
                        )
                      : Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Text(
                              tr(context, 'market.photoUnavailable'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: sovo.text2,
                                fontSize: SocoTokens.caption,
                              ),
                            ),
                          ),
                        ),
                ),
                if (onQuickCart != null)
                  Positioned(
                    top: 2,
                    right: 2,
                    child: Tooltip(
                      message: tr(context, 'market.addToCart'),
                      child: InkWell(
                        key: ValueKey('market-card-cart-${product['id']}'),
                        onTap: onQuickCart,
                        customBorder: const CircleBorder(),
                        child: SizedBox.square(
                          dimension: SocoTokens.touch,
                          child: Center(
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: sovo.surface,
                                shape: BoxShape.circle,
                              ),
                              child: AppIcon(
                                LucideIcons.shoppingCart,
                                size: 16,
                                color: sovo.accent,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (natural) details else Expanded(child: details),
          ],
        ),
      ),
    );
  }
}

/// Soft panel with one line of context, for example the payment notice.
class MarketNotice extends StatelessWidget {
  const MarketNotice({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(SocoTokens.space3),
    decoration: BoxDecoration(
      color: context.sovo.primarySoft,
      borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppIcon(icon, size: 18, color: context.sovo.accent),
        const SizedBox(width: SocoTokens.space2),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              color: context.sovo.text,
              fontSize: 13,
              height: 1.45,
            ),
          ),
        ),
      ],
    ),
  );
}
