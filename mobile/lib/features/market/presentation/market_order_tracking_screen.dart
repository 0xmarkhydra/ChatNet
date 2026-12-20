import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import '../../../theme.dart';
import '../../../widgets.dart';

import 'market_screen.dart';

/// 10g Market — Theo dõi đơn hàng kiểu Shopee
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
    final status = order['status']?.toString() ?? '';
    final activeStep = status == 'completed'
        ? 3
        : status == 'shipping'
        ? 2
        : 1;
    final price = formatMarketPrice(
      (order['amountTotal'] as num?)?.toInt() ?? 0,
      order['priceUnit']?.toString() ?? 'VND',
    );
    const steps = ['Đã đặt', 'Chuẩn bị', 'Đang giao', 'Hoàn tất'];
    const events = [
      (
        'Đang giao hàng đến địa chỉ của bạn',
        '14:15 · Đường Lê Lợi, Q.1 — Shipper sẽ gọi trước khi đến',
        true,
      ),
      (
        'Đã rời kho trung chuyển Quận 3',
        '13:05 · Bưu cục Sovo Express Q.3',
        false,
      ),
      (
        'Người bán đã giao cho đơn vị vận chuyển',
        '10:40 · Shop đã đóng gói hoàn tất',
        false,
      ),
      (
        'Tạo đơn đặt giữ kiểm thử thành công',
        '09:18 · Chưa thu tiền online (đơn kiểm thử)',
        false,
      ),
    ];

    return Scaffold(
      backgroundColor: socoCanvas,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(context, 'market.trackOrder'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              '#SC-${order['id']} · Sovo Express',
              style: const TextStyle(fontSize: 11.5, color: socoMuted),
            ),
          ],
        ),
      ),
      body: ListView(
        key: const ValueKey('order-tracking-body'),
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: socoGradient,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  activeStep == 3
                      ? 'Đơn hàng đã giao thành công'
                      : activeStep == 2
                      ? 'Đơn hàng đang trên đường giao'
                      : 'Đơn kiểm thử đang chờ xác nhận',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tr(context, 'market.eta'),
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    for (var i = 0; i < steps.length; i++) ...[
                      Expanded(
                        flex: 3,
                        child: Column(
                          children: [
                            Container(
                              width: i == activeStep ? 26 : 22,
                              height: i == activeStep ? 26 : 22,
                              decoration: BoxDecoration(
                                color: i == activeStep
                                    ? socoTeal
                                    : i < activeStep
                                    ? Colors.white
                                    : Colors.white24,
                                shape: BoxShape.circle,
                                border: i == activeStep
                                    ? Border.all(color: Colors.white, width: 2)
                                    : null,
                              ),
                              child: AppIcon(
                                i < activeStep
                                    ? LucideIcons.check
                                    : i == 2
                                    ? LucideIcons.truck
                                    : LucideIcons.package,
                                size: 13,
                                color: i < activeStep ? socoBlue : Colors.white,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              steps[i],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: i <= activeStep
                                    ? Colors.white
                                    : Colors.white60,
                                fontSize: 10,
                                fontWeight: i == activeStep
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (i < steps.length - 1)
                        Expanded(
                          flex: 2,
                          child: Container(
                            height: 2.5,
                            margin: const EdgeInsets.only(bottom: 20),
                            color: i < activeStep
                                ? Colors.white
                                : Colors.white30,
                          ),
                        ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: socoLine),
            ),
            child: Column(
              children: [
                Container(
                  height: 98,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF4FC),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: socoLine),
                  ),
                  child: Stack(
                    children: [
                      const Center(
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 28),
                          child: Divider(
                            thickness: 4,
                            color: Color(0x552563EB),
                          ),
                        ),
                      ),
                      const Positioned(
                        left: 12,
                        top: 10,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: socoNavy,
                            borderRadius: BorderRadius.all(Radius.circular(12)),
                          ),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            child: Text(
                              '● Cách bạn 1,2 km · ~8 phút',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 24,
                        top: 37,
                        child: _mapPin(
                          LucideIcons.store,
                          Colors.white,
                          socoBlue,
                        ),
                      ),
                      Positioned(
                        left: 155,
                        top: 34,
                        child: _mapPin(
                          LucideIcons.truck,
                          socoTeal,
                          Colors.white,
                        ),
                      ),
                      Positioned(
                        right: 24,
                        top: 37,
                        child: _mapPin(
                          LucideIcons.mapPin,
                          socoBlue,
                          Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const UserAvatar(
                      name: 'Nguyễn Văn Minh',
                      size: 38,
                      online: true,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr(context, 'market.shipperName'),
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: socoText,
                            ),
                          ),
                          Text(
                            tr(context, 'market.shipperPlate'),
                            style: TextStyle(color: socoMuted, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: tr(context, 'market.callShipper'),
                      onPressed: () {},
                      icon: const AppIcon(LucideIcons.phone, color: socoTeal),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: tr(context, 'market.messageShipper'),
                      onPressed: onChatSeller,
                      icon: const AppIcon(LucideIcons.messageCircle),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: socoLine),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr(context, 'market.shippingJourney'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          color: socoText,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'MVĐ: SCX99${order['id']}',
                      style: const TextStyle(
                        color: socoBlue,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < events.length; i++)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Column(
                        children: [
                          Container(
                            width: events[i].$3 ? 12 : 9,
                            height: events[i].$3 ? 12 : 9,
                            decoration: BoxDecoration(
                              color: events[i].$3
                                  ? socoTeal
                                  : const Color(0xFFCBD5E1),
                              shape: BoxShape.circle,
                            ),
                          ),
                          if (i < events.length - 1)
                            Container(
                              width: 2,
                              height: 36,
                              color: events[i].$3
                                  ? const Color(0x5514B8A6)
                                  : socoLine,
                            ),
                        ],
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                events[i].$1,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12.5,
                                  color: events[i].$3
                                      ? const Color(0xFF0F766E)
                                      : socoText,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                events[i].$2,
                                style: const TextStyle(
                                  color: socoMuted,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: socoLine),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        order['title']?.toString() ?? 'Đơn hàng Chợ Sovo',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: socoText,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'SL: ${order['quantity'] ?? 1} · Giá niêm yết (${order['priceUnit'] ?? 'VND'})',
                        style: const TextStyle(color: socoMuted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Text(
                  price,
                  style: const TextStyle(
                    color: socoBlue,
                    fontWeight: FontWeight.w800,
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
          child: Row(
            children: [
              OutlinedButton.icon(
                onPressed: onChatSeller,
                icon: const AppIcon(LucideIcons.messageCircle, size: 17),
                label: Text(tr(context, 'market.messageShop')),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(tr(context, 'market.testOrderNoted')),
                      ),
                    );
                    Navigator.of(context).pop();
                  },
                  icon: const AppIcon(LucideIcons.circleCheck, size: 18),
                  label: Text(tr(context, 'market.received')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mapPin(IconData icon, Color bg, Color fg) => Container(
    width: 28,
    height: 28,
    decoration: BoxDecoration(
      color: bg,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: 2),
      boxShadow: const [
        BoxShadow(
          color: Color(0x260F172A),
          blurRadius: 8,
          offset: Offset(0, 3),
        ),
      ],
    ),
    child: AppIcon(icon, size: 14, color: fg),
  );
}
