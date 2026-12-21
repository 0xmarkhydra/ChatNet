import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/auth_copy.dart';
import 'package:soco/auth_screen.dart';
import 'package:soco/demo.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

const _otpField = ValueKey('auth-otp-input');
const _verify = ValueKey('auth-otp-verify');

class _OtpDemoApi extends DemoApi {
  _OtpDemoApi(this.lifetime);

  final int lifetime;
  final List<Json> verifications = [];
  int resendCount = 0;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' &&
        (path == '/api/auth/email/start' || path == '/api/auth/email/resend')) {
      if (path.endsWith('/resend')) resendCount++;
      return {
        'verificationToken': 'fixture-$resendCount',
        'emailMasked': 'a***@example.invalid',
        'expiresInSeconds': lifetime,
      };
    }
    if (method == 'POST' && path == '/api/auth/email/verify') {
      verifications.add({...?body});
      return {
        'token': 'fixture-access',
        'refreshToken': 'fixture-refresh',
        'user': {'id': 1, 'username': 'fixture'},
      };
    }
    return super.request(method, path, body);
  }

  @override
  Future<void> authenticate(Json value) async {
    session = value;
  }
}

Future<void> _openOtp(
  WidgetTester tester,
  _OtpDemoApi api,
  VoidCallback onAuthenticated, {
  Size size = const Size(390, 844),
}) async {
  tester.binding.platformDispatcher.localeTestValue = const Locale('vi');
  addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [apiProvider.overrideWithValue(api)],
      child: MaterialApp(
        theme: buildSocoTheme(),
        home: AuthScreen(
          api: api,
          onAuthenticated: onAuthenticated,
          onDemo: () {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final otpMethod = find.byKey(const ValueKey('auth-method-otp'));
  await tester.ensureVisible(otpMethod);
  await tester.pumpAndSettle();
  await tester.tap(otpMethod);
  await tester.pumpAndSettle();
  final email = find.byKey(const ValueKey('auth-email-input'));
  await tester.ensureVisible(email);
  await tester.enterText(email, 'alice@example.invalid');
  final start = find.text(authCopy['vi']!['sendOTP']!);
  await tester.ensureVisible(start);
  await tester.tap(start);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'FigCraft OTP keeps masking, digits-only input and verification',
    (tester) async {
      final api = _OtpDemoApi(120);
      var authenticated = 0;
      await _openOtp(tester, api, () => authenticated++);
      final field = find.byKey(_otpField);
      final button = find.byKey(_verify);
      expect(find.textContaining('a***@example.invalid'), findsOneWidget);
      expect(find.textContaining('alice@example.invalid'), findsNothing);
      expect(
        tester.getSize(find.byKey(const ValueKey('auth-otp-frame'))).height,
        closeTo(58, 0.1),
      );
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      await tester.enterText(field, '1x23');
      await tester.pump();
      expect(tester.widget<TextField>(field).controller!.text, '123');
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      await tester.enterText(field, '012345');
      await tester.pump();
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(api.verifications.single, {
        'token': 'fixture-0',
        'code': '012345',
      });
      expect(authenticated, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('expired OTP stays blocked on a narrow viewport; resend clears', (
    tester,
  ) async {
    final api = _OtpDemoApi(4);
    await _openOtp(
      tester,
      api,
      () => fail('Expired OTP must not verify'),
      size: const Size(320, 568),
    );
    final field = find.byKey(_otpField);
    final button = find.byKey(_verify);
    await tester.enterText(field, '999999');
    await tester.pump(const Duration(seconds: 5));
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    expect(api.verifications, isEmpty);
    final resend = find.text(authCopy['vi']!['resend']!);
    await tester.ensureVisible(resend);
    await tester.tap(resend);
    await tester.pumpAndSettle();
    expect(api.resendCount, 1);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
