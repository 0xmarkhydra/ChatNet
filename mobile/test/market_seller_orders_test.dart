import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/core/i18n/screen_messages.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/features/market/presentation/market_screen.dart';
import 'package:soco/localization.dart';
import 'package:soco/theme.dart';

const sellerPath =
    '/api/marketplace/orders/seller?status=pending_confirmation&limit=50';

class SellerFixture extends Api {
  bool pending = true;
  bool confirmed = false;
  bool shipped = false;
  bool failConfirmed = false;
  bool conflict = false;
  int loads = 0;
  final writes = <(String, String, Json?)>[];
  final confirmation = Completer<void>();

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET') {
      if (path == sellerPath) {
        loads++;
        return {
          'orders': [
            if (pending)
              {
                'id': 42,
                'buyerName': 'Fixture Buyer',
                'buyerUsername': 'buyer42',
                'status': 'pending_confirmation',
                'items': [
                  {'title': 'Notebook', 'quantity': 2},
                  {'title': 'Pen', 'quantity': 1},
                ],
              },
            {'id': 43, 'status': 'confirmed'},
          ],
        };
      }
      if (path == '/api/marketplace/orders/seller?status=confirmed&limit=50') {
        if (failConfirmed) throw const ApiError('Unavailable', 503);
        return {
          'orders': [
            if (confirmed && !shipped)
              {'id': 42, 'buyerName': 'Fixture Buyer', 'status': 'confirmed'},
          ],
        };
      }
      if (path == '/api/marketplace/orders/seller?before=41&limit=1') {
        return {
          'orders': [
            {
              'id': 40,
              'buyerName': 'Older Buyer',
              'status': 'pending_confirmation',
            },
          ],
        };
      }
      if (path == '/api/marketplace/cart?limit=200&versioned=1') {
        return {'items': []};
      }
      if (path == '/api/marketplace/orders') return {'orders': []};
      if (path == '/api/marketplace/products' ||
          path == '/api/marketplace/products/mine') {
        return {'products': []};
      }
    }
    writes.add((method, path, body));
    if (method == 'PUT' && path == '/api/marketplace/orders/42/status') {
      if (body?['status'] == 'shipping') {
        shipped = true;
        return {'status': 'shipping'};
      }
      await confirmation.future;
      pending = false;
      if (conflict) throw const ApiError('private server diagnostic', 409);
      confirmed = true;
      return {'status': 'confirmed'};
    }
    if (method == 'POST' && path == '/api/conversations/direct') {
      return {'id': 7};
    }
    throw StateError('Unexpected fixture request');
  }
}

class RacingSellerFixture extends SellerFixture {
  final productReads = <Completer<Json>>[];
  int confirmedReads = 0;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path == '/api/marketplace/products') {
      final read = Completer<Json>();
      productReads.add(read);
      return read.future;
    }
    if (method == 'GET' && path == sellerPath) {
      final latest = productReads.length > 1;
      return {
        'orders': [
          {
            'id': latest ? 44 : 43,
            'buyerName': latest ? 'Newer Buyer' : 'Older Buyer',
            'status': 'pending_confirmation',
            'items': <Json>[],
          },
        ],
      };
    }
    if (method == 'GET' &&
        path == '/api/marketplace/orders/seller?status=confirmed&limit=50') {
      confirmedReads++;
    }
    return super.request(method, path, body);
  }
}

Future<void> mount(
  WidgetTester tester,
  Api api, {
  String locale = 'vi',
  bool dark = false,
  double width = 390,
  double scale = 1,
  ValueChanged<Json>? onChat,
  int? selectedOrder,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(api.dispose);
  await tester.pumpWidget(
    UiTranslations(
      locale: locale,
      messages: const {},
      child: MaterialApp(
        theme: dark ? buildSocoDarkTheme() : buildSocoTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: MarketScreen(
            api: api,
            initialSection: MarketSection.sell,
            initialSellerOrderId: selectedOrder,
            onOpenConversation: onChat,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final locale in ['vi', 'en', 'zh', 'ja', 'ko']) {
    for (final dark in [false, true]) {
      testWidgets('seller orders $locale dark=$dark narrow', (tester) async {
        final api = SellerFixture();
        await mount(
          tester,
          api,
          locale: locale,
          dark: dark,
          width: 320,
          scale: 1.6,
        );
        final copy = screenMessages[locale]!;
        expect(find.text(copy['market.sellerOrders']!), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('seller-order-count')))
              .data,
          '1',
        );
        expect(find.text('SC-42 · Fixture Buyer'), findsOneWidget);
        expect(find.text(copy['market.order.pending']!), findsOneWidget);
        expect(find.text('Notebook × 2, Pen'), findsOneWidget);
        expect(find.textContaining('SC-43'), findsNothing);
        for (final key in ['confirm', 'message']) {
          expect(
            tester.getSize(find.byKey(ValueKey('seller-order-$key-42'))).height,
            greaterThanOrEqualTo(44),
          );
        }
        expect(find.text(copy['market.sellerConfirm']!), findsOneWidget);
        expect(find.text(copy['market.messageBuyer']!), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
  for (final invalidateSession in [false, true]) {
    for (final oldFails in [false, true]) {
      testWidgets(
        'older catalog load cannot replace newer seller load, sessionChanged=$invalidateSession, error=$oldFails',
        (tester) async {
          final api = RacingSellerFixture();
          addTearDown(api.dispose);
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            UiTranslations(
              locale: 'vi',
              messages: const {},
              child: MaterialApp(
                theme: buildSocoTheme(),
                home: Scaffold(
                  body: MarketScreen(
                    api: api,
                    initialSection: MarketSection.products,
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(api.productReads, hasLength(1));
          void completeOldRead() {
            if (oldFails) {
              api.productReads[0].completeError(const ApiError('offline', 503));
            } else {
              api.productReads[0].complete({'products': []});
            }
          }

          if (invalidateSession) {
            api.generation++;
            completeOldRead();
            await tester.pump();
            expect(find.byType(CircularProgressIndicator), findsOneWidget);
            expect(api.confirmedReads, 0);
          }
          await tester.tap(find.byKey(const ValueKey('market-tab-sell')));
          await tester.pump();
          expect(api.productReads, hasLength(2));
          api.productReads[1].complete({'products': []});
          await tester.pumpAndSettle();
          expect(find.text('SC-44 · Newer Buyer'), findsOneWidget);
          expect(api.confirmedReads, 1);
          if (!invalidateSession) completeOldRead();
          await tester.pumpAndSettle();
          expect(find.text('SC-44 · Newer Buyer'), findsOneWidget);
          expect(find.text('SC-43 · Older Buyer'), findsNothing);
          expect(api.confirmedReads, 1);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('empty pending list hides section', (tester) async {
    await mount(tester, SellerFixture()..pending = false);
    expect(find.textContaining('Đơn cần xử lý'), findsNothing);
    expect(find.textContaining('SC-4'), findsNothing);
  });
  for (final conflict in [false, true]) {
    testWidgets('confirm once and reload conflict=$conflict', (tester) async {
      final api = SellerFixture()..conflict = conflict;
      await mount(tester, api);
      final button = find.widgetWithText(FilledButton, 'Xác nhận đơn');
      await tester.tap(button);
      await tester.tap(button);
      expect(api.writes, hasLength(1));
      expect(api.writes.single.$1, 'PUT');
      expect(api.writes.single.$2, '/api/marketplace/orders/42/status');
      expect(api.writes.single.$3, {'status': 'confirmed'});
      api.confirmation.complete();
      await tester.pumpAndSettle();
      expect(api.loads, 2);
      expect(
        find.byKey(const ValueKey('seller-order-confirm-42')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('seller-order-ship-42')),
        conflict ? findsNothing : findsOneWidget,
      );
      expect(
        find.text(
          conflict
              ? 'Không thể xác nhận đơn hàng. Vui lòng thử lại.'
              : 'Đã xác nhận đơn hàng.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('private server diagnostic'), findsNothing);
    });
  }
  testWidgets('message uses buyer username', (tester) async {
    final api = SellerFixture();
    Json? room;
    await mount(tester, api, onChat: (value) => room = value);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Nhắn người mua'));
    await tester.pumpAndSettle();
    expect(api.writes, hasLength(1));
    expect(api.writes.single.$1, 'POST');
    expect(api.writes.single.$2, '/api/conversations/direct');
    expect(api.writes.single.$3, {'username': 'buyer42'});
    expect(room?['id'], 7);
  });
  testWidgets('older selected sale is loaded from the seller list', (
    tester,
  ) async {
    await mount(tester, SellerFixture(), selectedOrder: 40);
    expect(find.text('SC-40 · Older Buyer'), findsOneWidget);
    expect(find.text('SC-42 · Fixture Buyer'), findsOneWidget);
  });
  testWidgets('confirmed sales can retry without hiding pending sales', (
    tester,
  ) async {
    final api = SellerFixture()..failConfirmed = true;
    await mount(tester, api);
    expect(find.text('SC-42 · Fixture Buyer'), findsOneWidget);
    api.failConfirmed = false;
    await tester.ensureVisible(find.text('Thử lại'));
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Thử lại'), findsNothing);
    expect(find.text('SC-42 · Fixture Buyer'), findsOneWidget);
  });
  testWidgets('shipping requires a tracking code', (tester) async {
    final api = SellerFixture()
      ..pending = false
      ..confirmed = true;
    await mount(tester, api);
    final ship = find.byKey(const ValueKey('seller-order-ship-42'));
    await tester.ensureVisible(ship);
    await tester.tap(ship);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'TRACK-42',
    );
    await tester.tap(find.widgetWithText(TextButton, 'Giao hàng'));
    await tester.pumpAndSettle();
    expect(api.writes.single.$3, {
      'status': 'shipping',
      'trackingCode': 'TRACK-42',
    });
    expect(find.byKey(const ValueKey('seller-order-ship-42')), findsNothing);
  });
  testWidgets('demo order moves to shipping after confirmation', (
    tester,
  ) async {
    await mount(tester, DemoApi());
    expect(find.text('SC-2048 · Kenji Sato'), findsOneWidget);
    await tester.ensureVisible(find.text('Xác nhận đơn'));
    await tester.tap(find.text('Xác nhận đơn'));
    await tester.pumpAndSettle();
    expect(find.text('SC-2048 · Kenji Sato'), findsOneWidget);
    expect(find.text('Giao hàng'), findsOneWidget);
  });
}
