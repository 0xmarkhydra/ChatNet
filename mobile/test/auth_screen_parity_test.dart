import 'package:soco/core/widgets/app_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/auth_screen.dart';
import 'package:soco/demo.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

class PasswordAuthDemoApi extends DemoApi {
  Json? credentials;
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/api/auth/login') {
      credentials = body;
      if (body?['password'] != 'secure-password') {
        throw const ApiError('Invalid credentials', 401);
      }
      return {
        'token': 'test-token',
        'refreshToken': 'test-refresh',
        'user': {'id': 1, 'username': 'minhanh'},
      };
    }
    return super.request(method, path, body);
  }

  @override
  Future<void> authenticate(Json value) async {
    session = value;
  }
}

Future<void> showAuth(
  WidgetTester tester,
  PasswordAuthDemoApi api,
  VoidCallback onAuthenticated, {
  bool openPassword = true,
}) async {
  tester.binding.platformDispatcher.localeTestValue = const Locale('vi');
  addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);
  tester.view.physicalSize = const Size(390, 844);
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
  if (openPassword) {
    await tester.tap(find.byKey(const ValueKey('auth-method-password')));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('auth subtitle fits above the card on compact Android screens', (
    tester,
  ) async {
    await showAuth(tester, PasswordAuthDemoApi(), () {}, openPassword: false);
    tester.view.padding = FakeViewPadding(top: 44);
    for (final size in [const Size(320, 640), const Size(360, 800)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      final subtitle = find.textContaining('Mạng xã hội');
      final card = find.byType(CustomScrollView).first;
      final end = tester.getBottomRight(subtitle);
      expect(end.dy, lessThanOrEqualTo(tester.getTopLeft(card).dy - 43));
      expect(end.dx, lessThanOrEqualTo(size.width - 23));
      expect(tester.widget<Text>(subtitle).maxLines, isNull);
    }
    tester.view.physicalSize = const Size(800, 360);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('auth-method-password')), findsOneWidget);
  });

  testWidgets('auth artwork is bundled under its actual JPEG format', (
    tester,
  ) async {
    final asset = await rootBundle.load('assets/auth-hero.jpg');
    expect(
      asset.buffer.asUint8List(asset.offsetInBytes, 3),
      orderedEquals([0xff, 0xd8, 0xff]),
    );
  });

  testWidgets('closed language menu does not lay out unselected scripts', (
    tester,
  ) async {
    final api = PasswordAuthDemoApi();
    await showAuth(tester, api, () {}, openPassword: false);
    final picker = find.byWidgetPredicate(
      (widget) =>
          widget is DropdownButton<String> &&
          widget.items?.any((entry) => entry.value == 'ko') == true,
    );
    final scrollable = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(picker, 140, scrollable: scrollable);
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
    final korean = find.text('한국어', skipOffstage: false);
    final japanese = find.text('日本語', skipOffstage: false);
    expect(korean, findsNothing);
    expect(japanese, findsNothing);

    await tester.ensureVisible(picker);
    await tester.tap(picker.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('한국어').hitTestable(), findsOneWidget);
    expect(find.text('日本語').hitTestable(), findsOneWidget);
    await tester.tap(find.text('한국어').hitTestable());
    await tester.pumpAndSettle();
    expect(tester.widget<DropdownButton<String>>(picker).value, 'ko');
    expect(korean, findsOneWidget);
    expect(japanese, findsNothing);
    expect(api.credentials, isNull);
  });

  testWidgets(
    'enlarged mobile fields stay aligned and visibility control stays inside',
    (tester) async {
      await showAuth(tester, PasswordAuthDemoApi(), () {});
      final password = find.byKey(const ValueKey('auth-password-input'));
      final email = find.byKey(const ValueKey('auth-email-input'));
      final emailFrame = find.byKey(const ValueKey('auth-email-frame'));
      final passwordFrame = find.byKey(const ValueKey('auth-password-frame'));
      void expectMatchingFields() {
        final emailRect = tester.getRect(emailFrame);
        final passwordRect = tester.getRect(passwordFrame);
        expect(emailRect.height, closeTo(60, .01));
        expect(passwordRect.size.height, closeTo(emailRect.size.height, .01));
        expect(passwordRect.size.width, closeTo(emailRect.size.width, .01));
        expect(passwordRect.left, emailRect.left);
        expect(passwordRect.right, emailRect.right);
        for (final frame in [emailFrame, passwordFrame]) {
          final decoration =
              tester.widget<DecoratedBox>(frame).decoration as BoxDecoration;
          expect(decoration.color, Colors.white);
          expect(decoration.border, isNotNull);
          expect(decoration.borderRadius, BorderRadius.circular(18));
        }
        for (final field in [email, password]) {
          final decoration = tester.widget<TextField>(field).decoration!;
          expect(decoration.filled, isFalse);
          expect(decoration.border, InputBorder.none);
          expect(decoration.focusedBorder, InputBorder.none);
        }
        final toggleRect = tester.getRect(
          find.byKey(const ValueKey('auth-show-password')),
        );
        expect(toggleRect.width, closeTo(44, .01));
        expect(toggleRect.height, closeTo(44, .01));
        expect(toggleRect.center.dy, passwordRect.center.dy);
        expect(passwordRect.contains(toggleRect.topLeft), isTrue);
        expect(toggleRect.right, passwordRect.right - 8);
        expect(
          tester.getRect(email).center.dy,
          closeTo(emailRect.center.dy, 1),
        );
        expect(
          tester.getRect(password).center.dy,
          closeTo(passwordRect.center.dy, 1),
        );
      }

      expectMatchingFields();
      await tester.tap(password);
      await tester.pumpAndSettle();
      expect(
        (tester.widget<DecoratedBox>(passwordFrame).decoration as BoxDecoration)
            .border,
        Border.all(color: const Color(0xff2563eb), width: 1.5),
      );
      expectMatchingFields();
      expect(tester.widget<TextField>(password).obscureText, isTrue);
      expect(find.byIcon(LucideIcons.eye), findsOneWidget);
      expect(find.byTooltip('Hiện mật khẩu'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('auth-show-password')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(password).obscureText, isFalse);
      expect(find.byIcon(LucideIcons.eyeOff), findsOneWidget);
      expect(find.byTooltip('Ẩn mật khẩu'), findsOneWidget);
      expectMatchingFields();
      await tester.tap(find.byKey(const ValueKey('auth-show-password')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(password).obscureText, isTrue);
    },
  );

  testWidgets('mobile login defaults to password and can switch to email OTP', (
    tester,
  ) async {
    final api = PasswordAuthDemoApi();
    await showAuth(tester, api, () {});
    expect(find.byKey(const ValueKey('auth-password-input')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('auth-toggle-method')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('auth-password-input')), findsNothing);
    expect(find.text('Gửi mã OTP'), findsOneWidget);
  });

  testWidgets('language selector updates login and registration', (
    tester,
  ) async {
    await showAuth(tester, PasswordAuthDemoApi(), () {});
    await tester.dragUntilVisible(
      find.byType(DropdownButton<String>),
      find.byType(CustomScrollView),
      const Offset(0, -150),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();
    expect(find.text('Forgot password?'), findsOneWidget);
    await tester.dragUntilVisible(
      find.byKey(const ValueKey('auth-mode')),
      find.byType(CustomScrollView),
      const Offset(0, -150),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('auth-mode')));
    await tester.pumpAndSettle();
    expect(find.text('Create Sovo account'), findsOneWidget);
  });

  testWidgets('register mode uses email verification and hides password', (
    tester,
  ) async {
    final api = PasswordAuthDemoApi();
    await showAuth(tester, api, () {});
    await tester.dragUntilVisible(
      find.text('Tạo tài khoản mới'),
      find.byType(CustomScrollView),
      const Offset(0, -150),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tạo tài khoản mới'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('auth-password-input')), findsNothing);
    expect(find.text('Tạo tài khoản Sovo'), findsOneWidget);
  });

  testWidgets(
    'password login handles server success without persisting password',
    (tester) async {
      final api = PasswordAuthDemoApi();
      var authenticated = 0;
      await showAuth(tester, api, () => authenticated++);
      await tester.enterText(find.byType(TextField).first, 'demo@example.com');
      await tester.enterText(
        find.byKey(const ValueKey('auth-password-input')),
        'secure-password',
      );
      await tester.tap(find.text('Đăng nhập').last);
      await tester.pumpAndSettle();
      expect(api.credentials?['email'], 'demo@example.com');
      expect(api.credentials?['password'], 'secure-password');
      expect(authenticated, 1);
      expect(api.session?['token'], 'test-token');
    },
  );

  testWidgets('password login shows 401 error without authenticating', (
    tester,
  ) async {
    final api = PasswordAuthDemoApi();
    var authenticated = 0;
    await showAuth(tester, api, () => authenticated++);
    await tester.enterText(find.byType(TextField).first, 'demo@example.com');
    await tester.enterText(
      find.byKey(const ValueKey('auth-password-input')),
      'wrong',
    );
    await tester.tap(find.text('Đăng nhập').last);
    await tester.pumpAndSettle();
    expect(authenticated, 0);
    expect(
      find.textContaining('Email hoặc mật khẩu không đúng'),
      findsOneWidget,
    );
  });
}
