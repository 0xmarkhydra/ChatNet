import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/travel/data/safety_records.dart';
import 'package:soco/features/travel/data/trip_money.dart';
import 'package:soco/features/travel/data/trip_records.dart';
import 'package:soco/features/travel/presentation/travel_expenses_screen.dart';
import 'package:soco/features/travel/presentation/travel_itinerary_screen.dart';
import 'package:soco/features/travel/presentation/travel_safety_screen.dart';
import 'package:soco/features/travel/presentation/trusted_contacts_screen.dart';
import 'package:soco/language_picker.dart';
import 'package:soco/localization.dart';
import 'package:soco/presentation/notification_presenter.dart';

const _trip = <String, dynamic>{
  'id': 'trip-1',
  'title': 'Tokyo 2026',
  'destination': 'Tokyo, Nhật Bản',
  'startDate': '2026-01-01',
  'endDate': '2026-01-05',
};
const _base = '/api/feed/travel/me/trips/trip-1';

class _Api extends DemoApi {
  final writes = <(String, String, Json?)>[];
  final routes = <String, Object?>{
    '$_base/members': [
      {'username': 'linhnguyen', 'accepted': true},
      {'username': 'stranger', 'accepted': true},
      {'username': 'pending', 'accepted': false},
    ],
    '/api/users/stranger/profile': {
      'id': 9,
      'username': 'stranger',
      'displayName': 'Hana',
    },
    '/api/friends': [
      {'id': 2, 'username': 'linhnguyen', 'displayName': 'Linh Nguyễn'},
      {'id': 3, 'username': 'alexchen', 'displayName': 'Alex Chen'},
    ],
    '$_base/expenses': {
      'items': [
        {
          'id': 'e1',
          'name': 'Ramen',
          'amountMinor': 5400,
          'currency': 'JPY',
          'paidBy': 2,
          'day': '2026-01-02',
          'splitMethod': 'equal',
          'version': 4,
          'participants': [
            {'userId': 1, 'amountMinor': 1800},
            {'userId': 2, 'amountMinor': 1800},
            {'userId': 9, 'amountMinor': 1800},
          ],
        },
      ],
      'budgets': [
        {'currency': 'JPY', 'amountMinor': 10800, 'version': 2},
      ],
      'nextOffset': 0,
    },
    '$_base/balances': {
      'currencies': [
        {
          'currency': 'JPY',
          'transfers': [
            {'fromUserId': 1, 'toUserId': 2, 'amountMinor': 1800},
            {'fromUserId': 9, 'toUserId': 2, 'amountMinor': 1800},
          ],
        },
      ],
    },
    '$_base/settlements': {'items': <Json>[], 'nextOffset': 0},
    '$_base/documents': {
      'items': [
        {
          'id': 'd1',
          'creatorId': 1,
          'kind': 'hotel',
          'name': 'Khách sạn Shibuya',
          'bookingCode': 'BK-9821',
          'shared': true,
        },
        {'id': 'd2', 'creatorId': 2, 'kind': 'ticket', 'name': 'Vé của Linh'},
      ],
      'nextOffset': null,
    },
    '$_base/packing': {
      'items': [
        {'id': 'p1', 'name': 'Áo mưa', 'packed': false},
      ],
    },
    '$_base/stages': {'stages': <Json>[]},
    '/api/feed/travel/emergency/JP': {
      'countryCode': 'JP',
      'version': 'v1',
      'contacts': [
        {'kind': 'police', 'label': 'Cảnh sát', 'phone': '110'},
      ],
    },
    '/api/users/trusted-contacts': {
      'outgoing': [
        {
          'contactId': 2,
          'username': 'linhnguyen',
          'displayName': 'Linh Nguyễn',
          'status': 'accepted',
          'receiveSafety': true,
          'receiveEmergencyLocation': true,
        },
      ],
      'incoming': [
        {
          'ownerId': 3,
          'username': 'alexchen',
          'displayName': 'Alex Chen',
          'status': 'pending',
          'requestedSafety': true,
          'requestedLocation': false,
          'version': 7,
        },
      ],
    },
    '/api/chat/trusted-location': {'active': false},
  };
  int? failStatus;
  bool failWrites = false, offline = false;
  Object? reply;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (offline) throw const ApiError('offline');
    if (method != 'GET') {
      writes.add((method, path, body));
      if (failWrites) throw ApiError('rejected', failStatus);
      return reply;
    }
    final key = path.split('?').first;
    if (key.endsWith('/journal')) return {'notes': <Json>[]};
    // The server returns new objects each time.
    if (routes.containsKey(key)) return jsonDecode(jsonEncode(routes[key]));
    throw ApiError('no route $key', 404);
  }
}

Future<_Api> _pump(WidgetTester tester, Widget Function(_Api api) build) async {
  final api = _Api();
  addTearDown(api.dispose);
  await _show(tester, build(api));
  return api;
}

Future<void> _show(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(900, 3200);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UiTranslations(
      locale: 'vi',
      messages: const {},
      child: MaterialApp(
        locale: const Locale('vi'),
        theme: buildSocoDarkTheme(),
        home: child,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

Finder _dialogButton(String text) => find.descendant(
  of: find.byType(AlertDialog),
  matching: find.widgetWithText(FilledButton, text),
);

void main() {
  test('money shows at the limits of the server', () {
    const most = 9007199254740991;
    for (final (minor, currency, vi, en) in [
      (0, 'VND', '0 VND', '0 VND'),
      (0, 'USD', '0 USD', '0 USD'),
      (0, 'KWD', '0 KWD', '0 KWD'),
      (5, 'KWD', '0,005 KWD', '0.005 KWD'),
      (100, 'USD', '1 USD', '1 USD'),
      (1005, 'USD', '10,05 USD', '10.05 USD'),
      (most, 'VND', '9.007.199.254.740.991 VND', '9,007,199,254,740,991 VND'),
      (most, 'USD', '90.071.992.547.409,91 USD', '90,071,992,547,409.91 USD'),
      (most, 'KWD', '9.007.199.254.740,991 KWD', '9,007,199,254,740.991 KWD'),
      (
        -most,
        'USD',
        '-90.071.992.547.409,91 USD',
        '-90,071,992,547,409.91 USD',
      ),
      (most, '', '90.071.992.547.409,91 ', '90,071,992,547,409.91 '),
    ]) {
      expect(formatMoney(minor, currency, locale: 'vi'), vi);
      expect(formatMoney(minor, currency, locale: 'en'), en);
    }
    for (final locale in languageCatalog.keys) {
      for (final currency in ['VND', 'USD', 'KWD']) {
        for (final minor in [0, 1, most, -most]) {
          expect(
            formatMoney(minor, currency, locale: locale),
            endsWith(' $currency'),
            reason: '$locale $minor',
          );
        }
      }
    }
    // Typed amounts: empty is refused, leading zeros are not a value.
    expect(parseMoney('', 'VND'), isNull);
    expect(parseMoney('000', 'VND'), 0);
    expect(parseMoney('0005400', 'VND'), 5400);
  });

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('money keeps minor units and refuses unclear input', () {
    expect(parseMoney('5400', 'JPY'), 5400);
    expect(parseMoney('5.400', 'VND'), 5400);
    expect(parseMoney('1,234.50', 'USD'), 123450);
    expect(parseMoney('12,5', 'EUR'), 1250);
    expect(parseMoney('1.234', 'KWD'), 1234);
    expect(parseMoney('12.5', 'JPY'), isNull);
    expect(parseMoney('-5', 'USD'), isNull);
    expect(parseMoney('', 'USD'), isNull);
    expect(formatMoney(142800, 'JPY', locale: 'vi'), '142.800 JPY');
    expect(formatMoney(123450, 'USD', locale: 'en'), '1,234.50 USD');
    expect(formatMoney(-5, 'USD', locale: 'en'), '-0.05 USD');
    expect(formatMoney(123450, 'USD', locale: 'vi'), '1.234,50 USD');
    for (final locale in ['zh', 'ja', 'ko']) {
      expect(formatMoney(123450, 'USD', locale: locale), '1,234.50 USD');
    }
    expect(formatMoney(123456, 'EUR', locale: 'de'), '1.234,56 EUR');
    expect(
      formatMoney(99999999999999, 'KWD', locale: 'en'),
      '99,999,999,999.999 KWD',
    );
    for (final (minor, currency) in [
      (5, 'USD'),
      (123450, 'USD'),
      (1200, 'JPY'),
      (1234, 'KWD'),
    ]) {
      expect(parseMoney(editMoney(minor, currency), currency), minor);
    }
  });

  testWidgets('expenses show real totals, share, budget and transfers', (
    tester,
  ) async {
    await _pump(tester, (api) => TravelExpensesScreen(api: api, trip: _trip));
    expect(find.text('5.400 JPY'), findsWidgets);
    expect(find.text('Phần của bạn: 1.800 JPY'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('Bạn cần gửi Linh Nguyễn'), findsOneWidget);
    expect(find.text('Hana gửi Linh Nguyễn'), findsOneWidget);
  });

  testWidgets('a new cost is shared by the members and keeps its id', (
    tester,
  ) async {
    final api = await _pump(
      tester,
      (api) => TravelExpensesScreen(api: api, trip: _trip),
    );
    await _tap(tester, 'trip-expense-add');
    await _tap(tester, 'trip-expense-save');
    expect(api.writes, isEmpty);
    await tester.enterText(
      find.byKey(const ValueKey('trip-expense-name')),
      'Vé tàu',
    );
    await tester.enterText(
      find.byKey(const ValueKey('trip-expense-amount')),
      '12.000',
    );
    api.failWrites = true;
    await _tap(tester, 'trip-expense-save');
    expect(find.textContaining('Chưa lưu được'), findsOneWidget);
    api.failWrites = false;
    await _tap(tester, 'trip-expense-save');
    expect(find.byKey(const ValueKey('trip-expense-editor')), findsNothing);
    final [first, second] = api.writes;
    expect(second.$1, 'POST');
    expect(second.$2, '$_base/expenses');
    expect(second.$3, first.$3);
    expect(second.$3!['amountMinor'], 12000);
    expect(second.$3!['currency'], 'JPY');
    expect(second.$3!['paidBy'], 1);
    expect(second.$3!['participants'], [
      {'userId': 1},
      {'userId': 2},
      {'userId': 9},
    ]);
  });

  testWidgets('amounts per person must add up to the total', (tester) async {
    final api = await _pump(
      tester,
      (api) => TravelExpensesScreen(api: api, trip: _trip),
    );
    await _tap(tester, 'trip-expense-e1');
    await _tap(tester, 'trip-expense-by-amount');
    await tester.enterText(
      find.byKey(const ValueKey('trip-expense-share-2')),
      '1',
    );
    await _tap(tester, 'trip-expense-save');
    expect(api.writes, isEmpty);
    expect(find.textContaining('Tổng các phần phải bằng'), findsOneWidget);
    await _tap(tester, 'trip-expense-by-parts');
    await tester.enterText(
      find.byKey(const ValueKey('trip-expense-share-2')),
      '3',
    );
    await _tap(tester, 'trip-expense-save');
    final (method, path, body) = api.writes.single;
    expect(method, 'PUT');
    expect(path, '$_base/expenses/e1');
    expect(body!['version'], 4);
    expect(body['splitMethod'], 'parts');
    expect(body['participants'], [
      {'userId': 1, 'parts': 1},
      {'userId': 2, 'parts': 3},
      {'userId': 9, 'parts': 1},
    ]);
  });

  testWidgets('paid is recorded only after confirming and once per retry', (
    tester,
  ) async {
    final api = await _pump(
      tester,
      (api) => TravelExpensesScreen(api: api, trip: _trip),
    );
    await _tap(tester, 'trip-sent-2-JPY');
    expect(api.writes, isEmpty);
    api.failWrites = true;
    await tester.tap(_dialogButton('Đã chuyển'));
    await tester.pumpAndSettle();
    api.failWrites = false;
    await _tap(tester, 'trip-sent-2-JPY');
    await tester.tap(_dialogButton('Đã chuyển'));
    await tester.pumpAndSettle();
    expect(api.writes, hasLength(2));
    expect(api.writes.first.$3, api.writes.last.$3);
    expect(api.writes.last.$3!['amountMinor'], 1800);
  });

  testWidgets('the receiver confirms a payment', (tester) async {
    final api = _Api();
    addTearDown(api.dispose);
    api.routes['$_base/settlements'] = {
      'items': [
        {
          'id': 's1',
          'fromUserId': 2,
          'toUserId': 1,
          'amountMinor': 700,
          'currency': 'JPY',
          'status': 'sent',
        },
      ],
    };
    await _show(tester, TravelExpensesScreen(api: api, trip: _trip));
    await _tap(tester, 'trip-received-s1');
    expect(api.writes.single.$2, '$_base/settlements/s1/confirm');
  });

  testWidgets('expenses can be retried and never show samples', (tester) async {
    final api = _Api()..offline = true;
    addTearDown(api.dispose);
    await _show(tester, TravelExpensesScreen(api: api, trip: _trip));
    expect(find.text('Ichiran Ramen'), findsNothing);
    expect(find.byKey(const ValueKey('trip-expense-add')), findsNothing);
    api.offline = false;
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Ramen'), findsOneWidget);
  });

  testWidgets('documents tab lists, adds and protects other owners', (
    tester,
  ) async {
    final api = await _pump(
      tester,
      (api) => TravelItineraryScreen(api: api, trip: _trip, initialTab: 1),
    );
    expect(find.text('Khách sạn Shibuya'), findsOneWidget);
    expect(find.textContaining('BK-9821'), findsOneWidget);
    await _tap(tester, 'trip-document-d2');
    expect(find.byKey(const ValueKey('trip-document-editor')), findsNothing);
    await _tap(tester, 'trip-document-add');
    await _tap(tester, 'trip-document-save');
    expect(api.writes, isEmpty);
    await tester.enterText(
      find.byKey(const ValueKey('trip-document-name')),
      'JL070',
    );
    await _tap(tester, 'trip-document-save');
    final (method, path, body) = api.writes.single;
    expect((method, path), ('POST', '$_base/documents'));
    expect(body, {
      'kind': 'ticket',
      'name': 'JL070',
      'eventAt': null,
      'bookingCode': '',
      'shared': false,
      'clearAttachment': false,
    });
  });

  testWidgets('packing goes back when the server refuses the change', (
    tester,
  ) async {
    final api = await _pump(
      tester,
      (api) => TravelItineraryScreen(api: api, trip: _trip, initialTab: 1),
    );
    api.failWrites = true;
    await _tap(tester, 'trip-packing-p1');
    expect(find.text('Hành lý · 0 trên 1'), findsOneWidget);
    api.failWrites = false;
    await _tap(tester, 'trip-packing-p1');
    expect(find.text('Hành lý · 1 trên 1'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('trip-packing-new')),
      'Sạc',
    );
    await _tap(tester, 'trip-packing-add');
    expect(find.text('Hành lý · 1 trên 2'), findsOneWidget);
    expect(api.writes.last.$3, {'name': 'Sạc'});
  });

  test('an upload sends the metadata before the file', () async {
    final api = _Api();
    addTearDown(api.dispose);
    late RequestOptions sent;
    api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          sent = options;
          handler.resolve(
            Response(requestOptions: options, statusCode: 201, data: [1]),
          );
        },
      ),
    );
    await TripRecords(api, _trip).saveDocument(
      {'name': 'x'},
      file: (name: 'a.pdf', bytes: utf8.encode('%PDF-')),
    );
    expect(sent.uri.path, '$_base/documents');
    final form = sent.data as FormData;
    final text = utf8.decode([
      await for (final part in form.finalize()) ...part,
    ], allowMalformed: true);
    expect(text.indexOf('name="metadata"'), greaterThan(0));
    expect(
      text.indexOf('name="file"'),
      greaterThan(text.indexOf('name="metadata"')),
    );
  });

  test('a file never loads from outside the travel API', () async {
    final api = _Api();
    addTearDown(api.dispose);
    api.routes['$_base/documents/d1'] = {
      'attachment': {'downloadUrl': 'https://example.com/x'},
    };
    await expectLater(
      TripRecords(api, _trip).openFile({'id': 'd1'}),
      throwsA(isA<ApiError>()),
    );
  });

  testWidgets('a place name containing a country does not select it', (
    tester,
  ) async {
    await _pump(
      tester,
      (api) => TravelSafetyScreen(
        api: api,
        trip: {..._trip, 'destination': 'Vườn Nhật Bản, Hà Nội'},
      ),
    );
    expect(find.text('Gọi khẩn cấp ở Nhật Bản'), findsNothing);
    expect(find.text('110'), findsNothing);
  });

  testWidgets('safety picks the trip country and starts a real share', (
    tester,
  ) async {
    final api = await _pump(
      tester,
      (api) => TravelSafetyScreen(
        api: api,
        trip: _trip,
        locate: () async => (latitude: 35.6, longitude: 139.7),
      ),
    );
    expect(find.text('Gọi khẩn cấp ở Nhật Bản'), findsOneWidget);
    expect(find.text('110'), findsOneWidget);
    api.reply = {
      'active': true,
      'expiresAt': DateTime.now()
          .add(const Duration(hours: 2))
          .toUtc()
          .toIso8601String(),
    };
    await _tap(tester, 'safety-share');
    expect(api.writes.single.$3, {
      'latitude': 35.6,
      'longitude': 139.7,
      'durationMinutes': 120,
    });
    expect(find.textContaining('Đang chia sẻ đến'), findsOneWidget);
    await tester.pump(const Duration(minutes: 1));
    expect(api.writes.last.$1, 'PUT');
    await _tap(tester, 'safety-share');
    expect(api.writes.last.$1, 'DELETE');
    expect(find.textContaining('Đang chia sẻ đến'), findsNothing);
  });

  testWidgets('without a position nothing is shared', (tester) async {
    final api = await _pump(
      tester,
      (api) => TravelSafetyScreen(api: api, locate: () async => null),
    );
    expect(find.text('Chọn nơi bạn đang ở'), findsOneWidget);
    await _tap(tester, 'safety-share');
    expect(api.writes, isEmpty);
    expect(find.textContaining('Chưa lấy được vị trí'), findsOneWidget);
  });

  testWidgets('help retries the same alert and reports what was confirmed', (
    tester,
  ) async {
    final api = await _pump(
      tester,
      (api) => TravelSafetyScreen(
        api: api,
        locate: () async => (latitude: 1.0, longitude: 2.0),
      ),
    );
    await _tap(tester, 'safety-help');
    expect(api.writes, isEmpty);
    api.failWrites = true;
    await tester.tap(_dialogButton('Gửi'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Chưa xác nhận được'), findsOneWidget);
    api
      ..failWrites = false
      ..reply = {
        'status': 'partial',
        'recipients': [
          {'userId': 2, 'inApp': true, 'pushStatus': 'failed'},
        ],
      };
    await _tap(tester, 'safety-alert-retry');
    expect(find.textContaining('ứng dụng cho 1 người'), findsOneWidget);
    expect(find.textContaining('có thể chưa tới'), findsOneWidget);
    expect(api.writes, hasLength(2));
    expect(api.writes.first.$3, api.writes.last.$3);
    expect(api.writes.last.$3!['shareLocation'], isTrue);
  });

  testWidgets('an alert that reached nobody says so', (tester) async {
    final api = await _pump(tester, (api) => TravelSafetyScreen(api: api));
    api
      ..failWrites = true
      ..failStatus = 409;
    await _tap(tester, 'safety-safe');
    await tester.tap(_dialogButton('Gửi'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Chưa ai nhận được'), findsOneWidget);
    expect(api.writes.single.$3!['shareLocation'], isFalse);
  });

  testWidgets('trusted contacts invite and accept only what was asked', (
    tester,
  ) async {
    final api = await _pump(tester, (api) => TrustedContactsScreen(api: api));
    expect(find.text('1 trên 3 người'), findsOneWidget);
    await _tap(tester, 'trusted-accept-3');
    expect(api.writes.single.$2, '/api/users/3/trusted-contact/accept');
    expect(api.writes.single.$3, {
      'receiveSafety': true,
      'receiveEmergencyLocation': false,
      'version': 7,
    });
    await _tap(tester, 'trusted-add');
    expect(find.byKey(const ValueKey('trusted-pick-2')), findsNothing);
    await _tap(tester, 'trusted-pick-3');
    await _tap(tester, 'trusted-invite');
    expect(api.writes.last.$1, 'PUT');
    expect(api.writes.last.$2, '/api/users/3/trusted-contact');
  });

  test('emergency numbers survive a lost network', () async {
    final api = _Api();
    addTearDown(api.dispose);
    final records = SafetyRecords(api);
    await records.emergency('JP');
    api.offline = true;
    expect((await records.emergency('JP')).single['phone'], '110');
    await expectLater(records.emergency('KR'), throwsA(isA<ApiError>()));
  });

  test('a missing country invalidates its offline emergency numbers', () async {
    final api = _Api();
    addTearDown(api.dispose);
    final records = SafetyRecords(api);
    await records.emergency('JP');
    api.routes.remove('/api/feed/travel/emergency/JP');
    await expectLater(records.emergency('JP'), throwsA(isA<ApiError>()));
    api.offline = true;
    await expectLater(records.emergency('JP'), throwsA(isA<ApiError>()));
  });

  test('rejects another country in live and cached emergency data', () async {
    final api = _Api();
    addTearDown(api.dispose);
    final records = SafetyRecords(api);
    final wrong = api.routes['/api/feed/travel/emergency/JP'];
    api.routes['/api/feed/travel/emergency/KR'] = wrong;
    await expectLater(records.emergency('KR'), throwsA(isA<ApiError>()));
    await api.storage.write(
      key: 'travel:emergency:KR',
      value: jsonEncode(wrong),
    );
    api.offline = true;
    await expectLater(records.emergency('KR'), throwsA(isA<ApiError>()));
  });

  test('a safety alert is not shown as a post mention', () {
    final items = buildMobileNotifications(
      requests: const [],
      conversations: const [],
      mentions: [
        {'id': 5, 'postId': 0, 'kind': 'safety_help', 'author': 'linh'},
      ],
    );
    expect(items.single.subtitle, 'cần hỗ trợ ngay');
  });
}
