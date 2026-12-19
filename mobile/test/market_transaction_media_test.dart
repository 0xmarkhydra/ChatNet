import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/market_screen.dart';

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
      ('GET', '/api/marketplace/cart') => {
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

void main() {
  for (final demo in [false, true]) {
    for (final section in [MarketSection.cart, MarketSection.orders]) {
      testWidgets('MK-01 transaction art (demo: $demo, section: $section)', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final api = _TransactionBrowseFixture(demo);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MarketScreen(api: api, initialSection: section),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final sample = find.byWidgetPredicate(
          (w) =>
              w is Image &&
              w.image is AssetImage &&
              (w.image as AssetImage).assetName.startsWith('assets/market-'),
        );
        expect(sample, demo ? findsOneWidget : findsNothing);
        if (!demo) {
          expect(
            find.byKey(const ValueKey('market-item-photo-placeholder')),
            findsOneWidget,
          );
        }
        expect(find.text('32.000đ'), findsWidgets);
        expect(api.calls.length, 4);
        expect(api.calls.every((call) => call.$1 == 'GET'), isTrue);
      });
    }
  }
}
