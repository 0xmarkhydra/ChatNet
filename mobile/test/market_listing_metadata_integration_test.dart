import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/features/market/presentation/market_screen.dart';
import 'package:soco/localization.dart';

class _ListingMetadataFixture extends Api {
  _ListingMetadataFixture(this.isSample);
  final bool isSample;
  @override
  bool get isDemo => isSample;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async =>
      throw StateError('Listing metadata display requires no request');
}

const _product = <String, dynamic>{
  'id': 81,
  'sellerId': 9,
  'sellerName': 'Nhà sách mẫu',
  'title': 'Sổ tay',
  'description': 'Sổ giấy',
  'priceAmount': 32000,
  'priceUnit': 'VND',
  'stock': 3,
};

Widget _app(Widget home) => UiTranslations(
  messages: const {
    'market.condition': 'Mới 99%',
    'market.demoLocation': 'Quận 1 · Đăng 2 giờ trước',
    'market.messageOwner': 'Nhắn chủ shop',
    'market.followShop': 'Theo dõi shop',
    'ui.share': 'Chia sẻ',
    'ui.favorite': 'Yêu thích',
  },
  child: MaterialApp(home: home),
);

void main() {
  for (final demo in [false, true]) {
    testWidgets('detail only shows sample listing claims in demo: $demo', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _ListingMetadataFixture(demo);
      addTearDown(api.dispose);
      await tester.pumpWidget(
        _app(
          MarketProductDetailScreen(
            api: api,
            product: _product,
            allProducts: const [_product],
            onAddToCart: () => fail('must not add to cart'),
            onBuyNow: () => fail('must not create order'),
            onChatSeller: () => fail('must not open chat automatically'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final target = demo ? findsOneWidget : findsNothing;
      expect(find.text('Mới 99%'), target);
      expect(find.textContaining('Quận 1'), target);
      expect(find.textContaining('34 đánh giá'), target);
      expect(find.byTooltip('Chia sẻ'), target);
      expect(find.byTooltip('Yêu thích'), target);
      expect(find.text('Sổ tay'), findsOneWidget);
      expect(find.text('32.000đ'), findsOneWidget);
      expect(find.text('Nhà sách mẫu'), findsOneWidget);
      expect(find.byKey(const ValueKey('detail-add-cart')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shop shows only supported real seller metadata: $demo', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _ListingMetadataFixture(demo);
      addTearDown(api.dispose);
      var chats = 0;
      await tester.pumpWidget(
        _app(
          MarketShopScreen(
            api: api,
            sellerName: 'Nhà sách mẫu',
            sellerId: 9,
            products: const [_product],
            onChatSeller: () => chats++,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final target = demo ? findsOneWidget : findsNothing;
      expect(find.textContaining('34 đánh giá'), target);
      expect(find.text('98%'), target);
      expect(find.text('42'), target);
      expect(find.text('Theo dõi shop'), target);
      expect(find.text('Sản phẩm'), demo ? findsNothing : findsOneWidget);
      expect(find.text('Nhà sách mẫu'), findsWidgets);
      final chat = find.widgetWithText(OutlinedButton, 'Nhắn chủ shop');
      expect(chat.hitTestable(), findsOneWidget);
      expect(chats, 0);
      await tester.tap(chat);
      expect(chats, 1);
      expect(tester.takeException(), isNull);
    });
  }
}
