import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/features/market/presentation/market_screen.dart';

class _MarketBrowseFixture extends Api {
  _MarketBrowseFixture({this.demo = false});

  final bool demo;

  @override
  bool get isDemo => demo;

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
            if (demo) 'category': 'Đời sống',
            'sellerId': 99,
            'priceAmount': 32000,
            'priceUnit': 'VND',
            'stock': 5,
            'status': 'active',
          },
        ],
      },
      ('GET', '/api/marketplace/cart?limit=200&versioned=1') => {
        'items': const [],
      },
      ('GET', '/api/marketplace/orders') => {'orders': const []},
      ('GET', '/api/marketplace/products/mine') => {'products': const []},
      (
        'GET',
        '/api/marketplace/orders/seller?status=pending_confirmation&limit=50',
      ) =>
        {'orders': const []},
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
    addTearDown(api.dispose);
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

    expect(find.widgetWithText(ChoiceChip, 'Công nghệ'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, 'Đời sống'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, 'Thiết kế'), findsNothing);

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
      ('GET', '/api/marketplace/cart?limit=200&versioned=1'),
      ('GET', '/api/marketplace/orders'),
      ('GET', '/api/marketplace/products/mine'),
      (
        'GET',
        '/api/marketplace/orders/seller?status=pending_confirmation&limit=50',
      ),
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('MK-01 demo still supports sample categories', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _MarketBrowseFixture(demo: true);
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MarketScreen(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sổ tay'), findsOneWidget);
    final tech = find.widgetWithText(ChoiceChip, 'Công nghệ');
    expect(tech.hitTestable(), findsOneWidget);
    await tester.tap(tech);
    await tester.pumpAndSettle();
    expect(find.text('Sổ tay'), findsNothing);
    final life = find.widgetWithText(ChoiceChip, 'Đời sống');
    // The category row scrolls sideways on narrow screens.
    await tester.ensureVisible(life);
    await tester.pumpAndSettle();
    expect(life.hitTestable(), findsOneWidget);
    await tester.tap(life);
    await tester.pumpAndSettle();
    expect(find.text('Sổ tay'), findsOneWidget);
    expect(api.calls.every((call) => call.$1 == 'GET'), isTrue);
    expect(tester.takeException(), isNull);
  });
}
