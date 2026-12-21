import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/dark_mode.dart';
import 'package:soco/features/market/presentation/market_screen.dart';
import 'package:soco/features/market/presentation/widgets/market_product_card.dart';
import 'package:soco/features/market/presentation/widgets/market_product_image.dart';

class _MarketApi extends Api {
  _MarketApi([this.first = const {}]);

  final Json first;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method != 'GET') throw StateError('Unexpected mutation: $path');
    if (path == '/api/marketplace/products') {
      return {
        'products': [
          for (var i = 1; i <= 6; i++)
            {
              'id': i,
              'title': 'Product $i',
              'sellerName': 'Seller',
              'priceAmount': 100000,
              'priceUnit': 'VND',
              if (i == 1) ...first,
            },
        ],
      };
    }
    if (path == '/api/marketplace/cart') return {'items': []};
    if (path == '/api/marketplace/orders') return {'orders': []};
    if (path == '/api/marketplace/products/mine') return {'products': []};
    throw StateError('Unexpected endpoint: $path');
  }
}

void main() {
  testWidgets('Market keeps two columns on mobile and expands on desktop', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MarketScreen(api: _MarketApi())),
      ),
    );
    await tester.pumpAndSettle();

    Offset position(int index) =>
        tester.getTopLeft(find.text('Product $index'));

    expect(position(1).dy, position(2).dy);
    expect(position(2).dx, greaterThan(position(1).dx));
    expect(position(3).dy, greaterThan(position(1).dy));
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(1440, 900);
    await tester.pumpAndSettle();

    expect(position(1).dy, position(3).dy);
    expect(position(3).dx, greaterThan(position(2).dx));
    expect(tester.takeException(), isNull);
  });

  testWidgets('small cards grow with price and text, then open details', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 844);
    addTearDown(tester.view.reset);
    final api = _MarketApi({
      'title': 'Espresso Mini coffee machine with a very long title',
      'priceAmount': 1234567890123,
    });
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(body: MarketScreen(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    final cart = find.byKey(const ValueKey('market-card-cart-1'));
    final size = tester.getSize(cart);
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));
    final price = find.text('1.234.567.890.123đ');
    expect(tester.widget<Text>(price).maxLines, isNull);
    final fallback = find.byKey(const ValueKey('market-image-placeholder'));
    expect(fallback, findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(price);
    await tester.pumpAndSettle();
    await tester.tap(price);
    await tester.pumpAndSettle();
    expect(find.byType(MarketProductDetailScreen), findsOneWidget);
    // Live listings without a photo keep the FigCraft "photo unavailable"
    // panel on the detail hero.
    expect(find.text('Ảnh sản phẩm chưa khả dụng'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('product image uses its own URL and falls back on failure', (
    tester,
  ) async {
    const url = 'https://example.invalid/coffee.jpg?key=a%2Fb';
    await tester.pumpWidget(
      const MaterialApp(
        home: MarketProductImage(product: {'id': 2, 'imageUrl': url}),
      ),
    );
    final image = tester.widget<Image>(find.byType(Image));
    expect((image.image as NetworkImage).url, url);
    expect(image.frameBuilder, DarkImageGuard.frame);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('market-image-placeholder')),
      findsOneWidget,
    );
    expect(find.byType(DarkImageGuard), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a real listing photo wins over the demo sample photo', (
    tester,
  ) async {
    const url = 'https://example.invalid/real.jpg';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 200,
            child: MarketProductCard(
              product: const {'id': 3, 'title': 'Real', 'imageUrl': url},
              showSamplePhoto: true,
              formattedPrice: '1đ',
              onTap: () {},
              onQuickCart: () {},
            ),
          ),
        ),
      ),
    );
    final image = tester.widget<Image>(find.byType(Image).first);
    expect((image.image as NetworkImage).url, url);
    expect(
      find.byWidgetPredicate((w) => w is Image && w.image is AssetImage),
      findsNothing,
    );
  });
}
