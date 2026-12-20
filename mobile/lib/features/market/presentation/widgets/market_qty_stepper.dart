import 'package:flutter/material.dart';

import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../../../theme.dart';

class MarketQtyStepper extends StatelessWidget {
  const MarketQtyStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.busy = false,
    this.min = 0,
  });

  final int value;
  final ValueChanged<int> onChanged;
  final bool busy;
  final int min;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: socoSurfaceMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: socoLine),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
            message: tr(context, 'market.decreaseQuantity'),
            child: InkWell(
              onTap: busy || value <= min ? null : () => onChanged(value - 1),
              borderRadius: BorderRadius.circular(10),
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: AppIcon(LucideIcons.minus, size: 15),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              '$value',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            ),
          ),
          Tooltip(
            message: tr(context, 'market.increaseQuantity'),
            child: InkWell(
              onTap: busy ? null : () => onChanged(value + 1),
              borderRadius: BorderRadius.circular(10),
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: AppIcon(LucideIcons.plus, size: 15, color: socoBlue),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 10b Market — Chi tiết sản phẩm
