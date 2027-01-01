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

class _TransactionBrowseFixture extends Api {
  _TransactionBrowseFixture(this.demo);
  final bool demo;
  final calls = <(String, String)>[];

  @override
  bool get isDemo => demo;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    calls.add((method, path));
    return switch ((method, path)) {
      ('GET', '/api/marketplace/products') => {'products': const []},
      ('GET', '/api/marketplace/products/mine') => {'products': const []},
      (
        'GET',
        '/api/marketplace/orders/seller?status=pending_confirmation&limit=50',
      ) =>
        {'orders': const []},
      ('GET', '/api/marketplace/cart?limit=200&versioned=1') => {
        'items': [
          {
            'id': 81,
            'sellerId': 9,
            'title': 'Sổ tay',
            'priceAmount': 32000,
            'priceUnit': 'VND',
            'quantity': 1,
          },
        ],
      },
      ('GET', '/api/marketplace/orders') => {
        'orders': [
          {
            'id': 41,
            'sellerId': 9,
            'status': 'awaiting_payment_configuration',
            'amountTotal': 32000,
            'priceUnit': 'VND',
            'createdAt': '2026-12-18T12:00:00Z',
          },
        ],
      },
      _ => throw StateError('Fixture must browse without any writes'),
    };
  }
}

Finder _sampleArtwork() => find.byWidgetPredicate(
  (widget) =>
      widget is Image &&
      widget.image is AssetImage &&
      (widget.image as AssetImage).assetName.startsWith('assets/market-'),
);

void main() {
  for (final demo in [false, true]) {
    testWidgets('catalog card artwork is honest (demo: $demo)', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _MarketBrowseFixture(demo: demo);
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MarketScreen(api: api)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sổ tay'), findsOneWidget);
      expect(_sampleArtwork(), demo ? findsOneWidget : findsNothing);
      expect(
        find.text('Ảnh sản phẩm chưa khả dụng'),
        demo ? findsNothing : findsOneWidget,
      );
      expect(api.calls.every((r) => r.$1 == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('detail hero is illustrative only in demo: $demo', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _MarketBrowseFixture(demo: demo);
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: MarketProductDetailScreen(
            api: api,
            product: const {
              'id': 81,
              'title': 'Sổ tay',
              'priceAmount': 32000,
              'priceUnit': 'VND',
              'stock': 3,
            },
            allProducts: const [],
            onAddToCart: () => fail('must not add'),
            onBuyNow: () => fail('must not start checkout'),
            onChatSeller: () => fail('must not start chat'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sổ tay'), findsOneWidget);
      expect(_sampleArtwork(), demo ? findsOneWidget : findsNothing);
      expect(
        find.text('Ảnh sản phẩm chưa khả dụng'),
        demo ? findsNothing : findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('draft photos are not offered outside demo: $demo', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _MarketBrowseFixture(demo: demo);
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MarketScreen(api: api, initialSection: MarketSection.sell),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(_sampleArtwork(), demo ? findsWidgets : findsNothing);
      expect(
        find.byKey(const ValueKey('sell-add-photo')),
        demo ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Tải ảnh hoặc video chưa được hỗ trợ.'),
        demo ? findsNothing : findsOneWidget,
      );
      expect(api.calls.every((r) => r.$1 == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    });

    for (final section in [MarketSection.cart, MarketSection.orders]) {
      testWidgets('transaction image is honest in $section (demo: $demo)', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final api = _TransactionBrowseFixture(demo);
        addTearDown(api.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MarketScreen(api: api, initialSection: section),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(_sampleArtwork(), demo ? findsOneWidget : findsNothing);
        expect(
          find.byKey(const ValueKey('market-item-photo-placeholder')),
          demo ? findsNothing : findsOneWidget,
        );
        expect(api.calls.every((r) => r.$1 == 'GET'), isTrue);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
