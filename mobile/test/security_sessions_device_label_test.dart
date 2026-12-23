import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/settings/presentation/security_sessions_screen.dart';
import 'package:soco/localization.dart';

class _SessionsFixture extends DemoApi {
  final sessions = <Json>[
    {'id': 'device-current', 'current': true, 'userAgent': null},
    {
      'id': 'device-missing',
      'current': false,
      'userAgent': '  ',
      'lastSeenAt': '2026-12-18T07:05:00Z',
    },
    {
      'id': 'device-other',
      'current': false,
      'userAgent': '  Fixture browser  ',
    },
  ];
  final revoked = <Object?>[];
  int listReads = 0;
  bool failNextList = false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/api/auth/sessions/list') {
      listReads++;
      if (failNextList) {
        failNextList = false;
        throw StateError('internal-session-diagnostic');
      }
      return [
        for (final item in sessions) {...item},
      ];
    }
    if (method == 'GET' &&
        (path == '/api/privacy' || path == '/api/preferences')) {
      return <String, dynamic>{};
    }
    if (method == 'POST' && path == '/api/auth/sessions/revoke') {
      final id = body?['sessionId'];
      revoked.add(id);
      sessions.removeWhere((item) => item['id'] == id);
      return <String, dynamic>{};
    }
    throw StateError('Unexpected session fixture request: $method $path');
  }
}

class _RejectingRevocation extends _SessionsFixture {
  int rejected = 0;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/api/auth/sessions/revoke') {
      rejected++;
      throw StateError('internal-session-action-fixture');
    }
    return super.request(method, path, body);
  }
}

Future<void> _openDeviceStates(
  WidgetTester tester,
  _SessionsFixture api,
) async {
  tester.view.physicalSize = const Size(320, 568);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final platform = tester.binding.platformDispatcher;
  platform.textScaleFactorTestValue = 1.6;
  addTearDown(platform.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    MaterialApp(
      home: UiTranslations(
        messages: const {},
        child: SecuritySessionsScreen(api: api),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('failed revoke shows safe copy and keeps the device listed', (
    tester,
  ) async {
    final api = _RejectingRevocation();
    await _openDeviceStates(tester, api);
    final tile = find.byKey(const ValueKey('security-session-device-other'));
    final revoke = find.descendant(of: tile, matching: find.byType(TextButton));
    await tester.ensureVisible(revoke);
    await tester.pump();
    await tester.tap(revoke.hitTestable());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(api.rejected, 1);
    expect(api.revoked, isEmpty);
    expect(api.listReads, 1);
    expect(tile, findsOneWidget);
    expect(tester.widget<TextButton>(revoke).onPressed, isNotNull);
    expect(
      find.text('Không thể xác nhận thay đổi. Hãy kiểm tra lại cài đặt.'),
      findsOneWidget,
    );
    expect(
      find.textContaining('internal-session-action-fixture'),
      findsNothing,
    );
  });

  for (final (size, locale, scale, unknown) in [
    (const Size(390, 844), 'vi', 1.0, 'Thiết bị chưa rõ'),
    (const Size(320, 568), 'en', 1.6, 'Unknown device'),
  ]) {
    testWidgets(
      'Devices use known labels and preserve revocation at ${size.width}',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final platform = tester.binding.platformDispatcher;
        platform.textScaleFactorTestValue = scale;
        addTearDown(platform.clearTextScaleFactorTestValue);

        final api = _SessionsFixture();
        await tester.pumpWidget(
          MaterialApp(
            home: UiTranslations(
              locale: locale,
              messages: locale == 'en'
                  ? const {'security.title': 'Custom security title'}
                  : const {},
              child: SecuritySessionsScreen(api: api),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(milliseconds: 350));
        expect(tester.takeException(), isNull);

        Finder tile(String name) =>
            find.byKey(ValueKey('security-session-device-$name'));
        Finder revoke(Finder row) =>
            find.descendant(of: row, matching: find.byType(TextButton));
        final current = tile('current');
        final missing = tile('missing');
        final other = tile('other');

        expect(
          find.descendant(of: current, matching: find.text(unknown)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: missing, matching: find.text(unknown)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: other, matching: find.text('Fixture browser')),
          findsOneWidget,
        );
        expect(find.text('null'), findsNothing);
        expect(find.textContaining('security.'), findsNothing);
        expect(
          find.descendant(
            of: current,
            matching: find.text(locale == 'en' ? 'In use' : 'Đang dùng'),
          ),
          findsOneWidget,
        );
        if (locale == 'en') {
          expect(find.text('Custom security title'), findsOneWidget);
        }
        expect(revoke(current), findsNothing);
        expect(revoke(missing), findsOneWidget);
        expect(revoke(other), findsOneWidget);
        expect(api.revoked, isEmpty);

        await tester.ensureVisible(revoke(other));
        await tester.pump();
        await tester.tap(revoke(other));
        await tester.pump();
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(milliseconds: 350));
        expect(tester.takeException(), isNull);
        expect(api.revoked, ['device-other']);
        final scrollable = find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(current, -140, scrollable: scrollable);
        await tester.pump();
        expect(other, findsNothing);
        expect(current, findsOneWidget);
        expect(missing, findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Empty session response shows no fake device or revoke action', (
    tester,
  ) async {
    final api = _SessionsFixture()..sessions.clear();
    await _openDeviceStates(tester, api);
    expect(
      find.text('Chưa có thiết bị đăng nhập để hiển thị.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('security-revoke-others')), findsNothing);
    expect(find.byKey(const ValueKey('security-online')), findsOneWidget);
    expect(api.revoked, isEmpty);
    expect(api.listReads, 1);
  });

  testWidgets('Failed security load hides raw details and retries on demand', (
    tester,
  ) async {
    final api = _SessionsFixture()..failNextList = true;
    await _openDeviceStates(tester, api);
    expect(find.textContaining('internal-session-diagnostic'), findsNothing);
    expect(find.text('Không tải được bảo mật và thiết bị.'), findsOneWidget);
    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.byKey(const ValueKey('security-revoke-others')), findsNothing);
    expect(api.revoked, isEmpty);
    expect(api.listReads, 1);

    final retry = find.widgetWithText(OutlinedButton, 'Thử lại');
    expect(retry.hitTestable(), findsOneWidget);
    expect(tester.getSize(retry).height, greaterThanOrEqualTo(44));
    await tester.tap(retry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);
    expect(api.listReads, 2);
    expect(api.revoked, isEmpty);
    expect(find.text('Không tải được bảo mật và thiết bị.'), findsNothing);
    expect(
      find.byKey(const ValueKey('security-session-device-current')),
      findsOneWidget,
    );
    final online = find.byKey(const ValueKey('security-online'));
    await tester.scrollUntilVisible(
      online,
      180,
      scrollable: find.byType(Scrollable),
    );
    expect(tester.widget<SwitchListTile>(online).onChanged, isNotNull);
    expect(tester.takeException(), isNull);
  });
}
