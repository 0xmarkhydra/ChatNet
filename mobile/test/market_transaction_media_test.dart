import 'package:soco/core/widgets/app_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/features/market/market.dart';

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

class _MarketActionFailureFixture extends _TransactionBrowseFixture {
  _MarketActionFailureFixture() : super(false);
  final writes = <(String, String, Json?)>[];
  static const diagnostic = 'fixture market private diagnostic';

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method != 'GET') {
      writes.add((method, path, body));
      throw const ApiError(diagnostic, 503);
    }
    if (path == '/api/marketplace/products' ||
        path == '/api/marketplace/products/mine') {
      calls.add((method, path));
      final mine = path.endsWith('/mine');
      return {
        'products': [
          {
            'id': mine ? 82 : 81,
            'sellerId': 9,
            'title': mine ? 'Nháp fixture' : 'Sổ tay',
            'description': 'Sổ giấy',
            'priceAmount': 32000,
            'priceUnit': 'VND',
            'stock': 5,
            'status': mine ? 'draft' : 'active',
          },
        ],
      };
    }
    final response = await super.request(method, path, body);
    if (path == '/api/marketplace/cart?limit=200&versioned=1') {
      final data = object(response);
      final items = objects(data['items']);
      return {
        ...data,
        'items': [
          for (final item in items) {...item, 'sellerUsername': 'fixture-shop'},
        ],
      };
    }
    return response;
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
        expect(api.calls.length, 5);
        expect(api.calls.every((call) => call.$1 == 'GET'), isTrue);
      });
    }
  }

  for (final (action, section, method, path, message) in [
    (
      'add',
      MarketSection.products,
      'PUT',
      '/api/marketplace/cart/81',
      'Không thể thêm vào giỏ.',
    ),
    (
      'clear',
      MarketSection.cart,
      'DELETE',
      '/api/marketplace/cart/81',
      'Không xóa được giỏ hàng.',
    ),
    (
      'quantity',
      MarketSection.cart,
      'PUT',
      '/api/marketplace/cart/81',
      'Không cập nhật được số lượng.',
    ),
    (
      'order',
      MarketSection.cart,
      'POST',
      '/api/marketplace/orders',
      'Chưa xác nhận được đơn kiểm thử.',
    ),
    (
      'draft',
      MarketSection.sell,
      'POST',
      '/api/marketplace/products',
      'Chưa xác nhận được bản nháp.',
    ),
    (
      'publish',
      MarketSection.sell,
      'POST',
      '/api/marketplace/products/82/publish',
      'Chưa xác nhận được việc đăng bán.',
    ),
    (
      'chat',
      MarketSection.cart,
      'POST',
      '/api/conversations/direct',
      'Không thể mở chat với shop.',
    ),
  ]) {
    testWidgets('MK-01 $action failure is readable and does not retry', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _MarketActionFailureFixture();
      addTearDown(api.dispose);
      var chats = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MarketScreen(
              api: api,
              initialSection: section,
              onOpenConversation: (_) => chats++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final nt = find.byKey(const ValueKey('sell-title'));
      final nd = find.byKey(const ValueKey('sell-description'));
      final np = find.byKey(const ValueKey('sell-price'));
      final sell = find.byKey(const ValueKey('market-sell-view'));
      final sellScroll = find
          .descendant(of: sell, matching: find.byType(Scrollable))
          .first;
      if (action == 'draft') {
        for (final (field, value) in [
          (nt, 'Nháp kiểm thử'),
          (nd, 'Mô tả kiểm thử'),
          (np, '42000'),
        ]) {
          await tester.scrollUntilVisible(field, 160, scrollable: sellScroll);
          await tester.enterText(field, value);
          await tester.pumpAndSettle();
        }
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
      }

      final control = switch (action) {
        'add' => find.byKey(const ValueKey('market-card-cart-81')),
        'clear' => find.byKey(const ValueKey('market-cart-clear')),
        'quantity' => find.byIcon(LucideIcons.plus),
        'order' => find.byKey(const ValueKey('market-checkout-9')),
        'draft' => find.byKey(const ValueKey('sell-create-draft')),
        'publish' => find.widgetWithText(TextButton, 'Đăng bán'),
        _ => find.widgetWithText(TextButton, 'Nhắn shop'),
      };
      if (section == MarketSection.sell) {
        await tester.scrollUntilVisible(control, 160, scrollable: sellScroll);
      }
      await Scrollable.ensureVisible(tester.element(control), alignment: .5);
      await tester.pumpAndSettle();
      expect(control.hitTestable(), findsOneWidget);
      await tester.tap(control);
      await tester.pumpAndSettle();

      expect(api.writes.map((entry) => (entry.$1, entry.$2)), [(method, path)]);
      expect(find.text(message), findsOneWidget);
      expect(
        find.textContaining(_MarketActionFailureFixture.diagnostic),
        findsNothing,
      );
      expect(chats, 0);
      if (action == 'quantity') {
        expect(api.writes.single.$3, {'quantity': 2});
      }
      if (action == 'order') {
        expect(find.byKey(const ValueKey('market-cart-list')), findsOneWidget);
        expect(find.byKey(const ValueKey('market-orders-list')), findsNothing);
        expect(api.writes.single.$3?['sellerId'], 9);
      }
      if (action == 'draft') {
        expect(api.writes.single.$3?['title'], 'Nháp kiểm thử');
        expect(api.writes.single.$3?['description'], 'Mô tả kiểm thử');
        expect(api.writes.single.$3?['priceAmount'], 42000);
        await tester.scrollUntilVisible(nt, -160, scrollable: sellScroll);
        expect(tester.widget<TextField>(nt).controller?.text, 'Nháp kiểm thử');
      }
      expect(tester.takeException(), isNull);
    });
  }
}
