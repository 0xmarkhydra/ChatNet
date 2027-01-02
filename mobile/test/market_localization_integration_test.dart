import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/features/market/presentation/market_screen.dart';
import 'package:soco/localization.dart';

class _MarketLocalizationApi extends Api {
  bool unavailable = true;
  final calls = <(String, String)>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    calls.add((method, path));
    if (method != 'GET') throw StateError('Unexpected fixture mutation');
    if (path == '/api/marketplace/products') {
      if (unavailable) {
        throw const ApiError('fixture-private-catalog-error', 503);
      }
      return {
        'products': [
          {
            'id': 81,
            'title': 'Known fixture stock',
            'sellerName': 'Fixture',
            'priceAmount': 32000,
            'priceUnit': 'VND',
            'stock': 5,
          },
          {
            'id': 82,
            'title': 'Unknown fixture stock',
            'sellerName': 'Fixture',
            'priceAmount': 32000,
            'priceUnit': 'VND',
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
    throw StateError('Unexpected fixture endpoint');
  }
}

void main() {
  testWidgets('Market localizes status and does not invent unknown stock', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _MarketLocalizationApi();
    addTearDown(api.dispose);
    await tester.pumpWidget(
      UiTranslations(
        locale: 'en',
        messages: const {},
        child: MaterialApp(
          home: Scaffold(body: MarketScreen(api: api)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sovo Market is temporarily unavailable'), findsOneWidget);
    expect(find.textContaining('fixture-private-catalog-error'), findsNothing);
    api.unavailable = false;
    await tester.tap(find.widgetWithText(FilledButton, 'Try again'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Known fixture stock'));
    await tester.pumpAndSettle();
    expect(find.text('In stock: 5'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unknown fixture stock'));
    await tester.pumpAndSettle();
    expect(find.textContaining('In stock:'), findsNothing);
    expect(find.textContaining('Còn lại:'), findsNothing);
    expect(
      api.calls.where((call) => call.$2 == '/api/marketplace/products'),
      hasLength(2),
    );
    expect(api.calls.every((call) => call.$1 == 'GET'), isTrue);
    expect(tester.takeException(), isNull);
  });
}
