import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/features/market/data/market_read_repository.dart';

const pendingPath =
    '/api/marketplace/orders/seller?status=pending_confirmation&limit=50';
const confirmedPath =
    '/api/marketplace/orders/seller?status=confirmed&limit=50';
const baseReads = [
  '/api/marketplace/products',
  '/api/marketplace/cart?limit=200&versioned=1',
  '/api/marketplace/orders',
  '/api/marketplace/products/mine',
  pendingPath,
];

class _MarketApi extends Api {
  final reads = <String>[];
  Completer<Json>? products;
  Completer<Json>? confirmed;
  Completer<Json>? fallback;
  String? errorPath;
  String selectedStatus = 'pending_confirmation';

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    expect(method, 'GET');
    expect(body, isNull);
    reads.add(path);
    if (path == errorPath) throw const ApiError('Fixture failure', 503);
    return switch (path) {
      '/api/marketplace/products' =>
        products == null
            ? {
                'products': [
                  {'id': 1, 'title': 'Product'},
                ],
              }
            : products!.future,
      '/api/marketplace/cart?limit=200&versioned=1' => {
        'items': [
          {'id': 2, 'quantity': 3},
        ],
      },
      '/api/marketplace/orders' => {
        'orders': [
          {'id': 3},
        ],
      },
      '/api/marketplace/products/mine' => {
        'products': [
          {'id': 4},
        ],
      },
      pendingPath => {
        'orders': [
          {'id': 10, 'status': 'pending_confirmation'},
          {'id': 11, 'status': 'confirmed'},
        ],
      },
      confirmedPath =>
        confirmed == null
            ? {
                'orders': [
                  {'id': 20, 'status': 'confirmed'},
                  {'id': 21, 'status': 'shipping'},
                ],
              }
            : confirmed!.future,
      '/api/marketplace/orders/seller?before=31&limit=1' =>
        fallback == null
            ? {
                'orders': [
                  {'id': 30, 'status': selectedStatus},
                  {'id': 29, 'status': 'pending_confirmation'},
                ],
              }
            : fallback!.future,
      _ => throw StateError('Unexpected fixture route'),
    };
  }
}

void main() {
  test(
    'catalog reads exactly five paths and projects all response fields',
    () async {
      final api = _MarketApi();
      addTearDown(api.dispose);
      final data = (await loadMarketSnapshot(
        api,
        includeConfirmed: false,
        selectedSellerOrderId: null,
        isCurrent: () => true,
      ))!;
      expect(api.reads, baseReads);
      expect(data.products.single['title'], 'Product');
      expect(data.cart.single['quantity'], 3);
      expect(data.orders.single['id'], 3);
      expect(data.myProducts.single['id'], 4);
      expect(data.sellerOrders.map((row) => row['id']), [10]);
      expect(data.sellerConfirmedFailed, isFalse);
    },
  );

  test(
    'Sell reads confirmed once, filters by exact status and prioritizes existing selection',
    () async {
      final api = _MarketApi();
      addTearDown(api.dispose);
      final data = (await loadMarketSnapshot(
        api,
        includeConfirmed: true,
        selectedSellerOrderId: 20,
        isCurrent: () => true,
      ))!;
      expect(api.reads, [...baseReads, confirmedPath]);
      expect(data.sellerOrders.map((row) => row['id']), [20, 10]);
      expect(data.sellerConfirmedFailed, isFalse);
    },
  );

  for (final status in ['pending_confirmation', 'confirmed', 'shipping']) {
    test(
      'selected older order fallback admits only supported state: $status',
      () async {
        final api = _MarketApi()..selectedStatus = status;
        addTearDown(api.dispose);
        final data = (await loadMarketSnapshot(
          api,
          includeConfirmed: true,
          selectedSellerOrderId: 30,
          isCurrent: () => true,
        ))!;
        expect(api.reads, [
          ...baseReads,
          confirmedPath,
          '/api/marketplace/orders/seller?before=31&limit=1',
        ]);
        expect(data.sellerOrders.map((row) => row['id']), [
          if (status != 'shipping') 30,
          10,
          20,
        ]);
      },
    );
  }

  test(
    'optional confirmed failure keeps pending and all catalog data',
    () async {
      final api = _MarketApi()..errorPath = confirmedPath;
      addTearDown(api.dispose);
      final data = (await loadMarketSnapshot(
        api,
        includeConfirmed: true,
        selectedSellerOrderId: null,
        isCurrent: () => true,
      ))!;
      expect(api.reads, [...baseReads, confirmedPath]);
      expect(data.sellerOrders.map((row) => row['id']), [10]);
      expect(data.products.single['id'], 1);
      expect(data.sellerConfirmedFailed, isTrue);
    },
  );

  test(
    'mandatory read failure cannot masquerade as a partial successful snapshot',
    () async {
      final api = _MarketApi()
        ..errorPath = '/api/marketplace/cart?limit=200&versioned=1';
      addTearDown(api.dispose);
      await expectLater(
        loadMarketSnapshot(
          api,
          includeConfirmed: true,
          selectedSellerOrderId: 30,
          isCurrent: () => true,
        ),
        throwsA(isA<ApiError>()),
      );
      expect(api.reads, baseReads);
    },
  );

  test('inactive operation never starts a request', () async {
    final api = _MarketApi();
    addTearDown(api.dispose);
    expect(
      await loadMarketSnapshot(
        api,
        includeConfirmed: true,
        selectedSellerOrderId: 30,
        isCurrent: () => false,
      ),
      isNull,
    );
    expect(api.reads, isEmpty);
  });

  test(
    'superseded mandatory response must not start confirmed or selected read',
    () async {
      final api = _MarketApi()..products = Completer<Json>();
      addTearDown(api.dispose);
      var current = true;
      final loading = loadMarketSnapshot(
        api,
        includeConfirmed: true,
        selectedSellerOrderId: 30,
        isCurrent: () => current,
      );
      expect(api.reads, baseReads);
      current = false;
      api.products!.complete({'products': []});
      expect(await loading, isNull);
      expect(api.reads, baseReads);
    },
  );

  test('superseded confirmed response does not issue fallback read', () async {
    final api = _MarketApi()..confirmed = Completer<Json>();
    addTearDown(api.dispose);
    var current = true;
    final loading = loadMarketSnapshot(
      api,
      includeConfirmed: true,
      selectedSellerOrderId: 30,
      isCurrent: () => current,
    );
    await Future<void>.delayed(Duration.zero);
    expect(api.reads, [...baseReads, confirmedPath]);
    current = false;
    api.confirmed!.complete({'orders': []});
    expect(await loading, isNull);
    expect(api.reads, [...baseReads, confirmedPath]);
  });

  test(
    'fallback failure propagates without a potentially incomplete snapshot',
    () async {
      const path = '/api/marketplace/orders/seller?before=31&limit=1';
      final api = _MarketApi()..errorPath = path;
      addTearDown(api.dispose);
      await expectLater(
        loadMarketSnapshot(
          api,
          includeConfirmed: true,
          selectedSellerOrderId: 30,
          isCurrent: () => true,
        ),
        throwsA(isA<ApiError>()),
      );
      expect(api.reads, [...baseReads, confirmedPath, path]);
    },
  );

  test('superseded selected response cannot publish a snapshot', () async {
    const path = '/api/marketplace/orders/seller?before=31&limit=1';
    final api = _MarketApi()..fallback = Completer<Json>();
    addTearDown(api.dispose);
    var current = true;
    final loading = loadMarketSnapshot(
      api,
      includeConfirmed: true,
      selectedSellerOrderId: 30,
      isCurrent: () => current,
    );
    await Future<void>.delayed(Duration.zero);
    expect(api.reads, [...baseReads, confirmedPath, path]);
    current = false;
    api.fallback!.complete({
      'orders': [
        {'id': 30, 'status': 'confirmed'},
      ],
    });
    expect(await loading, isNull);
    expect(api.reads, [...baseReads, confirmedPath, path]);
  });
}
