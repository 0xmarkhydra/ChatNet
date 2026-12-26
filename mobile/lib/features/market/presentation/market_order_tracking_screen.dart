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

/// Delivery progress. The server has no delivery data yet, so only the demo
/// opens this screen, with illustrative content.
class MarketOrderTrackingScreen extends StatelessWidget {
  const MarketOrderTrackingScreen({
    super.key,
    required this.order,
    required this.onChatSeller,
  });

  final Json order;
  final VoidCallback onChatSeller;

  @override
  Widget build(BuildContext context) {
    final sovo = context.sovo;
    final done = order['status'] == 'completed';
    final events = [
      for (final i in [1, 2, 3, 4])
        (tr(context, 'market.event$i'), tr(context, 'market.event${i}Detail')),
    ];
    return Scaffold(
      backgroundColor: sovo.bg,
      appBar: SkyAppBar(
        scene: SkyScene.feed,
        title: tr(context, 'market.trackOrder'),
        subtitle: 'SC-${order['id']}',
      ),
      body: ListView(
        key: const ValueKey('order-tracking-body'),
        padding: const EdgeInsets.all(SocoTokens.space4),
        children: [
          Container(
            padding: const EdgeInsets.all(SocoTokens.space4),
            decoration: BoxDecoration(
              color: sovo.primarySoft,
              borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(child: _route(context, done)),
                const SizedBox(height: SocoTokens.space3),
                Text(
                  tr(context, done ? 'market.delivered' : 'market.arriving'),
                  style: TextStyle(
                    color: sovo.text,
                    fontSize: SocoTokens.section,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (!done)
                  Text(
                    tr(context, 'market.eta'),
                    style: TextStyle(color: sovo.text2, height: 1.45),
                  ),
              ],
            ),
          ),
          const SizedBox(height: SocoTokens.space3),
          SovoCard(
            child: SovoRow(
              leading: UserAvatar(
                name: tr(context, 'market.shipperName'),
                size: 40,
                fetchProfileImage: false,
              ),
              title: tr(context, 'market.shipperName'),
              subtitle: tr(context, 'market.shipperPlate'),
            ),
          ),
          const SizedBox(height: SocoTokens.space3),
          SovoCard(
            padding: const EdgeInsets.all(SocoTokens.space4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(context, 'market.shippingJourney'),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: SocoTokens.subtitle,
                    color: sovo.text,
                  ),
                ),
                const SizedBox(height: SocoTokens.space3),
                for (final (i, event) in events.indexed)
                  _event(context, event, i == 0, i == events.length - 1),
              ],
            ),
          ),
          const SizedBox(height: SocoTokens.space3),
          SovoCard(
            child: SovoRow(
              leading: const SovoIconTile(
                LucideIcons.package,
                color: SovoTileColors.blue,
              ),
              title: order['title']?.toString() ?? '',
              subtitle:
                  '${tr(context, 'market.quantity')}: ${order['quantity'] ?? 1}',
              value: marketPriceOf(context, order, 'amountTotal'),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SovoBottomBar(
        child: FilledButton.icon(
          onPressed: onChatSeller,
          icon: const AppIcon(LucideIcons.messageCircle, size: 18),
          label: Text(tr(context, 'market.messageShop')),
        ),
      ),
    );
  }

  Widget _route(BuildContext context, bool done) {
    final sovo = context.sovo;
    Widget pin(IconData icon, Color color) => CircleAvatar(
      radius: 18,
      backgroundColor: color,
      child: AppIcon(icon, size: 18, color: Colors.white),
    );
    Widget line(bool passed) => Expanded(
      child: Container(height: 3, color: passed ? sovo.primary : sovo.line),
    );
    return Row(
      children: [
        pin(LucideIcons.store, SovoTileColors.violet),
        line(true),
        pin(LucideIcons.truck, sovo.primary),
        line(done),
        pin(LucideIcons.house, SovoTileColors.teal),
      ],
    );
  }

  Widget _event(
    BuildContext context,
    (String, String) event,
    bool current,
    bool last,
  ) {
    final sovo = context.sovo;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 12,
            child: Column(
              children: [
                const SizedBox(height: 5),
                CircleAvatar(
                  radius: 5,
                  backgroundColor: current ? sovo.primary : sovo.text3,
                ),
                if (!last)
                  Expanded(child: Container(width: 2, color: sovo.line)),
              ],
            ),
          ),
          const SizedBox(width: SocoTokens.space3),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : SocoTokens.space4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event.$1,
                    style: TextStyle(
                      fontWeight: current ? FontWeight.w700 : FontWeight.w600,
                      color: sovo.text,
                    ),
                  ),
                  Text(
                    event.$2,
                    style: TextStyle(
                      color: sovo.text2,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
