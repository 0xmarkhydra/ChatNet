import '../../../api.dart';

const _cartPageSize = 200;
const _cartFirstPage = '/api/marketplace/cart?limit=200&versioned=1';

class MarketCartIncomplete extends ApiError {
  const MarketCartIncomplete() : super('Cart snapshot is incomplete.');
}

/// Match the Web cart contract: collect a complete versioned snapshot,
/// restart once if the underlying cart changes, and never expose a partial
/// page to checkout or cart mutations.
Future<List<Json>?> readMarketCart(
  Api api, {
  required bool Function() isCurrent,
}) async {
  for (var attempt = 0; attempt < 2; attempt++) {
    final items = <Json>[];
    final ids = <int>{};
    final cursors = <String>{};
    String? cursor;
    String? version;
    while (true) {
      if (!isCurrent()) return null;
      final path = cursor == null
          ? _cartFirstPage
          : '$_cartFirstPage&cursor=${Uri.encodeComponent(cursor)}';
      final raw = await api.request('GET', path);
      if (!isCurrent()) return null;
      if (raw is! Map || raw['items'] is! List) {
        throw const MarketCartIncomplete();
      }
      final page = object(raw);
      final rows = objects(page['items']);
      if (rows.length > _cartPageSize) throw const MarketCartIncomplete();
      final pageVersion = page['cartVersion'];
      if (page.containsKey('cartVersion') &&
          (pageVersion is! String || pageVersion.isEmpty)) {
        throw const MarketCartIncomplete();
      }
      if (cursor == null) {
        version = pageVersion as String?;
      } else {
        if (pageVersion == null) throw const MarketCartIncomplete();
        if (pageVersion != version) break;
      }
      for (final row in rows) {
        final id = row['id'];
        if (id is! int || id <= 0 || !ids.add(id)) {
          throw const MarketCartIncomplete();
        }
        items.add(row);
      }
      final next = page['nextCursor'];
      if (page.containsKey('nextCursor') && next == null) {
        if (cursor != null && rows.isEmpty) throw const MarketCartIncomplete();
        return items;
      }
      // Legacy servers may omit nextCursor, but a full legacy page is
      // ambiguous and must never be interpreted as an entire cart.
      if (cursor == null &&
          !page.containsKey('nextCursor') &&
          rows.length < _cartPageSize) {
        return items;
      }
      if (version == null ||
          next is! String ||
          next.isEmpty ||
          !cursors.add(next) ||
          rows.length != _cartPageSize) {
        throw const MarketCartIncomplete();
      }
      cursor = next;
    }
  }
  throw const MarketCartIncomplete();
}

typedef MarketSnapshot = ({
  List<Json> products,
  List<Json> cart,
  List<Json> orders,
  List<Json> myProducts,
  List<Json> sellerOrders,
  bool sellerConfirmedFailed,
});

/// Reads one market snapshot; a stale operation must not start further reads.
Future<MarketSnapshot?> loadMarketSnapshot(
  Api api, {
  required bool includeConfirmed,
  required int? selectedSellerOrderId,
  required bool Function() isCurrent,
}) async {
  if (!isCurrent()) return null;
  final results = await Future.wait([
    api.request('GET', '/api/marketplace/products'),
    readMarketCart(api, isCurrent: isCurrent),
    api.request('GET', '/api/marketplace/orders'),
    api.request('GET', '/api/marketplace/products/mine'),
    api.request(
      'GET',
      '/api/marketplace/orders/seller?status=pending_confirmation&limit=50',
    ),
  ]);
  if (!isCurrent() || results[1] == null) return null;
  List<Json> confirmed = [];
  var confirmedFailed = false;
  if (includeConfirmed) {
    try {
      final result = object(
        await api.request(
          'GET',
          '/api/marketplace/orders/seller?status=confirmed&limit=50',
        ),
      );
      confirmed = objects(
        result['orders'],
      ).where((order) => order['status'] == 'confirmed').toList();
    } catch (_) {
      confirmedFailed = true;
    }
  }
  if (!isCurrent()) return null;
  final sales = [
    ...objects(
      object(results[4])['orders'],
    ).where((order) => order['status'] == 'pending_confirmation'),
    ...confirmed,
  ];
  if (selectedSellerOrderId != null &&
      !sales.any((order) => order['id'] == selectedSellerOrderId)) {
    final result = object(
      await api.request(
        'GET',
        '/api/marketplace/orders/seller?before=${selectedSellerOrderId + 1}&limit=1',
      ),
    );
    sales.insertAll(
      0,
      objects(result['orders']).where(
        (order) =>
            order['id'] == selectedSellerOrderId &&
            ['pending_confirmation', 'confirmed'].contains(order['status']),
      ),
    );
  }
  if (!isCurrent()) return null;
  return (
    products: objects(object(results[0])['products']),
    cart: results[1] as List<Json>,
    orders: objects(object(results[2])['orders']),
    myProducts: objects(object(results[3])['products']),
    sellerOrders: [
      ...sales.where((order) => order['id'] == selectedSellerOrderId),
      ...sales.where((order) => order['id'] != selectedSellerOrderId),
    ],
    sellerConfirmedFailed: confirmedFailed,
  );
}
