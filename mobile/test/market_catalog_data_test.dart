import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/market_screen.dart';

class _MarketBrowseFixture extends Api {
  final calls = <(String, String)>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    calls.add((method, path));
    return switch ((method, path)) {
      ('GET', '/api/marketplace/products') => {
        'products': [
          {
            'id': 81,
            'title': 'Sổ tay',
            'description': 'Sổ giấy',
            'category': 'Đời sống',
            'priceAmount': 32000,
            'priceUnit': 'VND',
          },
        ],
      },
      ('GET', '/api/marketplace/cart') => {'items': const []},
      ('GET', '/api/marketplace/orders') => {'orders': const []},
      ('GET', '/api/marketplace/products/mine') => {'products': const []},
      _ => throw StateError('Fixture must browse without writing'),
    };
  }
}

void main() {
  testWidgets('MK-01 catalog does not imply nearby filtering', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _MarketBrowseFixture();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MarketScreen(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sổ tay'), findsOneWidget);
    expect(find.byKey(const ValueKey('market-location-chip')), findsNothing);
    expect(find.text('Nổi bật gần bạn'), findsNothing);
    expect(find.text('Xem bản đồ'), findsNothing);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('market-products-heading')))
          .data,
      'Sản phẩm',
    );

    final tech = find.widgetWithText(ChoiceChip, 'Công nghệ');
    await tester.tap(tech.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Sổ tay'), findsNothing);
    final all = find.widgetWithText(ChoiceChip, 'Tất cả');
    await tester.tap(all.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Sổ tay'), findsOneWidget);

    final search = find.byKey(const ValueKey('market-local-search'));
    await tester.enterText(search, 'không có kết quả');
    await tester.pumpAndSettle();
    expect(find.text('Chưa có sản phẩm phù hợp'), findsOneWidget);
    expect(find.text('Sổ tay'), findsNothing);
    await tester.enterText(search, '');
    await tester.pumpAndSettle();
    expect(find.text('Sổ tay'), findsOneWidget);
    expect(api.calls, [
      ('GET', '/api/marketplace/products'),
      ('GET', '/api/marketplace/cart'),
      ('GET', '/api/marketplace/orders'),
      ('GET', '/api/marketplace/products/mine'),
    ]);
    expect(tester.takeException(), isNull);
  });
}
