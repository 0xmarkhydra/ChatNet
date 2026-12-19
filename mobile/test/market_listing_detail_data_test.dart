import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/market/presentation/market_screen.dart';

void main() {
  for (final demo in [false, true]) {
    testWidgets('MK-01 detail only shows illustrative claims in demo: $demo', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: MarketProductDetailScreen(
            api: demo ? DemoApi() : Api(),
            product: const {
              'id': 81,
              'sellerId': 9,
              'sellerName': 'Nhà sách mẫu',
              'title': 'Sổ tay của người bán',
              'description': 'Tài liệu thử',
              'priceAmount': 32000,
              'priceUnit': 'VND',
              'stock': 3,
            },
            allProducts: const [],
            onAddToCart: () => fail('Do not add to cart'),
            onBuyNow: () => fail('Do not start checkout'),
            onChatSeller: () => fail('Do not start chat'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final hero = find.byWidgetPredicate(
        (w) =>
            w is Image &&
            w.image is AssetImage &&
            (w.image as AssetImage).assetName ==
                'assets/market-detail-hero.png',
      );
      expect(hero, demo ? findsOneWidget : findsNothing);
      if (!demo) {
        expect(find.text('Ảnh sản phẩm chưa khả dụng'), findsOneWidget);
        expect(find.byTooltip('Chia sẻ'), findsNothing);
        expect(find.byTooltip('Yêu thích'), findsNothing);
      }
      expect(find.text('Mới 99%'), demo ? findsOneWidget : findsNothing);
      expect(
        find.textContaining('Quận 1, TP.HCM'),
        demo ? findsOneWidget : findsNothing,
      );
      expect(
        find.textContaining('34 đánh giá'),
        demo ? findsOneWidget : findsNothing,
      );
      expect(find.text('Sổ tay của người bán'), findsOneWidget);
      expect(find.text('32.000đ'), findsOneWidget);
      expect(find.text('Nhà sách mẫu'), findsOneWidget);
      expect(find.text('Còn lại: 3'), findsOneWidget);
      expect(find.byKey(const ValueKey('detail-add-cart')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
