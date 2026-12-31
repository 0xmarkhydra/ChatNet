import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/features/market/presentation/market_screen.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/localization.dart';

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

class _MutableCheckoutFixture extends _MarketActionFailureFixture {
  int quantity = 1;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'PUT' && path == '/api/marketplace/cart/81') {
      quantity = body!['quantity'] as int;
      writes.add((method, path, body));
      return {'quantity': quantity};
    }
    final result = await super.request(method, path, body);
    if (method == 'GET' &&
        path == '/api/marketplace/cart?limit=200&versioned=1') {
      return {
        'items': [
          for (final item in objects(object(result)['items']))
            {...item, 'quantity': quantity},
        ],
      };
    }
    return result;
  }
}

class _RejectedCheckoutFixture extends _MutableCheckoutFixture {
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/api/marketplace/orders') {
      writes.add((method, path, body));
      if (writes.where((row) => row.$1 == 'POST').length == 1) {
        quantity = 2;
        throw const ApiError('cart changed', 409);
      }
      return {'id': 41};
    }
    return super.request(method, path, body);
  }
}

const _pagedCartFirst = '/api/marketplace/cart?limit=200&versioned=1';
const _pagedCartNext = 'page/200';

class _PagedCartFixture extends Api {
  final deleted = <int>[];
  final writes = <String>[];
  final pageReads = <String>[];
  final rows = List<Json>.generate(
    201,
    (index) => {
      'id': index + 1,
      'sellerId': 9,
      'title': 'Fixture ${index + 1}',
      'quantity': 1,
      'priceAmount': 10,
      'priceUnit': 'VND',
    },
  );
  Completer<Json>? second;
  bool failSecond = false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'DELETE' && path.startsWith('/api/marketplace/cart/')) {
      writes.add(path);
      final id = int.parse(path.split('/').last);
      deleted.add(id);
      rows.removeWhere((row) => row['id'] == id);
      return {};
    }
    if (method != 'GET') {
      writes.add(path);
      throw StateError('Unexpected write');
    }
    if (path == _pagedCartFirst) {
      pageReads.add(path);
      return {
        'items': rows.take(200).toList(),
        'nextCursor': rows.length > 200 ? _pagedCartNext : null,
        'cartVersion': rows.isEmpty ? 'empty' : 'stable',
      };
    }
    if (path ==
        '$_pagedCartFirst&cursor=${Uri.encodeComponent(_pagedCartNext)}') {
      pageReads.add(path);
      if (failSecond) throw const ApiError('fixture page failed', 503);
      if (second != null) return second!.future;
      return {
        'items': rows.skip(200).toList(),
        'nextCursor': null,
        'cartVersion': 'stable',
      };
    }
    if (path.startsWith('/api/marketplace/products')) return {'products': []};
    if (path.startsWith('/api/marketplace/orders')) return {'orders': []};
    throw StateError('Unexpected read: $path');
  }
}

Future<void> _openPagedCart(WidgetTester tester, _PagedCartFixture api) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(api.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MarketScreen(api: api, initialSection: MarketSection.cart),
      ),
    ),
  );
}

void main() {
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
          home: UiTranslations(
            messages: const {
              'market.messageShop': 'Nhắn shop',
              'market.publish': 'Đăng bán',
            },
            child: Scaffold(
              body: MarketScreen(
                api: api,
                initialSection: section,
                onOpenConversation: (_) => chats++,
              ),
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

  testWidgets(
    'explicit retry of an unconfirmed checkout keeps the original key',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _MarketActionFailureFixture();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MarketScreen(api: api, initialSection: MarketSection.cart),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final checkout = find.byKey(const ValueKey('market-checkout-9'));
      await tester.ensureVisible(checkout);
      await tester.pumpAndSettle();
      expect(checkout.hitTestable(), findsOneWidget);
      await tester.tap(checkout);
      await tester.pumpAndSettle();
      expect(api.writes, hasLength(1));
      expect(api.writes.single.$3?['sellerId'], 9);
      final key = api.writes.single.$3?['idempotencyKey'];
      expect(key, isA<String>());
      expect((key as String).isNotEmpty, isTrue);
      // Ensure wall-clock key generation cannot accidentally reproduce the same
      // millisecond. This is an explicit user retry, not a background retry.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.ensureVisible(checkout);
      await tester.pumpAndSettle();
      expect(checkout.hitTestable(), findsOneWidget);
      await tester.tap(checkout);
      await tester.pumpAndSettle();
      expect(api.writes, hasLength(2));
      expect(api.writes.map((row) => (row.$1, row.$2)), [
        ('POST', '/api/marketplace/orders'),
        ('POST', '/api/marketplace/orders'),
      ]);
      expect(api.writes.last.$3?['sellerId'], 9);
      expect(api.writes.last.$3?['idempotencyKey'], key);
      expect(find.byKey(const ValueKey('market-cart-list')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (locale, message) in [
    (
      'vi',
      'Đơn trước chưa được xác nhận. Hãy kiểm tra Đơn hàng và khôi phục giỏ ban đầu trước khi thử lại.',
    ),
    (
      'en',
      'The previous order is unconfirmed. Check Orders and restore the original cart before retrying.',
    ),
    ('zh', '上一笔订单尚未确认。请查看订单，并恢复原购物车后再试。'),
    ('ja', '前回の注文は未確認です。注文履歴を確認し、元のカートに戻してから再試行してください。'),
    ('ko', '이전 주문이 확인되지 않았습니다. 주문 내역을 확인하고 원래 장바구니로 복원한 후 다시 시도하세요.'),
  ]) {
    testWidgets(
      'changed cart is blocked until the unconfirmed checkout is reconciled ($locale)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final api = _MutableCheckoutFixture();
        addTearDown(api.dispose);
        await tester.pumpWidget(
          UiTranslations(
            locale: locale,
            messages: const {},
            child: MaterialApp(
              home: Scaffold(
                body: MarketScreen(
                  api: api,
                  initialSection: MarketSection.cart,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final checkout = find.byKey(const ValueKey('market-checkout-9'));
        await tester.ensureVisible(checkout);
        await tester.pumpAndSettle();
        await tester.tap(checkout);
        await tester.pumpAndSettle();
        expect(api.writes.where((row) => row.$1 == 'POST'), hasLength(1));
        await tester.pump(const Duration(seconds: 5));
        final plus = find.byIcon(LucideIcons.plus);
        await tester.ensureVisible(plus);
        await tester.pumpAndSettle();
        await tester.tap(plus);
        await tester.pumpAndSettle();
        expect(api.quantity, 2);
        await tester.ensureVisible(checkout);
        await tester.pumpAndSettle();
        await tester.tap(checkout);
        await tester.pumpAndSettle();
        expect(api.writes.where((row) => row.$1 == 'POST'), hasLength(1));
        expect(find.text(message), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'confirmed checkout rejection refreshes cart and permits explicit new key',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _RejectedCheckoutFixture();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MarketScreen(api: api, initialSection: MarketSection.cart),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final checkout = find.byKey(const ValueKey('market-checkout-9'));
      await tester.ensureVisible(checkout);
      await tester.tap(checkout);
      await tester.pumpAndSettle();
      expect(api.writes, hasLength(1));
      expect(
        api.calls.where(
          (row) =>
              row == ('GET', '/api/marketplace/cart?limit=200&versioned=1'),
        ),
        hasLength(2),
      );
      expect(
        find.text(
          'Đơn bị từ chối. Kiểm tra giỏ hàng đã cập nhật trước khi thử lại.',
        ),
        findsOneWidget,
      );
      final rejected = api.writes.single.$3?['idempotencyKey'];
      await tester.pump(const Duration(seconds: 5));
      await tester.ensureVisible(checkout);
      await tester.tap(checkout);
      await tester.pumpAndSettle();
      expect(api.writes, hasLength(2));
      expect(api.writes.last.$3?['idempotencyKey'], isNot(rejected));
      expect(find.byKey(const ValueKey('market-orders-list')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('bulk clear covers all 201 rows, only after complete cart load', (
    tester,
  ) async {
    final api = _PagedCartFixture();
    await _openPagedCart(tester, api);
    await tester.pumpAndSettle();
    expect(api.pageReads, [
      _pagedCartFirst,
      '$_pagedCartFirst&cursor=${Uri.encodeComponent(_pagedCartNext)}',
    ]);
    final clear = find.byKey(const ValueKey('market-cart-clear'));
    await tester.ensureVisible(clear);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(api.deleted, List.generate(201, (i) => i + 1));
    expect(api.rows, isEmpty);
    expect(find.byKey(const ValueKey('market-checkout-9')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed second page never exposes checkout or clear controls', (
    tester,
  ) async {
    final api = _PagedCartFixture()..failSecond = true;
    await _openPagedCart(tester, api);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('market-checkout-9')), findsNothing);
    expect(find.byKey(const ValueKey('market-cart-clear')), findsNothing);
    expect(api.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('loading continuation does not expose partial cart controls', (
    tester,
  ) async {
    final api = _PagedCartFixture()..second = Completer<Json>();
    await _openPagedCart(tester, api);
    await tester.pump();
    expect(api.pageReads, [
      _pagedCartFirst,
      '$_pagedCartFirst&cursor=${Uri.encodeComponent(_pagedCartNext)}',
    ]);
    expect(find.byKey(const ValueKey('market-checkout-9')), findsNothing);
    expect(find.byKey(const ValueKey('market-cart-clear')), findsNothing);
    expect(api.writes, isEmpty);
    api.second!.complete({
      'items': api.rows.skip(200).toList(),
      'nextCursor': null,
      'cartVersion': 'stable',
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('market-checkout-9')), findsOneWidget);
    expect(find.byKey(const ValueKey('market-cart-clear')), findsOneWidget);
  });
}
