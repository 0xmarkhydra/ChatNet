import '../../../api.dart';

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
    api.request('GET', '/api/marketplace/cart'),
    api.request('GET', '/api/marketplace/orders'),
    api.request('GET', '/api/marketplace/products/mine'),
    api.request(
      'GET',
      '/api/marketplace/orders/seller?status=pending_confirmation&limit=50',
    ),
  ]);
  if (!isCurrent()) return null;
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
    cart: objects(object(results[1])['items']),
    orders: objects(object(results[2])['orders']),
    myProducts: objects(object(results[3])['products']),
    sellerOrders: [
      ...sales.where((order) => order['id'] == selectedSellerOrderId),
      ...sales.where((order) => order['id'] != selectedSellerOrderId),
    ],
    sellerConfirmedFailed: confirmedFailed,
  );
}
