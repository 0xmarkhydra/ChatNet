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

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/api/auth/sessions/list') {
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

void main() {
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
}
