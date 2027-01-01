import 'package:soco/core/theme/sovo_palette.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/localization.dart';
import 'package:soco/features/market/market.dart';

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
      ('GET', '/api/marketplace/orders/seller?status=confirmed&limit=50') => {
        'orders': const [],
      },
      _ => throw StateError('Fixture must browse without writing'),
    };
  }
}

class _RetryMarketFixture extends _MarketBrowseFixture {
  bool failCatalog = true;
  static const marker = 'fixture-internal-db-error';

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (failCatalog && method == 'GET' && path == '/api/marketplace/products') {
      calls.add((method, path));
      return Future.error(const ApiError(marker, 503));
    }
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets('DM-06 seller OLED uses real catalog data without demo claims', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _MarketBrowseFixture();
    addTearDown(api.dispose);
    await tester.pumpWidget(
      UiTranslations(
        locale: 'en',
        messages: const {},
        child: MaterialApp(
          theme: buildSocoDarkTheme(),
          home: Scaffold(body: MarketScreen(api: api)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sổ tay'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View shop'));
    await tester.pumpAndSettle();
    final shop = find.byKey(const ValueKey('market-shop-canvas'));
    expect(tester.widget<Scaffold>(shop).backgroundColor, SovoDark.bg);
    expect(
      find.byKey(const ValueKey('market-shop-seller-panel')),
      findsOneWidget,
    );
    expect(find.text('Theo dõi shop'), findsNothing);
    expect(find.textContaining('4,9'), findsNothing);
    expect(find.text('Product photo unavailable'), findsOneWidget);
    Navigator.of(tester.element(shop)).pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('market-detail-canvas')), findsOneWidget);
    expect(api.calls.every((c) => c.$1 == 'GET'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DM-06 opens a read-only OLED product detail', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _MarketBrowseFixture();
    addTearDown(api.dispose);
    await tester.pumpWidget(
      UiTranslations(
        locale: 'en',
        messages: const {},
        child: MaterialApp(
          theme: buildSocoDarkTheme(),
          home: Scaffold(body: MarketScreen(api: api)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sổ tay'));
    await tester.pumpAndSettle();
    final detail = find.byKey(const ValueKey('market-detail-canvas'));
    expect(tester.widget<Scaffold>(detail).backgroundColor, SovoDark.bg);
    final photo = find.byKey(const ValueKey('market-detail-photo-placeholder'));
    expect(tester.widget<ColoredBox>(photo).color, SovoDark.surface2);
    expect(find.text('Product photo unavailable'), findsOneWidget);
    final actions = find.byKey(const ValueKey('market-detail-actions-surface'));
    expect(
      (tester.widget<Container>(actions).decoration! as BoxDecoration).color,
      SovoDark.surface,
    );
    expect(
      find.byKey(const ValueKey('detail-add-cart')).hitTestable(),
      findsOneWidget,
    );
    Navigator.of(tester.element(detail)).pop();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('market-card-surface-81')),
      findsOneWidget,
    );
    expect(api.calls.every((c) => c.$1 == 'GET'), isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets('DM-06 catalog preserves its surfaces (dark=$dark)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _MarketBrowseFixture();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        UiTranslations(
          locale: 'en',
          messages: const {},
          child: MaterialApp(
            theme: dark ? buildSocoDarkTheme() : ThemeData.light(),
            home: Scaffold(body: MarketScreen(api: api)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final card = find.byKey(const ValueKey('market-card-surface-81'));
      final surface =
          tester.widget<Container>(card).decoration! as BoxDecoration;
      expect(surface.color, dark ? SovoDark.surface : Colors.white);
      if (dark) {
        expect((surface.border! as Border).top.color, SovoDark.line);
        final text = tester.widget<Text>(
          find.descendant(of: card, matching: find.text('Sổ tay')),
        );
        expect(text.style!.color, SovoDark.text);
        final price = tester.widget<Text>(
          find.descendant(of: card, matching: find.textContaining('32')),
        );
        expect(price.style!.color, SovoDark.accent);
      }
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('Product photo unavailable'), findsOneWidget);
      expect(api.calls.every((call) => call.$1 == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (locale, heading, retry, stock) in [
    (
      'en',
      'Sovo Market is temporarily unavailable',
      'Try again',
      'In stock: 5',
    ),
    ('zh', 'Sovo 市集暂时不可用', '重试', '库存：5'),
    ('ja', 'Sovo マーケットは一時的に利用できません', '再試行', '在庫：5'),
    ('ko', 'Sovo 마켓을 일시적으로 이용할 수 없습니다', '다시 시도', '남은 수량: 5'),
  ]) {
    testWidgets('MK-02 market retry and stock follow $locale', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _RetryMarketFixture();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        UiTranslations(
          locale: locale,
          messages: const {},
          child: MaterialApp(
            home: Scaffold(body: MarketScreen(api: api)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(heading), findsOneWidget);
      expect(find.textContaining(_RetryMarketFixture.marker), findsNothing);
      api.failCatalog = false;
      await tester.tap(find.widgetWithText(FilledButton, retry));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sổ tay'));
      await tester.pumpAndSettle();
      expect(find.text(stock), findsOneWidget);
      expect(
        api.calls.where((call) => call.$2 == '/api/marketplace/products'),
        hasLength(2),
      );
      expect(api.calls.every((call) => call.$1 == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    });
  }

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
    await tester.ensureVisible(life);
    await tester.pumpAndSettle();
    expect(life.hitTestable(), findsOneWidget);
    await tester.tap(life);
    await tester.pumpAndSettle();
    expect(find.text('Sổ tay'), findsOneWidget);
    expect(api.calls.every((call) => call.$1 == 'GET'), isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final demo in [false, true]) {
    testWidgets('MK-01 card only shows sample photos in demo: $demo', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _MarketBrowseFixture(demo: demo);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MarketScreen(api: api)),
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
        expect(find.text('Ảnh sản phẩm chưa khả dụng'), findsOneWidget);
      }
      expect(find.text('Sổ tay'), findsOneWidget);
      expect(find.byKey(const ValueKey('market-card-cart-81')), findsOneWidget);
      expect(api.calls.length, 5);
      expect(api.calls.every((call) => call.$1 == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('MK-01 seller grid also uses the neutral photo state', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _MarketBrowseFixture();
    await tester.pumpWidget(
      MaterialApp(
        home: MarketShopScreen(
          api: api,
          sellerName: 'Nhà sách mẫu',
          products: const [
            {
              'id': 81,
              'title': 'Sổ tay',
              'priceAmount': 32000,
              'priceUnit': 'VND',
            },
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final product = find.text('Sổ tay');
    await tester.scrollUntilVisible(
      product,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(product, findsOneWidget);
    expect(find.text('Ảnh sản phẩm chưa khả dụng'), findsOneWidget);
    expect(api.calls, isEmpty);
  });

  testWidgets('MK-01 real seller only shows supported data and actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _MarketBrowseFixture();
    var chats = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: MarketShopScreen(
          api: api,
          sellerName: 'Nhà sách mẫu',
          products: const [
            {
              'id': 81,
              'title': 'Sổ tay',
              'priceAmount': 32000,
              'priceUnit': 'VND',
            },
          ],
          onChatSeller: () => chats++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (final claim in [
      '34 đánh giá',
      '98%',
      'Đã bán',
      'Theo dõi shop',
      'Đánh giá (26)',
    ]) {
      expect(find.textContaining(claim), findsNothing);
    }
    expect(find.text('Nhà sách mẫu'), findsOneWidget);
    final chat = find.widgetWithText(OutlinedButton, 'Nhắn chủ shop');
    expect(chat.hitTestable(), findsOneWidget);
    await tester.tap(chat);
    expect(chats, 1);
    await tester.scrollUntilVisible(
      find.text('Sổ tay'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Sổ tay'), findsOneWidget);
    expect(api.calls, isEmpty);
  });

  testWidgets('MK-01 demo shop still shows the illustrative seller panel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _MarketBrowseFixture(demo: true);
    await tester.pumpWidget(
      MaterialApp(
        home: MarketShopScreen(api: api, sellerName: 'Gian hàng minh họa'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('34 đánh giá'), findsOneWidget);
    expect(find.text('98%'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Theo dõi shop'), findsOneWidget);
    expect(api.calls, isEmpty);
    expect(tester.takeException(), isNull);
  });

  for (final demo in [false, true]) {
    testWidgets('MK-02 manual draft does not imply uploads (demo: $demo)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _MarketBrowseFixture(demo: demo);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MarketScreen(api: api, initialSection: MarketSection.sell),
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
      expect(sample, demo ? findsNWidgets(3) : findsNothing);
      if (!demo) {
        expect(find.byKey(const ValueKey('sell-add-photo')), findsNothing);
        expect(
          find.text('Tải ảnh hoặc video chưa được hỗ trợ.'),
          findsOneWidget,
        );
      }
      final title = find.byKey(const ValueKey('sell-title'));
      await tester.ensureVisible(title);
      await tester.enterText(title, 'Bản nháp thử');
      await tester.pumpAndSettle();
      expect(find.text('Bản nháp thử'), findsOneWidget);
      expect(api.calls.length, 6);
      expect(api.calls.last, (
        'GET',
        '/api/marketplace/orders/seller?status=confirmed&limit=50',
      ));
      expect(api.calls.every((call) => call.$1 == 'GET'), isTrue);
    });
  }

  testWidgets('MK-01 catalog shows a safe retry error and recovers', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _RetryMarketFixture();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MarketScreen(api: api)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining(_RetryMarketFixture.marker), findsNothing);
    expect(
      find.text('Không tải được Chợ Sovo. Vui lòng thử lại.'),
      findsOneWidget,
    );
    expect(find.text('Sổ tay'), findsNothing);
    final retry = find.widgetWithText(FilledButton, 'Thử lại');
    expect(retry.hitTestable(), findsOneWidget);
    api.failCatalog = false;
    await tester.tap(retry);
    await tester.pumpAndSettle();

    expect(find.text('Sổ tay'), findsOneWidget);
    expect(retry, findsNothing);
    expect(
      api.calls.where((call) => call.$2 == '/api/marketplace/products'),
      hasLength(2),
    );
    expect(api.calls.every((call) => call.$1 == 'GET'), isTrue);
  });
}
