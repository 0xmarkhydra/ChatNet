import 'package:flutter/material.dart';

/// Lays product cards out in as many columns as fit (1 to 6), so each card
/// keeps at least 160 logical pixels, scaled with the text size, and grows in
/// height with its own content instead of clipping it.
class MarketProductGrid extends StatelessWidget {
  const MarketProductGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    return LayoutBuilder(
      builder: (context, box) {
        const gap = 12.0;
        final minWidth = 160 * scale.clamp(1.0, 2.0);
        final count = ((box.maxWidth + gap) / (minWidth + gap)).floor();
        final columns = count.clamp(1, 6);
        final width = (box.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var i = 0; i < itemCount; i++)
              SizedBox(width: width, child: itemBuilder(context, i)),
          ],
        );
      },
    );
  }
}
