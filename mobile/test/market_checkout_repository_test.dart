import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/features/market/data/market_checkout_repository.dart';

const basket = <Json>[
  {'id': 2, 'sellerId': 9, 'quantity': 1},
  {'id': 1, 'sellerId': 9, 'quantity': 3},
  {'id': 8, 'sellerId': 4, 'quantity': 5},
];

class _CheckoutApi extends Api {
  _CheckoutApi(int buyer, this.receipts) {
    session = {
      'user': {'id': buyer},
    };
  }

  final Map<String, int> receipts;
  final sent = <String>[];
  String? expectedSignature;
  bool unavailable = false;
  ApiError? rejection;
  void Function()? beforeRejection;
  bool loseAck = false;
  bool malformedAck = false;
  Completer<void>? ackGate;
  final requested = Completer<void>();
  void Function()? afterCommit;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    expect(method, 'POST');
    expect(path, '/api/marketplace/orders');
    expect(body?.keys.toSet(), {'sellerId', 'idempotencyKey', 'cartSignature'});
    expect(
      body?['cartSignature'],
      expectedSignature ?? (body?['sellerId'] == 9 ? '1:3|2:1' : '8:5'),
    );
    final key = body!['idempotencyKey'] as String;
    sent.add(key);
    if (!requested.isCompleted) requested.complete();
    if (rejection != null) {
      beforeRejection?.call();
      throw rejection!;
    }
    if (unavailable) throw const ApiError('Unavailable', 503);
    final order = receipts.putIfAbsent(key, () => receipts.length + 100);
    afterCommit?.call();
    if (ackGate != null) await ackGate!.future;
    if (loseAck) throw const ApiError('Lost acknowledgement', 503);
    return malformedAck ? <String, dynamic>{} : {'id': order};
  }
}

Future<void> _submit(
  _CheckoutApi api, {
  List<Json> cart = basket,
  int sellerId = 9,
}) => checkoutMarketSeller(
  api,
  sellerId: sellerId,
  cart: cart,
  isCurrent: () => true,
);

String journalKey(int buyer, int seller) =>
    'soco.market.checkout.v1.${base64UrlEncode(utf8.encode(Api.baseUrl))}.$buyer.$seller';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test(
    'unconfirmed retry across reopening keeps key and one server order',
    () async {
      final receipts = <String, int>{};
      final old = _CheckoutApi(1, receipts)..loseAck = true;
      addTearDown(old.dispose);
      await expectLater(_submit(old), throwsA(isA<ApiError>()));
      expect(old.sent, hasLength(1));
      expect(receipts, hasLength(1));
      final pending = await old.storage.read(key: journalKey(1, 9));
      expect(object(jsonDecode(pending!)), {
        'signature': '1:3|2:1',
        'key': old.sent.single,
      });

      final reopened = _CheckoutApi(1, receipts);
      addTearDown(reopened.dispose);
      await _submit(reopened, cart: basket.reversed.toList());
      expect(reopened.sent, old.sent);
      expect(receipts, hasLength(1));
      expect(await reopened.storage.read(key: journalKey(1, 9)), isNull);

      await _submit(reopened);
      expect(reopened.sent.last, isNot(old.sent.single));
      expect(receipts, hasLength(2));
    },
  );

  test(
    'changed cart cannot replace an unconfirmed intent; restore original to retry',
    () async {
      final api = _CheckoutApi(2, <String, int>{})..unavailable = true;
      addTearDown(api.dispose);
      await expectLater(_submit(api), throwsA(isA<ApiError>()));
      api.unavailable = false;
      final changed = [
        {...basket[0], 'quantity': 2},
        basket[1],
        basket[2],
      ];
      await expectLater(_submit(api, cart: changed), throwsA(isA<ApiError>()));
      expect(api.sent, hasLength(1));
      expect(api.receipts, isEmpty);
      await _submit(api);
      expect(api.sent, [api.sent.first, api.sent.first]);
      expect(api.receipts, hasLength(1));
    },
  );

  test(
    'buyer isolation and same-buyer explicit recovery after a new session',
    () async {
      final receipts = <String, int>{};
      final first = _CheckoutApi(3, receipts)..loseAck = true;
      addTearDown(first.dispose);
      await expectLater(_submit(first), throwsA(isA<ApiError>()));
      final other = _CheckoutApi(4, receipts);
      addTearDown(other.dispose);
      await _submit(other);
      expect(other.sent.single, isNot(first.sent.single));
      expect(await other.storage.read(key: journalKey(4, 9)), isNull);
      expect(await first.storage.read(key: journalKey(3, 9)), isNotNull);
      final returned = _CheckoutApi(3, receipts);
      addTearDown(returned.dispose);
      await _submit(returned);
      expect(returned.sent, first.sent);
      expect(receipts, hasLength(2));
    },
  );

  test(
    'a session change before acknowledgement cannot discard the old key',
    () async {
      final receipts = <String, int>{};
      final api = _CheckoutApi(5, receipts);
      addTearDown(api.dispose);
      api.afterCommit = () {
        api.generation++;
        api.session = {
          'user': {'id': 6},
        };
      };
      await expectLater(_submit(api), throwsA(isA<ApiError>()));
      expect(api.sent, hasLength(1));
      expect(await api.storage.read(key: journalKey(5, 9)), isNotNull);
      expect(await api.storage.read(key: journalKey(6, 9)), isNull);
      final returned = _CheckoutApi(5, receipts);
      addTearDown(returned.dispose);
      await _submit(returned);
      expect(returned.sent, api.sent);
      expect(receipts, hasLength(1));
    },
  );

  test('malformed saved intent fails closed without submitting', () async {
    final api = _CheckoutApi(7, <String, int>{});
    addTearDown(api.dispose);
    await api.storage.write(
      key: journalKey(7, 9),
      value: '{"signature":"1:3","key":false}',
    );
    await expectLater(_submit(api), throwsA(isA<ApiError>()));
    expect(api.sent, isEmpty);
    expect(await api.storage.read(key: journalKey(7, 9)), isNotNull);
  });

  test(
    'malformed acknowledgement leaves the exact key available for recovery',
    () async {
      final api = _CheckoutApi(8, <String, int>{})..malformedAck = true;
      addTearDown(api.dispose);
      await expectLater(_submit(api), throwsA(isA<ApiError>()));
      expect(await api.storage.read(key: journalKey(8, 9)), isNotNull);
      api.malformedAck = false;
      await _submit(api);
      expect(api.sent, [api.sent.first, api.sent.first]);
      expect(api.receipts, hasLength(1));
    },
  );

  test(
    'seller intents remain independent during partial multi-seller checkout',
    () async {
      final api = _CheckoutApi(9, <String, int>{});
      addTearDown(api.dispose);
      await _submit(api, sellerId: 4);
      expect(await api.storage.read(key: journalKey(9, 4)), isNull);
      api.loseAck = true;
      await expectLater(_submit(api), throwsA(isA<ApiError>()));
      final key = api.sent.last;
      expect(await api.storage.read(key: journalKey(9, 9)), isNotNull);
      api.loseAck = false;
      await _submit(api);
      expect(api.sent.last, key);
      expect(api.receipts, hasLength(2));
    },
  );

  test(
    'concurrent screens cannot send two checkouts for the same account and seller',
    () async {
      final receipts = <String, int>{};
      final first = _CheckoutApi(10, receipts)..ackGate = Completer<void>();
      final second = _CheckoutApi(10, receipts);
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      final pending = _submit(first);
      await first.requested.future;
      await expectLater(_submit(second), throwsA(isA<ApiError>()));
      expect(second.sent, isEmpty);
      expect(first.sent, hasLength(1));
      first.ackGate!.complete();
      await pending;
      expect(receipts, hasLength(1));
      expect(await first.storage.read(key: journalKey(10, 9)), isNull);
    },
  );

  test('an authenticated but invalid account fails closed', () async {
    final api = _CheckoutApi(11, <String, int>{});
    addTearDown(api.dispose);
    api.session = {
      'user': {'id': 'malformed'},
    };
    await expectLater(_submit(api), throwsA(isA<ApiError>()));
    expect(api.sent, isEmpty);
  });

  test(
    'confirmed cart rejection clears only its key and permits a changed cart',
    () async {
      for (final message in [
        'cart changed',
        'invalid cart or price unit mismatch',
        'product unavailable',
      ]) {
        final api = _CheckoutApi(12, <String, int>{})
          ..rejection = ApiError(message, 409);
        addTearDown(api.dispose);
        await expectLater(_submit(api), throwsA(isA<MarketCheckoutRejected>()));
        final rejectedKey = api.sent.single;
        expect(api.receipts, isEmpty);
        expect(await api.storage.read(key: journalKey(12, 9)), isNull);
        api.rejection = null;
        final changed = [
          {...basket[0], 'quantity': 2},
          basket[1],
          basket[2],
        ];
        api.expectedSignature = '1:3|2:2';
        await _submit(api, cart: changed);
        expect(api.sent.last, isNot(rejectedKey));
        expect(api.receipts, hasLength(1));
      }
    },
  );

  test(
    'unknown or key-conflict 409 retains the unconfirmed checkout',
    () async {
      for (final message in ['checkout key already used', 'unknown conflict']) {
        final api = _CheckoutApi(13, <String, int>{})
          ..rejection = ApiError(message, 409);
        addTearDown(api.dispose);
        await expectLater(_submit(api), throwsA(isA<ApiError>()));
        final pending = await api.storage.read(key: journalKey(13, 9));
        expect(pending, isNotNull);
        final changed = [
          {...basket[0], 'quantity': 2},
          basket[1],
          basket[2],
        ];
        await expectLater(
          _submit(api, cart: changed),
          throwsA(isA<MarketCheckoutNeedsReview>()),
        );
        expect(api.sent, hasLength(1));
        await api.storage.delete(key: journalKey(13, 9));
      }
    },
  );

  test(
    'session change during a definitive rejection cannot remove old key',
    () async {
      final api = _CheckoutApi(14, <String, int>{})
        ..rejection = const ApiError('cart changed', 409);
      addTearDown(api.dispose);
      api.beforeRejection = () {
        api.generation++;
        api.session = {
          'user': {'id': 15},
        };
      };
      await expectLater(_submit(api), throwsA(isA<ApiError>()));
      expect(await api.storage.read(key: journalKey(14, 9)), isNotNull);
      expect(await api.storage.read(key: journalKey(15, 9)), isNull);
    },
  );
}
