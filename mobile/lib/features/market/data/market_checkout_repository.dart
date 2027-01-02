import 'dart:convert';
import 'dart:math';

import '../../../api.dart';

class MarketCheckoutNeedsReview extends ApiError {
  const MarketCheckoutNeedsReview()
    : super('Unconfirmed checkout requires reconciliation.');
}

/// The checkout endpoint checked the operation key and rejected the cart
/// before committing an order. Other conflicts and transport failures remain
/// unconfirmed until the original key is reconciled.
class MarketCheckoutRejected extends ApiError {
  const MarketCheckoutRejected()
    : super('Checkout rejected; refresh cart.', 409);
}

bool _confirmedCartRejection(ApiError error) =>
    error.status == 409 &&
    error.kind == null &&
    const {
      'cart changed',
      'invalid cart or price unit mismatch',
      'product unavailable',
    }.contains(error.message);

class _CheckoutIntent {
  const _CheckoutIntent(this.signature, this.key);

  final String signature;
  final String key;
}

// Per-account durable intent for real accounts; a demo or unauthenticated fake
// cannot publish a real order, so its intent remains local to the Api epoch.
final _ephemeralIntents = Expando<Map<(int, int), _CheckoutIntent>>();
final _activeCheckouts = <Object>{};
final _validKey = RegExp(r'^[A-Za-z0-9_-]{8,100}$');

String _cartSignature(int sellerId, List<Json> cart) {
  final lines = <(int, int)>[];
  for (final line in cart.where((row) => row['sellerId'] == sellerId)) {
    final id = line['id'];
    final quantity = line['quantity'];
    if (id is! int || id <= 0 || quantity is! int || quantity <= 0) {
      throw const ApiError('Invalid checkout cart.');
    }
    lines.add((id, quantity));
  }
  if (lines.isEmpty) throw const ApiError('Empty checkout cart.');
  lines.sort((a, b) => a.$1.compareTo(b.$1));
  return lines.map((line) => '${line.$1}:${line.$2}').join('|');
}

String _newCheckoutKey() {
  final random = Random.secure();
  return 'soco_${base64UrlEncode(List.generate(24, (_) => random.nextInt(256))).replaceAll('=', '')}';
}

/// A checkout is explicit. Persist its operation identity before submitting,
/// keep it after an ambiguous failure, and clear it after an ACK or a proven cart rejection.
Future<void> checkoutMarketSeller(
  Api api, {
  required int sellerId,
  required List<Json> cart,
  required bool Function() isCurrent,
}) async {
  final generation = api.generation;
  final buyer = api.user['id'];
  if (!api.isDemo && api.session != null && (buyer is! int || buyer <= 0)) {
    throw const ApiError('Checkout account missing.');
  }
  final scope = !api.isDemo && buyer is int && buyer > 0
      ? 'soco.market.checkout.v1.${base64UrlEncode(utf8.encode(Api.baseUrl))}.$buyer.$sellerId'
      : null;
  final memoryKey = (generation, sellerId);
  final lock = scope ?? (api, generation, sellerId);
  if (!_activeCheckouts.add(lock)) {
    throw const ApiError('Checkout already in progress.');
  }
  void requireCurrent() {
    if (!isCurrent() ||
        api.generation != generation ||
        api.user['id'] != buyer) {
      throw const ApiError('Checkout session changed.');
    }
  }

  try {
    requireCurrent();
    final signature = _cartSignature(sellerId, cart);
    final memory = _ephemeralIntents[api] ??= {};
    _CheckoutIntent? pending;
    if (scope == null) {
      pending = memory[memoryKey];
    } else {
      final raw = await api.storage.read(key: scope);
      requireCurrent();
      if (raw != null) {
        final Json saved;
        try {
          saved = object(jsonDecode(raw));
        } on FormatException {
          throw const MarketCheckoutNeedsReview();
        }
        final savedSignature = saved['signature'];
        final savedKey = saved['key'];
        if (savedSignature is! String ||
            savedKey is! String ||
            !_validKey.hasMatch(savedKey)) {
          throw const MarketCheckoutNeedsReview();
        }
        pending = _CheckoutIntent(savedSignature, savedKey);
      }
    }
    if (pending != null && pending.signature != signature) {
      throw const MarketCheckoutNeedsReview();
    }
    final intent = pending ?? _CheckoutIntent(signature, _newCheckoutKey());
    if (pending == null) {
      if (scope == null) {
        memory[memoryKey] = intent;
      } else {
        await api.storage.write(
          key: scope,
          value: jsonEncode({'signature': signature, 'key': intent.key}),
        );
      }
    }
    requireCurrent();
    Future<void> clearIntent() async {
      requireCurrent();
      if (scope == null) {
        memory.remove(memoryKey);
      } else {
        await api.storage.delete(key: scope);
      }
    }

    final Json response;
    try {
      response = object(
        await api.request('POST', '/api/marketplace/orders', {
          'sellerId': sellerId,
          'idempotencyKey': intent.key,
          'cartSignature': intent.signature,
        }),
      );
    } on ApiError catch (error) {
      if (!_confirmedCartRejection(error)) rethrow;
      await clearIntent();
      throw const MarketCheckoutRejected();
    }
    requireCurrent();
    // Demo has no actual checkout server and uses sample order lists.
    final orderId = response['id'];
    if (!api.isDemo && (orderId is! int || orderId <= 0)) {
      throw const ApiError('Checkout acknowledgement is unconfirmed.');
    }
    await clearIntent();
  } finally {
    _activeCheckouts.remove(lock);
  }
}
