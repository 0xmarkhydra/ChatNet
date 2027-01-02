import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/features/market/market.dart';

class _MarketApi extends Api {
  _MarketApi({this.first = const {}});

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
    if (path == '/api/marketplace/cart?limit=200&versioned=1') {
      return {'items': []};
    }
    if (path == '/api/marketplace/orders') return {'orders': []};
    if (path == '/api/marketplace/products/mine') return {'products': []};
    if (path ==
        '/api/marketplace/orders/seller?status=pending_confirmation&limit=50') {
      return {'orders': []};
    }
    throw StateError('Unexpected endpoint: $path');
  }
}

void main() {
  testWidgets('Market product price and cart remain usable at 320 px', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 844);
    addTearDown(tester.view.reset);
    final api = _MarketApi(
      first: {
        'title': 'Espresso Mini coffee machine with a very long title',
        'priceAmount': 1234567890123,
        'sellerName': null,
      },
    );
    addTearDown(api.dispose);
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
    expect(tester.takeException(), isNull);
    final cart = find.byKey(const ValueKey('market-card-cart-1'));
    const fullPrice = '1.234.567.890.123đ';
    expect(find.textContaining('#null'), findsNothing);
    expect(find.text('Gian hàng'), findsOneWidget);
    final price = find.text(fullPrice);
    expect(tester.widget<Text>(price).maxLines, isNull);
    expect(tester.getSize(cart).width, greaterThanOrEqualTo(44));
    expect(tester.getSize(cart).height, greaterThanOrEqualTo(44));
    await tester.ensureVisible(price);
    await tester.pumpAndSettle();
    await tester.tap(price);
    await tester.pumpAndSettle();
    expect(find.byType(MarketProductDetailScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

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
}
