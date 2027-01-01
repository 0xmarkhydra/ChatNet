import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/theme/sovo_hues.dart';
import '../../../../core/widgets/sovo_card.dart';
import '../../../../localization.dart';

/// Order that waits for the seller's confirmation.
class MarketSellerOrderCard extends StatelessWidget {
  const MarketSellerOrderCard({
    super.key,
    required this.order,
    required this.onConfirm,
    this.onShip,
    required this.onMessage,
  });

  final Json order;
  final VoidCallback? onConfirm;
  final VoidCallback? onShip;
  final VoidCallback onMessage;

  @override
  Widget build(BuildContext context) {
    final sovo = context.sovo;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final name = order['buyerName']?.toString() ?? '';
    final buyer = name.isEmpty ? '${order['buyerUsername'] ?? ''}' : name;
    final confirmed = order['status'] == 'confirmed';
    final button = ButtonStyle(
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(
          horizontal: SocoTokens.space2,
          vertical: SocoTokens.space2,
        ),
      ),
      minimumSize: const WidgetStatePropertyAll(Size.square(SocoTokens.touch)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
        ),
      ),
      textStyle: WidgetStatePropertyAll(
        socoButtonLabel.copyWith(fontSize: SocoTokens.body),
      ),
    );
    return SovoCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: SocoTokens.space2,
            children: [
              Text(
                'SC-${order['id']} · $buyer',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: SocoTokens.body,
                  fontWeight: FontWeight.w600,
                  color: sovo.text,
                ),
              ),
              Text(
                tr(
                  context,
                  confirmed ? 'market.order.confirmed' : 'market.order.pending',
                ),
                style: TextStyle(
                  fontSize: SocoTokens.label,
                  fontWeight: FontWeight.w600,
                  color: dark ? SovoHues.amber400 : SovoHues.amber700,
                ),
              ),
            ],
          ),
          const SizedBox(height: SocoTokens.space2),
          Text(
            [
              for (final item in objects(order['items']))
                item['quantity'] == 1
                    ? '${item['title']}'
                    : '${item['title']} × ${item['quantity']}',
            ].join(', '),
            style: TextStyle(fontSize: SocoTokens.body, color: sovo.text2),
          ),
          const SizedBox(height: SocoTokens.space3),
          Row(
            spacing: SocoTokens.space2,
            children: [
              Expanded(
                child: FilledButton(
                  key: ValueKey(
                    'seller-order-${confirmed ? 'ship' : 'confirm'}-${order['id']}',
                  ),
                  onPressed: confirmed ? onShip : onConfirm,
                  style: button,
                  child: Text(
                    tr(
                      context,
                      confirmed ? 'market.sellerShip' : 'market.sellerConfirm',
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              Expanded(
                child: OutlinedButton(
                  key: ValueKey('seller-order-message-${order['id']}'),
                  onPressed: onMessage,
                  style: button.copyWith(
                    foregroundColor: WidgetStatePropertyAll(sovo.text),
                    side: WidgetStatePropertyAll(BorderSide(color: sovo.line)),
                  ),
                  child: Text(
                    tr(context, 'market.messageBuyer'),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
