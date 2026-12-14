import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/features/market/presentation/market_screen.dart';

class _MarketApi extends Api {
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
}
