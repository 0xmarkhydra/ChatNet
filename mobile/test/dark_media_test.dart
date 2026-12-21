import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/dark_mode.dart';
import 'package:soco/features/market/presentation/widgets/market_product_image.dart';

void main() {
  testWidgets('only decoded market frames get the second dark filter', (
    tester,
  ) async {
    final previous = darkModeNotifier.value;
    addTearDown(() => darkModeNotifier.value = previous);
    const url = 'https://example.invalid/product.png';
    const provider = NetworkImage(url);
    final image = await tester.runAsync(() => createTestImage(width: 8));
    final cache = PaintingBinding.instance.imageCache;
    cache.putIfAbsent(
      provider,
      () => OneFrameImageStreamCompleter(Future.value(ImageInfo(image: image!))),
    );
    addTearDown(() => cache.evict(provider));

    for (final dark in [false, true]) {
      darkModeNotifier.value = dark;
      await tester.pumpWidget(
        const MaterialApp(
          // Market is still a legacy screen: Sovo keeps the inversion filter
          // only inside LegacyDarkScope (it replaced the app-wide scope).
          home: LegacyDarkScope(
            child: Column(
              children: [
                MarketProductImage(product: {'imageUrl': url}),
                MarketProductImage(product: {}),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final media = find.byType(RawImage);
      final fallback = find.byKey(const ValueKey('market-image-placeholder'));
      expect(media, findsOneWidget);
      expect(fallback, findsOneWidget);
      Finder filters(Finder target) =>
          find.ancestor(of: target, matching: find.byType(ColorFiltered));
      expect(filters(media), findsNWidgets(dark ? 2 : 0));
      expect(filters(fallback), findsNWidgets(dark ? 1 : 0));
    }
  });
}
