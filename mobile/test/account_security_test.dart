import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/auth_screen.dart';
import 'package:soco/features/settings/data/account_security.dart';
import 'package:soco/features/settings/data/app_permissions.dart';
import 'package:soco/features/settings/presentation/account_recovery_screens.dart';
import 'package:soco/features/settings/presentation/password_change_screen.dart';
import 'package:soco/features/settings/presentation/security_sessions_screen.dart';
import 'package:soco/features/settings/presentation/storage_and_account_screen.dart';
import 'package:soco/features/settings/presentation/two_factor_screen.dart';
import 'package:soco/state/app_providers.dart';

typedef _Reply = dynamic Function(Json? body);

const _wrongCode = ApiError('invalid or used two-factor code', 401);

/// Answers from [replies] and records every call.
class _Api extends Api {
  _Api(this.replies, {bool signedIn = true}) {
    if (signedIn) {
      session = {
        'token': 'old',
        'refreshToken': 'r',
        'user': {'id': 1, 'email': 'minhanh@example.com'},
      };
    }
  }

  final Map<String, _Reply> replies;
  final calls = <(String, Json?)>[];
  int refreshes = 0;
  Json? authenticated;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    calls.add(('$method $path', body));
    final reply = replies['$method $path'];
    if (reply == null) throw StateError('Unexpected $method $path');
    return reply(body);
  }

  @override
  Future<void> refreshToken() async {
    refreshes++;
    session = {...session!, 'token': 'new', 'refreshToken': 'r2'};
  }

  @override
  Future<void> authenticate(Json value) async => authenticated = value;
}

Future<void> _show(WidgetTester t, Widget page) async {
  t.view.physicalSize = const Size(390, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      locale: const Locale('vi'),
      supportedLocales: const [Locale('vi')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: page,
    ),
  );
  await t.pumpAndSettle();
}

Finder _k(String key) => find.byKey(ValueKey(key));

Future<void> _tap(WidgetTester t, String key) async {
  await t.tap(_k(key));
  await t.pumpAndSettle();
}

bool _enabled(WidgetTester t, String key) =>
    t.widget<ButtonStyleButton>(_k(key)).enabled;

class _Permissions extends AppPermissions {
  _Permissions();

  bool? allowed = false;
  int opened = 0;

  @override
  Future<bool?> location() async => allowed;
  @override
  Future<bool?> microphone() async => null;
  @override
  Future<bool> openSettings() async {
    opened++;
    return true;
  }
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('an expired session is renewed, a wrong code is not', () async {
    late _Api api;
    api = _Api({
      'GET /api/auth/2fa': (_) => api.refreshes == 0
          ? throw const ApiError('unauthorized', 401)
          : {'enabled': true},
      'POST /api/auth/2fa/disable': (_) => throw _wrongCode,
    });
    final account = AccountSecurity(api);
    expect((await account.twoFactor())['enabled'], true);
    expect(api.refreshes, 1);
    await expectLater(
      account.confirmTwoFactor('disable', '000000'),
      throwsA(_wrongCode),
    );
    expect(api.refreshes, 1);
    expect(api.calls.length, 3);
  });

  test('error copy, password length and email mask', () {
    expect(accountErrorKey(_wrongCode), 'account.errorTwoFactor');
    expect(
      accountErrorKey(const ApiError('incorrect password verification', 401)),
      'account.errorProof',
    );
    expect(accountErrorKey(const ApiError('x', 429)), 'account.errorTooMany');
    expect(accountErrorKey(StateError('x')), 'account.errorUnavailable');
    expect(validNewPassword('1234567'), false);
    expect(validNewPassword('mậtkhẩu'), true);
    expect(validNewPassword('ậ' * 25), false);
    expect(maskEmail('minhanh@example.com'), 'mi•••@example.com');
    expect(maskEmail('ab@example.com'), 'a•••@example.com');
  });

  testWidgets('password change with the current password', (t) async {
    final api = _Api({
      'PUT /api/auth/password': (_) => {'changedAt': '2026-12-24T00:00:00Z'},
    });
    await _show(
      t,
      PasswordChangeScreen(api: api, hasPassword: true, twoFactorEnabled: true),
    );
    await t.enterText(_k('password-current'), 'old-password');
    await t.enterText(_k('password-new'), 'new-password');
    await t.pump();
    expect(_enabled(t, 'password-save'), false);
    await t.enterText(_k('password-two-factor'), '123456');
    await t.pump();
    await _tap(t, 'password-save');
    expect(api.calls.single.$2, {
      'newPassword': 'new-password',
      'currentPassword': 'old-password',
      'twoFactorCode': '123456',
    });
  });

  testWidgets('password change with an emailed code sends only that proof', (
    t,
  ) async {
    final api = _Api({
      'POST /api/auth/password/code': (_) => {'token': 'tok'},
      'PUT /api/auth/password': (_) => throw const ApiError(
        'incorrect or expired password verification',
        401,
      ),
    });
    await _show(
      t,
      PasswordChangeScreen(
        api: api,
        hasPassword: true,
        twoFactorEnabled: false,
      ),
    );
    await _tap(t, 'password-by-email');
    await _tap(t, 'password-send-code');
    expect(find.textContaining('mi•••@example.com'), findsOneWidget);
    await t.enterText(_k('password-code'), '654321');
    await t.enterText(_k('password-new'), 'new-password');
    await t.pump();
    await _tap(t, 'password-save');
    expect(api.calls.last.$2, {
      'newPassword': 'new-password',
      'token': 'tok',
      'code': '654321',
    });
    expect(find.textContaining('mã đã hết hạn'), findsOneWidget);
    expect(_k('password-save'), findsOneWidget);
  });

  testWidgets('two-factor setup shows the key, then the recovery codes', (
    t,
  ) async {
    final api = _Api({
      'POST /api/auth/2fa/setup': (_) => {
        'secret': 'ABCDEF',
        'otpauthUrl': 'otpauth://totp/x?secret=ABCDEF',
      },
      'POST /api/auth/2fa/enable': (body) => body!['code'] == '111111'
          ? throw _wrongCode
          : {
              'enabled': true,
              'recoveryCodes': ['one', 'two'],
            },
    });
    await _show(t, TwoFactorScreen(api: api, enabled: false));
    await _tap(t, 'two-factor-start');
    expect(find.text('ABCDEF'), findsOneWidget);
    expect(_enabled(t, 'two-factor-enable'), false);
    await t.enterText(_k('two-factor-code'), '111111');
    await t.pump();
    await _tap(t, 'two-factor-enable');
    expect(find.textContaining('Mã xác thực không đúng'), findsOneWidget);
    await t.enterText(_k('two-factor-code'), '222222');
    await t.pump();
    await _tap(t, 'two-factor-enable');
    expect(find.text('one'), findsOneWidget);
    expect(find.text('two'), findsOneWidget);
  });

  testWidgets('turning two-factor off asks first', (t) async {
    final api = _Api({
      'POST /api/auth/2fa/disable': (_) => {'enabled': false},
    });
    await _show(t, TwoFactorScreen(api: api, enabled: true, remaining: 8));
    await t.enterText(_k('two-factor-code'), '123456');
    await t.pump();
    await _tap(t, 'two-factor-disable');
    expect(api.calls, isEmpty);
    await t.tap(find.text('Hủy'));
    await t.pumpAndSettle();
    expect(api.calls, isEmpty);
    await _tap(t, 'two-factor-disable');
    await _tap(t, 'two-factor-off-confirm');
    expect(api.calls.single.$2, {'code': '123456'});
  });

  testWidgets('password sign-in asks for the second step', (t) async {
    final api = _Api({
      'POST /api/auth/login': (_) => {
        'twoFactorRequired': true,
        'ticket': 'tick',
      },
      'POST /api/auth/2fa/verify': (_) => {'token': 'signed-in'},
    }, signedIn: false);
    var signedIn = 0;
    await _show(
      t,
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: AuthScreen(
          api: api,
          onAuthenticated: () => signedIn++,
          onDemo: () {},
        ),
      ),
    );
    await _tap(t, 'auth-method-password');
    await t.enterText(_k('auth-email-input'), 'minhanh@example.com');
    await t.enterText(_k('auth-password-input'), 'old-password');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(signedIn, 0);
    expect(api.authenticated, isNull);
    await t.enterText(_k('sign-in-two-factor-code'), '123456');
    await t.pump();
    await _tap(t, 'sign-in-two-factor-verify');
    expect(api.calls.last.$2, {'ticket': 'tick', 'code': '123456'});
    expect(api.authenticated, {'token': 'signed-in'});
    expect(signedIn, 1);
  });

  testWidgets('password reset asks for the second factor only when needed', (
    t,
  ) async {
    final api = _Api({
      'POST /api/auth/password/forgot': (_) => {'token': 'tok'},
      'POST /api/auth/password/reset': (body) =>
          body!.containsKey('twoFactorCode') ? {'ok': true} : throw _wrongCode,
    }, signedIn: false);
    await _show(t, PasswordResetScreen(api: api, email: 'minhanh@example.com'));
    await _tap(t, 'reset-send-code');
    await t.enterText(_k('reset-code'), '654321');
    await t.enterText(_k('reset-new'), 'new-password');
    await t.pump();
    expect(_k('reset-two-factor'), findsNothing);
    await _tap(t, 'reset-save');
    await t.enterText(_k('reset-two-factor'), '123456');
    await t.pump();
    await _tap(t, 'reset-save');
    expect(api.calls.last.$2, {
      'token': 'tok',
      'code': '654321',
      'newPassword': 'new-password',
      'twoFactorCode': '123456',
    });
  });

  testWidgets('security screen renews the session before listing devices', (
    t,
  ) async {
    late _Api api;
    api = _Api({
      'GET /api/auth/password': (_) => api.refreshes == 0
          ? throw const ApiError('unauthorized', 401)
          : {'hasPassword': true, 'changedAt': '2026-10-02T12:00:00Z'},
      'GET /api/auth/2fa': (_) => {
        'enabled': true,
        'recoveryCodesRemaining': 8,
      },
      'POST /api/auth/sessions/list': (_) => [],
      'GET /api/privacy': (_) => <String, dynamic>{},
      'GET /api/preferences': (_) => <String, dynamic>{},
    });
    await _show(t, SecuritySessionsScreen(api: api));
    expect(find.text('Đổi lần cuối 2/10/2026'), findsOneWidget);
    expect(find.text('Còn 8 mã'), findsOneWidget);
    expect(
      api.calls
          .firstWhere((call) => call.$1 == 'POST /api/auth/sessions/list')
          .$2,
      {'refreshToken': 'r2'},
    );
  });

  testWidgets('permissions show the real state and refresh on return', (
    t,
  ) async {
    final permissions = _Permissions();
    await _show(
      t,
      StorageAndAccountScreen(initialSection: 2, permissions: permissions),
    );
    Finder state(String row, String text) =>
        find.descendant(of: _k('permission-$row'), matching: find.text(text));
    expect(state('location', 'Chưa cho phép'), findsOneWidget);
    expect(state('microphone', 'Xem trong Cài đặt của máy'), findsOneWidget);
    await _tap(t, 'permission-location');
    expect(permissions.opened, 1);
    permissions.allowed = true;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await t.pumpAndSettle();
    expect(state('location', 'Đã cho phép'), findsOneWidget);
  });
}
