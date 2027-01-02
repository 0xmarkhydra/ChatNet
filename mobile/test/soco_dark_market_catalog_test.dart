import 'package:soco/core/theme/sovo_palette.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/core/widgets/sovo_card.dart';
import 'package:soco/features/market/market.dart';
import 'package:soco/theme.dart';

class _CatalogFixture extends Api {
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method != 'GET') {
      throw StateError('Writes are not part of this fixture.');
    }
    if (path == '/api/marketplace/products') {
      return {
        'products': [
          {
            'id': 1,
            'title': 'Fixture product',
            'sellerName': 'Fixture seller',
            'priceAmount': 100000,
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
    throw StateError('Unexpected fixture endpoint.');
  }
}

void main() {
  for (final dark in [false, true]) {
    testWidgets('DM-06 Market catalog search colors and result, dark: $dark', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? buildSocoDarkTheme() : buildSocoTheme(),
          home: Scaffold(body: MarketScreen(api: _CatalogFixture())),
        ),
      );
      await tester.pumpAndSettle();
      final nav = tester.widget<SovoSegmented<MarketSection>>(
        find.byKey(const ValueKey('market-sub-nav')),
      );
      expect(nav.value, MarketSection.products);
      final productTab = find.byKey(const ValueKey('market-tab-products'));
      expect(productTab.hitTestable(), findsOneWidget);
      final search = find.byKey(const ValueKey('market-local-search'));
      final field = tester.widget<TextField>(search);
      expect(
        field.decoration!.fillColor,
        dark ? SovoDark.surface : Colors.white,
      );
      expect(find.text('Fixture product'), findsOneWidget);
      await tester.enterText(search, 'absent');
      await tester.pumpAndSettle();
      expect(find.text('Fixture product'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
