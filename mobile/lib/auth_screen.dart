import 'package:soco/core/widgets/app_icon.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:soco/core/theme/sovo_font.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'state/app_providers.dart';

import 'api.dart';
import 'auth_copy.dart';
import 'core/theme/sovo_colors.dart';
import 'core/widgets/sky_scene.dart';
import 'core/widgets/sovo_card.dart';
import 'features/settings/presentation/account_recovery_screens.dart';
import 'localization.dart' show UiTranslations;
import 'widgets.dart' show SocoLogo;
import 'package:flutter/services.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({
    super.key,
    required this.api,
    required this.onAuthenticated,
    required this.onDemo,
    this.reauthenticationRequired = false,
  });

  final Api api;
  final VoidCallback onAuthenticated;
  final VoidCallback onDemo;
  final bool reauthenticationRequired;

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final emailController = TextEditingController();
  final otpController = TextEditingController();
  final passwordController = TextEditingController();
  final emailFocus = FocusNode();
  final passwordFocus = FocusNode();
  final otpFocus = FocusNode();
  final nameController = TextEditingController();
  final usernameController = TextEditingController();
  final regPasswordController = TextEditingController();
  final nameFocus = FocusNode();
  final usernameFocus = FocusNode();
  final regPasswordFocus = FocusNode();
  bool registering = false;
  bool chooser = true;
  bool passwordLogin = true;
  bool showPassword = false;
  String? verificationToken;
  String maskedEmail = '';
  int secondsLeft = 0;
  bool busy = false;
  String error = '';
  Timer? timer;
  String locale = 'vi';
  bool rememberEmail = false;
  bool preferenceTouched = false;
  bool localeTouched = false;
  static const inputHeight = 60.0;
  static const passwordToggleSize = 44.0;
  Color get blue => context.sovo.accent;
  Color get muted => context.sovo.text2;
  Color get line => context.sovo.line;
  String tr(String key) => authCopy[locale]![key]!;

  @override
  void initState() {
    super.initState();
    final device =
        WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    if (authLanguages.containsKey(device)) locale = device;
    _restorePreferences();
  }

  Future<void> _restorePreferences() async {
    try {
      final stored = await widget.api.storage.read(key: 'auth.locale');
      final email = await widget.api.storage.read(key: 'auth.rememberedEmail');
      if (!mounted) return;
      setState(() {
        if (!localeTouched && authLanguages.containsKey(stored)) {
          locale = stored!;
        }
        if (!preferenceTouched &&
            emailController.text.isEmpty &&
            email != null) {
          rememberEmail = true;
          emailController.text = email;
        }
      });
    } catch (_) {
      /* Preferences are optional. */
    }
  }

  Future<void> _save(String key, String? value) async {
    try {
      if (value == null) {
        await widget.api.storage.delete(key: key);
      } else {
        await widget.api.storage.write(key: key, value: value);
      }
    } catch (_) {
      /* Authentication works without local storage. */
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    emailController.dispose();
    otpController.dispose();
    passwordController.dispose();
    emailFocus.dispose();
    passwordFocus.dispose();
    otpFocus.dispose();
    nameController.dispose();
    usernameController.dispose();
    regPasswordController.dispose();
    nameFocus.dispose();
    usernameFocus.dispose();
    regPasswordFocus.dispose();
    super.dispose();
  }

  void _startTimer(int seconds) {
    timer?.cancel();
    setState(() => secondsLeft = seconds);
    timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (secondsLeft <= 1) {
        timer.cancel();
        setState(() => secondsLeft = 0);
      } else {
        setState(() => secondsLeft--);
      }
    });
  }

  Future<void> _loginWithPassword() async {
    final email = emailController.text.trim();
    if (!email.contains('@') || passwordController.text.isEmpty) {
      setState(() => error = tr('loginInvalid'));
      return;
    }
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final result = object(
        await widget.api.request('POST', '/api/auth/login', {
          'email': email,
          'password': passwordController.text,
        }),
      );
      if (result['twoFactorRequired'] == true) {
        if (!await _secondStep('${result['ticket']}')) return;
      } else {
        await widget.api.authenticate(result);
      }
      unawaited(_save('auth.rememberedEmail', rememberEmail ? email : null));
      passwordController.clear();
      if (mounted) widget.onAuthenticated();
    } on ApiError catch (cause) {
      if (mounted) {
        setState(
          () => error = cause.status == 401
              ? tr('loginInvalid')
              : cause.toString(),
        );
      }
    } catch (cause) {
      if (mounted) setState(() => error = tr('loginFailed'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<T?> _open<T>(Widget page) => Navigator.of(context).push<T>(
    MaterialPageRoute(
      builder: (_) =>
          UiTranslations(messages: const {}, locale: locale, child: page),
    ),
  );

  Future<bool> _secondStep(String ticket) async =>
      await _open<bool>(
        TwoFactorSignInScreen(api: widget.api, ticket: ticket),
      ) ==
      true;

  Future<void> _resetPassword() async {
    final email = await _open<String>(
      PasswordResetScreen(api: widget.api, email: emailController.text.trim()),
    );
    if (email == null || !mounted) return;
    setState(() {
      emailController.text = email;
      passwordController.clear();
      error = '';
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          t2(
            'Đã đặt mật khẩu mới. Hãy đăng nhập lại.',
            'New password saved. Sign in again.',
          ),
        ),
      ),
    );
  }

  static final _usernamePattern = RegExp(
    r'^[a-z0-9][a-z0-9_.-]{1,30}[a-z0-9]$',
  );

  Future<void> _register() async {
    if (busy) return;
    final email = emailController.text.trim();
    final username = usernameController.text.trim().toLowerCase();
    if (nameController.text.trim().isEmpty ||
        !_usernamePattern.hasMatch(username) ||
        !email.contains('@') ||
        regPasswordController.text.length < 8) {
      setState(
        () => error = t2(
          'Nhập đủ họ tên, tên người dùng (3-32 ký tự a-z, 0-9, . _ -), email hợp lệ và mật khẩu từ 8 ký tự.',
          'Enter your name, a username (3-32 chars a-z, 0-9, . _ -), a valid email and a password of 8+ characters.',
        ),
      );
      return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final challenge = await ref
          .read(emailAuthProvider.notifier)
          .startRegistration(
            email: email,
            username: username,
            displayName: nameController.text,
            password: regPasswordController.text,
          );
      if (!mounted) return;
      verificationToken = challenge.verificationToken;
      maskedEmail = challenge.emailMasked;
      _startTimer(challenge.expiresInSeconds);
    } catch (value) {
      error = value.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  int get _passwordScore {
    final value = regPasswordController.text;
    var score = 0;
    if (value.length >= 8) score++;
    if (value.length >= 12) score++;
    if (RegExp(r'[A-Z]').hasMatch(value) && RegExp(r'[a-z]').hasMatch(value)) {
      score++;
    }
    if (RegExp(r'\d').hasMatch(value) &&
        RegExp(r'[^A-Za-z0-9]').hasMatch(value)) {
      score++;
    }
    return score;
  }

  Future<void> _start() async {
    if (busy) return;
    if (!emailController.text.contains('@')) {
      setState(() => error = tr('emailInvalid'));
      return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final challenge = await ref
          .read(emailAuthProvider.notifier)
          .start(emailController.text.trim());
      if (!mounted) return;
      verificationToken = challenge.verificationToken;
      maskedEmail = challenge.emailMasked;
      _startTimer(challenge.expiresInSeconds);
    } catch (value) {
      error = value.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _verify() async {
    final code = otpController.text.trim();
    if (busy ||
        secondsLeft <= 0 ||
        code.length != 6 ||
        verificationToken == null) {
      return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final ticket = await ref.read(emailAuthProvider.notifier).verify(code);
      if (!mounted) return;
      if (ticket != null) {
        // The emailed code is spent, so a cancelled second step starts over.
        timer?.cancel();
        otpController.clear();
        ref.read(emailAuthProvider.notifier).reset();
        setState(() => verificationToken = null);
        if (!await _secondStep(ticket) || !mounted) return;
        ref.invalidate(sessionSnapshotProvider);
      }
      unawaited(
        _save(
          'auth.rememberedEmail',
          rememberEmail ? emailController.text.trim() : null,
        ),
      );
      otpController.clear();
      timer?.cancel();
      widget.onAuthenticated();
    } catch (value) {
      error = value.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _resend() async {
    if (busy || verificationToken == null) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final challenge = await ref.read(emailAuthProvider.notifier).resend();
      if (!mounted) return;
      verificationToken = challenge.verificationToken;
      maskedEmail = challenge.emailMasked;
      otpController.clear();
      _startTimer(challenge.expiresInSeconds);
    } catch (value) {
      error = value.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget label(String value) => Text(
    value,
    style: TextStyle(color: muted, fontSize: 12, fontWeight: FontWeight.w700),
  );

  Widget field({
    required String title,
    required TextField input,
    required FocusNode focus,
    required String frameKey,
    Widget? trailing,
    double height = inputHeight,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      label(title),
      const SizedBox(height: 4),
      SizedBox(
        height: height,
        width: double.infinity,
        child: ListenableBuilder(
          listenable: focus,
          builder: (context, child) => DecoratedBox(
            key: ValueKey(frameKey),
            decoration: BoxDecoration(
              color: context.sovo.surface,
              borderRadius: BorderRadius.circular(
                height == inputHeight ? 18 : 16,
              ),
              border: Border.all(
                color: focus.hasFocus ? context.sovo.primary : line,
                width: focus.hasFocus ? 1.5 : 1,
              ),
            ),
            child: child,
          ),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: busy ? null : focus.requestFocus,
            child: Padding(
              padding: const EdgeInsets.only(left: 16, right: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: input),
                  if (trailing != null) ...[
                    const SizedBox(width: 8),
                    SizedBox.square(
                      dimension: passwordToggleSize,
                      child: trailing,
                    ),
                  ] else
                    const SizedBox(width: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );

  // The outer frame paints the full-height border independently of
  // InputDecorator's intrinsic text layout and the app's input theme.
  InputDecoration decoration(String hint) => InputDecoration(
    hintText: hint,
    filled: false,
    isCollapsed: true,
    isDense: true,
    contentPadding: EdgeInsets.zero,
    border: InputBorder.none,
    enabledBorder: InputBorder.none,
    disabledBorder: InputBorder.none,
    focusedBorder: InputBorder.none,
    errorBorder: InputBorder.none,
    focusedErrorBorder: InputBorder.none,
    hintStyle: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      color: context.sovo.text3,
    ),
  );

  Widget outline(
    String title,
    VoidCallback? action, {
    Key? key,
    Widget? icon,
    bool switchMode = false,
  }) {
    return OutlinedButton(
      key: key,
      onPressed: action,
      style: OutlinedButton.styleFrom(
        minimumSize: Size(0, switchMode ? 48 : 52),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        disabledForegroundColor: context.sovo.text,
        disabledBackgroundColor: context.sovo.surface,
        foregroundColor: switchMode ? blue : context.sovo.text,
        backgroundColor: switchMode
            ? context.sovo.primarySoft
            : context.sovo.surface,
        side: BorderSide(color: switchMode ? context.sovo.line : line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: TextStyle(
          fontFamily: kSovoFontFamily,
          fontSize:
              switchMode ||
                  MediaQuery.sizeOf(context).width < 360 ||
                  MediaQuery.sizeOf(context).width >= 768
              ? 13
              : 12,
          fontWeight: switchMode ? FontWeight.w700 : FontWeight.w700,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[icon, const SizedBox(width: 8)],
          Flexible(child: Text(title, textAlign: TextAlign.center)),
        ],
      ),
    );
  }

  Widget submit(String title, VoidCallback? action) => Opacity(
    opacity: action == null ? .6 : 1,
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: context.sovo.primary,
      ),
      child: FilledButton(
        onPressed: action,
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 52),
          backgroundColor: Colors.transparent,
          disabledBackgroundColor: Colors.transparent,
          disabledForegroundColor: Colors.white,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: Colors.white,
          textStyle: const TextStyle(
            fontFamily: 'Be Vietnam Pro',
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
        child: Text(title),
      ),
    ),
  );

  Widget message(String text, {bool alert = false}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: alert
          ? Theme.of(context).colorScheme.errorContainer
          : context.sovo.surface2,
      border: Border.all(
        color: alert ? Theme.of(context).colorScheme.errorContainer : line,
      ),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Semantics(
      liveRegion: alert,
      child: Text(
        text,
        style: TextStyle(
          color: alert ? Theme.of(context).colorScheme.onErrorContainer : muted,
          fontSize: 12,
          height: 1.45,
        ),
      ),
    ),
  );

  void toggleMethod() => setState(() {
    passwordLogin = !passwordLogin;
    showPassword = false;
    error = '';
  });

  String t2(String vi, String en) => switch (locale) {
    'vi' => vi,
    'en' => en,
    _ => authMethodCopy[en]?[locale] ?? en,
  };

  void _unavailable() => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(tr('googleUnavailable'))));

  Widget _methodRow(
    Key key,
    IconData icon,
    Color color,
    String title,
    String subtitle,
    VoidCallback onTap, {
    bool primary = false,
  }) => Material(
    color: primary ? context.sovo.primary : context.sovo.surface,
    borderRadius: BorderRadius.circular(18),
    child: InkWell(
      key: key,
      borderRadius: BorderRadius.circular(18),
      onTap: busy ? null : onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: primary ? context.sovo.primary : line),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: primary ? Colors.white : color,
                borderRadius: BorderRadius.circular(14),
              ),
              child: AppIcon(
                icon,
                color: primary ? const Color(0xffea4335) : Colors.white,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: primary ? Colors.white : context.sovo.text,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: primary ? SkyColors.inkSoft : muted,
                    ),
                  ),
                ],
              ),
            ),
            AppIcon(
              LucideIcons.chevronRight,
              color: primary ? Colors.white : muted,
            ),
          ],
        ),
      ),
    ),
  );

  Widget _chooser() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      Text(
        t2('Chào mừng đến Sovo', 'Welcome to Sovo'),
        style: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w700,
          color: context.sovo.text,
        ),
      ),
      Text(
        t2(
          'Chọn cách đăng nhập nhanh nhất cho bạn.',
          'Pick the fastest way to sign in.',
        ),
        style: TextStyle(fontSize: 14, color: muted),
      ),
      const SizedBox(height: 4),
      _methodRow(
        const ValueKey('auth-method-gmail'),
        LucideIcons.mail,
        blue,
        t2('Tiếp tục với Gmail', 'Continue with Gmail'),
        t2('Dùng tài khoản Google của bạn', 'Use your Google account'),
        _unavailable,
        primary: true,
      ),
      _methodRow(
        const ValueKey('auth-method-password'),
        LucideIcons.lock,
        const Color(0xff8b5cf6),
        t2('Đăng nhập bằng mật khẩu', 'Sign in with password'),
        t2('Dùng email hoặc tên người dùng', 'Use email or username'),
        () => setState(() {
          chooser = false;
          passwordLogin = true;
          error = '';
        }),
      ),
      _methodRow(
        const ValueKey('auth-method-otp'),
        LucideIcons.mailOpen,
        blue,
        t2('Nhận mã OTP qua Gmail', 'Get an OTP by email'),
        t2('Mã 6 số gửi tới hộp thư', '6-digit code sent to your inbox'),
        () => setState(() {
          chooser = false;
          passwordLogin = false;
          error = '';
        }),
      ),
      _methodRow(
        const ValueKey('auth-method-phone'),
        LucideIcons.smartphone,
        const Color(0xff059669),
        t2('Đăng nhập bằng số điện thoại', 'Sign in with phone'),
        t2('Xác thực qua tin nhắn SMS', 'Verify by SMS'),
        _unavailable,
      ),
      Center(
        child: TextButton(
          key: const ValueKey('auth-mode'),
          onPressed: busy
              ? null
              : () => setState(() {
                  registering = true;
                  passwordLogin = true;
                  error = '';
                }),
          child: Text.rich(
            TextSpan(
              text: t2('Chưa có tài khoản? ', 'No account yet? '),
              style: TextStyle(color: muted, fontSize: 14),
              children: [
                TextSpan(
                  text: t2('Tạo tài khoản', 'Create account'),
                  style: TextStyle(color: blue, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      ),
      Text(
        t2(
          'Bằng việc tiếp tục, bạn đồng ý với Điều khoản và Chính sách quyền riêng tư.',
          'By continuing you agree to the Terms and Privacy Policy.',
        ),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, color: muted),
      ),
    ],
  );

  Widget _registerForm() {
    TextField input(
      String key,
      TextEditingController c,
      FocusNode f,
      String hint, {
      bool secret = false,
      TextInputType? type,
      List<String>? hints,
    }) => TextField(
      key: ValueKey(key),
      controller: c,
      focusNode: f,
      enabled: !busy,
      obscureText: secret && !showPassword,
      keyboardType: type,
      autofillHints: hints,
      textAlignVertical: TextAlignVertical.center,
      onChanged: (_) => setState(() {}),
      style: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: context.sovo.text,
      ),
      decoration: decoration(hint),
    );
    final score = _passwordScore;
    final strengthColor = score >= 3
        ? const Color(0xff16a34a)
        : score == 2
        ? const Color(0xfff59e0b)
        : const Color(0xffef4444);
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(
            t2('Tạo tài khoản mới', 'Create a new account'),
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: context.sovo.text,
            ),
          ),
          field(
            title: t2('Họ và tên', 'Full name'),
            focus: nameFocus,
            frameKey: 'auth-name-frame',
            input: input(
              'auth-name-input',
              nameController,
              nameFocus,
              'Nguyễn Minh Anh',
              type: TextInputType.name,
              hints: const [AutofillHints.name],
            ),
          ),
          field(
            title: t2('Tên người dùng', 'Username'),
            focus: usernameFocus,
            frameKey: 'auth-username-frame',
            input: input(
              'auth-username-input',
              usernameController,
              usernameFocus,
              'minhanh.design',
              hints: const [AutofillHints.newUsername],
            ),
          ),
          field(
            title: 'Email',
            focus: emailFocus,
            frameKey: 'auth-email-frame',
            input: input(
              'auth-email-input',
              emailController,
              emailFocus,
              'name@example.com',
              type: TextInputType.emailAddress,
              hints: const [AutofillHints.email],
            ),
          ),
          field(
            title: tr('password'),
            focus: regPasswordFocus,
            frameKey: 'auth-register-password-frame',
            input: input(
              'auth-register-password-input',
              regPasswordController,
              regPasswordFocus,
              tr('passwordPlaceholder'),
              secret: true,
              hints: const [AutofillHints.newPassword],
            ),
            trailing: IconButton(
              tooltip: tr(showPassword ? 'hidePassword' : 'showPassword'),
              onPressed: busy
                  ? null
                  : () => setState(() => showPassword = !showPassword),
              icon: AppIcon(
                showPassword ? LucideIcons.eyeOff : LucideIcons.eye,
                size: 21,
                color: muted,
              ),
            ),
          ),
          Row(
            spacing: 6,
            children: [
              for (var i = 0; i < 4; i++)
                Expanded(
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: regPasswordController.text.isNotEmpty && i < score
                          ? strengthColor
                          : line,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              if (regPasswordController.text.isNotEmpty)
                Text(
                  score >= 3
                      ? t2('Mạnh', 'Strong')
                      : score == 2
                      ? t2('Khá', 'Fair')
                      : t2('Yếu', 'Weak'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: strengthColor,
                  ),
                ),
            ],
          ),
          if (error.isNotEmpty) message(error, alert: true),
          submit(
            busy
                ? tr('sending')
                : t2('Tạo tài khoản Sovo', 'Create Sovo account'),
            busy ? null : _register,
          ),
          Row(
            spacing: 10,
            children: [
              Expanded(child: Divider(color: line)),
              Text(
                t2('hoặc đăng ký nhanh', 'or sign up quickly'),
                style: TextStyle(fontSize: 12, color: muted),
              ),
              Expanded(child: Divider(color: line)),
            ],
          ),
          Tooltip(
            message: tr('googleUnavailable'),
            child: outline(
              t2('Tiếp tục với Gmail', 'Continue with Gmail'),
              null,
              icon: const AppIcon(LucideIcons.mail, size: 18),
            ),
          ),
          Center(
            child: TextButton(
              key: const ValueKey('auth-mode'),
              onPressed: busy
                  ? null
                  : () => setState(() {
                      registering = false;
                      chooser = true;
                      error = '';
                    }),
              child: Text.rich(
                TextSpan(
                  text: t2('Đã có tài khoản? ', 'Already have an account? '),
                  style: TextStyle(color: muted, fontSize: 14),
                  children: [
                    TextSpan(
                      text: t2('Đăng nhập', 'Sign in'),
                      style: TextStyle(
                        color: blue,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget form() {
    if (registering) return _registerForm();
    if (chooser) return _chooser();
    final password = passwordLogin && !registering;
    final tablet = MediaQuery.sizeOf(context).width >= 768;
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          if (!registering)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('auth-back-methods'),
                onPressed: busy ? null : () => setState(() => chooser = true),
                icon: const AppIcon(LucideIcons.arrowLeft, size: 18),
                label: Text(t2('Chọn cách khác', 'Other methods')),
                style: TextButton.styleFrom(
                  foregroundColor: muted,
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 44),
                ),
              ),
            ),
          if (tablet)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(registering ? 'createSocco' : 'welcome'),
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  tr(registering ? 'connectEmail' : 'discoverCommunity'),
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
            ),
          SovoSegmented<bool>(
            items: {
              true: tr('password'),
              false: t2('Mã qua email', 'Email code'),
            },
            value: passwordLogin,
            itemKey: (value) => ValueKey(
              value == passwordLogin
                  ? 'auth-current-method'
                  : 'auth-toggle-method',
            ),
            onChanged: (value) {
              if (!busy && value != passwordLogin) toggleMethod();
            },
          ),
          field(
            title: 'Email',
            focus: emailFocus,
            frameKey: 'auth-email-frame',
            input: TextField(
              key: const ValueKey('auth-email-input'),
              controller: emailController,
              focusNode: emailFocus,
              textAlignVertical: TextAlignVertical.center,
              enabled: !busy,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: context.sovo.text,
              ),
              inputFormatters: [LengthLimitingTextInputFormatter(254)],
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              onChanged: (_) => preferenceTouched = true,
              textInputAction: password
                  ? TextInputAction.next
                  : TextInputAction.done,
              onSubmitted: password ? null : (_) => _start(),
              decoration: decoration('name@example.com'),
            ),
          ),
          if (password) ...[
            field(
              title: tr('password'),
              focus: passwordFocus,
              frameKey: 'auth-password-frame',
              input: TextField(
                key: const ValueKey('auth-password-input'),
                controller: passwordController,
                focusNode: passwordFocus,
                textAlignVertical: TextAlignVertical.center,
                enabled: !busy,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: context.sovo.text,
                ),
                obscureText: !showPassword,
                autofillHints: const [AutofillHints.password],
                onSubmitted: (_) => _loginWithPassword(),
                decoration: decoration(tr('passwordPlaceholder')),
              ),
              trailing: IconButton(
                key: const ValueKey('auth-show-password'),
                tooltip: tr(showPassword ? 'hidePassword' : 'showPassword'),
                onPressed: busy
                    ? null
                    : () => setState(() => showPassword = !showPassword),
                style: IconButton.styleFrom(
                  backgroundColor: showPassword
                      ? context.sovo.primarySoft
                      : context.sovo.surface2,
                  foregroundColor: showPassword ? blue : muted,
                  disabledForegroundColor: context.sovo.text3,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: EdgeInsets.zero,
                  minimumSize: const Size.square(passwordToggleSize),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: AppIcon(
                  showPassword ? LucideIcons.eyeOff : LucideIcons.eye,
                  size: 21,
                ),
              ),
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: busy
                      ? null
                      : () {
                          setState(() {
                            preferenceTouched = true;
                            rememberEmail = !rememberEmail;
                          });
                          if (!rememberEmail) {
                            _save('auth.rememberedEmail', null);
                          }
                        },
                  icon: AppIcon(
                    rememberEmail
                        ? LucideIcons.squareCheck
                        : LucideIcons.square,
                    size: 18,
                  ),
                  label: Text(tr('rememberEmail')),
                  style: TextButton.styleFrom(
                    foregroundColor: muted,
                    padding: EdgeInsets.zero,
                    textStyle: const TextStyle(
                      fontFamily: kSovoFontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  key: const ValueKey('auth-forgot-password'),
                  onPressed: busy ? null : _resetPassword,
                  child: Text(
                    tr('forgotPassword'),
                    style: TextStyle(
                      color: context.sovo.accent,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ] else
            message(tr(registering ? 'otpRegisterHint' : 'otpLoginHint')),
          if (error.isNotEmpty) message(error, alert: true),
          submit(
            tr(
              busy
                  ? (password ? 'signingIn' : 'sending')
                  : password
                  ? 'signIn'
                  : registering
                  ? 'sendVerify'
                  : 'sendOTP',
            ),
            busy
                ? null
                : password
                ? _loginWithPassword
                : _start,
          ),
          Row(
            spacing: 10,
            children: [
              Expanded(child: Divider(color: line)),
              Text(
                tr('or').toUpperCase(),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                  color: muted,
                ),
              ),
              Expanded(child: Divider(color: line)),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Tooltip(
                message: tr('googleUnavailable'),
                child: outline(
                  tr('google'),
                  null,
                  icon: const SizedBox.square(
                    dimension: 18,
                    child: CustomPaint(painter: _GoogleAuthIcon()),
                  ),
                ),
              ),
            ],
          ),
          outline(
            tr(registering ? 'signIn' : 'createNewAccount'),
            busy
                ? null
                : () => setState(() {
                    registering = !registering;
                    chooser = true;
                    passwordLogin = true;
                    showPassword = false;
                    error = '';
                  }),
            key: const ValueKey('auth-mode'),
            switchMode: true,
          ),
        ],
      ),
    );
  }

  Widget verification() {
    final time =
        '${(secondsLeft ~/ 60).toString().padLeft(2, '0')}:${(secondsLeft % 60).toString().padLeft(2, '0')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text(
          tr('verifyEmail'),
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
        ),
        Text('${tr('otpSent')} $maskedEmail', style: TextStyle(color: muted)),
        field(
          title: tr('codeLabel'),
          height: 58,
          focus: otpFocus,
          frameKey: 'auth-otp-frame',
          input: TextField(
            key: const ValueKey('auth-otp-input'),
            controller: otpController,
            focusNode: otpFocus,
            autofocus: true,
            enabled: !busy,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 20,
              letterSpacing: 8,
              fontWeight: FontWeight.w700,
            ),
            decoration: decoration('000000'),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _verify(),
          ),
        ),
        Text(
          secondsLeft > 0
              ? tr('otpTime').replaceAll('{time}', time)
              : tr('otpExpired'),
          style: TextStyle(color: muted, fontWeight: FontWeight.w600),
        ),
        if (error.isNotEmpty) message(error, alert: true),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: busy ? null : _resend,
              child: Text(tr('resend')),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () {
                      timer?.cancel();
                      otpController.clear();
                      ref.read(emailAuthProvider.notifier).reset();
                      setState(() {
                        verificationToken = null;
                        error = '';
                      });
                    },
              child: Text(tr('changeEmail')),
            ),
          ],
        ),
        FilledButton(
          key: const ValueKey('auth-otp-verify'),
          onPressed: busy || otpController.text.length != 6 || secondsLeft <= 0
              ? null
              : _verify,
          style: FilledButton.styleFrom(
            backgroundColor: context.sovo.primary,
            foregroundColor: Colors.white,
            minimumSize: const Size(0, 48),
          ),
          child: Text(tr('verifyContinue')),
        ),
        Text(
          tr('otpSafety'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: muted),
        ),
      ],
    );
  }

  bool expanded = false;

  DateTime _toggledAt = DateTime(2000);

  void _setExpanded(bool value) {
    // Ignore scroll echoes while the sheet is still animating.
    if (expanded == value ||
        DateTime.now().difference(_toggledAt).inMilliseconds < 700) {
      return;
    }
    _toggledAt = DateTime.now();
    setState(() => expanded = value);
  }

  bool _onCardScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    if (n is OverscrollNotification) {
      _setExpanded(n.overscroll > 0);
    } else if (n is ScrollUpdateNotification) {
      final delta = n.scrollDelta ?? 0;
      if (delta > 0) {
        _setExpanded(true);
      } else if (delta < 0 && n.metrics.pixels <= 0) {
        _setExpanded(false);
      }
    }
    return false;
  }

  Widget _footer() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 8,
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              tr('language'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: muted,
              ),
            ),
            Container(
              width: 144,
              height: 44,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: context.sovo.surface,
                border: Border.all(color: line),
                borderRadius: BorderRadius.circular(12),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  itemHeight: 48,
                  isDense: true,
                  value: locale,
                  isExpanded: true,
                  dropdownColor: context.sovo.surface,
                  style: TextStyle(
                    fontFamily: 'Be Vietnam Pro',
                    color: muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  // Keep non-selected language labels out of the closed
                  // button's layout; the menu still renders every native name.
                  selectedItemBuilder: (_) => [
                    for (final entry in authLanguages.entries)
                      entry.key == locale
                          ? Text(entry.value)
                          : const SizedBox.shrink(),
                  ],
                  items: authLanguages.entries
                      .map(
                        (e) => DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setState(() {
                        localeTouched = true;
                        locale = value;
                      });
                      _save('auth.locale', value);
                    }
                  },
                ),
              ),
            ),
          ],
        ),
        TextButton(
          onPressed: widget.onDemo,
          child: Text(tr('demo'), style: const TextStyle(fontSize: 12)),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final tablet = media.size.width >= 768;
    final keyboard = media.viewInsets.bottom > 0;
    final open = expanded || keyboard;
    return Scaffold(
      backgroundColor: context.sovo.bg,
      body: LayoutBuilder(
        builder: (context, box) {
          final h = box.maxHeight;
          final compactTop = media.padding.top + 84;
          final restTop = h < (compactTop + 96) * 2
              ? compactTop
              : (tablet ? 260.0 : h * .3)
                    .clamp(compactTop + 96, h * .5)
                    .toDouble();
          return TweenAnimationBuilder<double>(
            tween: Tween(end: open ? compactTop : restTop),
            duration: const Duration(milliseconds: 360),
            curve: Curves.easeOutCubic,
            builder: (context, cardTop, _) => Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: cardTop + 12,
                  child: const SkyBackdrop(scene: SkyScene.chat),
                ),
                Positioned(
                  top: media.padding.top + 14,
                  left: 24,
                  right: 24,
                  child: Row(
                    children: [
                      const SizedBox.square(
                        dimension: 46,
                        child: _AuthBrandIcon(),
                      ),
                      const SizedBox(width: 12),
                      const Text(
                        'Sovo',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -.5,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                if (cardTop > media.padding.top + 120)
                  Positioned(
                    left: 24,
                    right: 24,
                    top: media.padding.top + 76,
                    bottom: h - cardTop + 44,
                    child: Opacity(
                      opacity:
                          ((cardTop - compactTop) /
                                  (restTop - compactTop).clamp(1, 9999))
                              .clamp(0.0, 1.0),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.bottomStart,
                        child: SizedBox(
                          width: box.maxWidth - 48,
                          child: Text(
                            tr('brandSubtitle'),
                            style: const TextStyle(
                              fontSize: 26,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -.4,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  key: const ValueKey('auth-card'),
                  top: cardTop,
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: tablet ? 560 : 520),
                      child: Material(
                        type: MaterialType.transparency,
                        child: NotificationListener<ScrollNotification>(
                          onNotification: _onCardScroll,
                          child: CustomScrollView(
                            physics: const AlwaysScrollableScrollPhysics(
                              parent: ClampingScrollPhysics(),
                            ),
                            slivers: [
                              if (widget.reauthenticationRequired)
                                SliverToBoxAdapter(
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      20,
                                      16,
                                      20,
                                      0,
                                    ),
                                    child: Semantics(
                                      liveRegion: true,
                                      child: message(
                                        tr('sessionRevoked'),
                                        alert: true,
                                      ),
                                    ),
                                  ),
                                ),
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    tablet ? 36 : 20,
                                    tablet ? 28 : 22,
                                    tablet ? 36 : 20,
                                    0,
                                  ),
                                  child: AnimatedSize(
                                    duration: const Duration(milliseconds: 280),
                                    curve: Curves.easeOutCubic,
                                    alignment: Alignment.topCenter,
                                    child: AnimatedSwitcher(
                                      duration: const Duration(
                                        milliseconds: 320,
                                      ),
                                      switchInCurve: Curves.easeOutCubic,
                                      switchOutCurve: Curves.easeInCubic,
                                      layoutBuilder: (current, previous) =>
                                          Stack(
                                            alignment: Alignment.topCenter,
                                            children: [...previous, ?current],
                                          ),
                                      transitionBuilder: (child, animation) =>
                                          FadeTransition(
                                            opacity: animation,
                                            child: SlideTransition(
                                              position: Tween(
                                                begin: const Offset(0, .18),
                                                end: Offset.zero,
                                              ).animate(animation),
                                              child: child,
                                            ),
                                          ),
                                      child: KeyedSubtree(
                                        key: ValueKey(
                                          '${verificationToken != null}-$registering-$chooser-$passwordLogin',
                                        ),
                                        child: verificationToken == null
                                            ? form()
                                            : verification(),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              SliverFillRemaining(
                                hasScrollBody: false,
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: _footer(),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// Brand mark: the same SVG the web app ships (assets/soco-mark.svg).
class _AuthBrandIcon extends StatelessWidget {
  const _AuthBrandIcon();
  @override
  Widget build(BuildContext context) => const SocoLogo(size: 46);
}

class _GoogleAuthIcon extends CustomPainter {
  const _GoogleAuthIcon();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    void draw(Path p, int color) =>
        canvas.drawPath(p, Paint()..color = Color(color));
    draw(
      Path()
        ..moveTo(22.56, 12.25)
        ..relativeCubicTo(0, -.78, -.07, -1.53, -.2, -2.25)
        ..lineTo(12, 10)
        ..relativeLineTo(0, 4.26)
        ..relativeLineTo(5.92, 0)
        ..relativeCubicTo(-.26, 1.37, -1.04, 2.53, -2.21, 3.31)
        ..relativeLineTo(0, 2.77)
        ..relativeLineTo(3.57, 0)
        ..relativeCubicTo(2.08, -1.92, 3.28, -4.74, 3.28, -8.09)
        ..close(),
      0xff4285f4,
    );
    draw(
      Path()
        ..moveTo(12, 23)
        ..relativeCubicTo(2.97, 0, 5.46, -.98, 7.28, -2.66)
        ..relativeLineTo(-3.57, -2.77)
        ..relativeCubicTo(-.98, .66, -2.23, 1.06, -3.71, 1.06)
        ..relativeCubicTo(-2.86, 0, -5.29, -1.93, -6.16, -4.53)
        ..lineTo(2.18, 14.1)
        ..relativeLineTo(0, 2.84)
        ..cubicTo(3.99, 20.53, 7.7, 23, 12, 23)
        ..close(),
      0xff34a853,
    );
    draw(
      Path()
        ..moveTo(5.84, 14.09)
        ..relativeCubicTo(-.22, -.66, -.35, -1.36, -.35, -2.09)
        ..relativeCubicTo(0, -.73, .13, -1.43, .35, -2.09)
        ..lineTo(5.84, 7.06)
        ..lineTo(2.18, 7.06)
        ..cubicTo(1.43, 8.55, 1, 10.22, 1, 12)
        ..relativeCubicTo(0, 1.78, .43, 3.45, 1.18, 4.94)
        ..relativeLineTo(2.85, -2.22)
        ..relativeLineTo(.81, -.63)
        ..close(),
      0xfffbbc05,
    );
    draw(
      Path()
        ..moveTo(12, 5.38)
        ..relativeCubicTo(1.62, 0, 3.06, .56, 4.21, 1.64)
        ..relativeLineTo(3.15, -3.15)
        ..cubicTo(17.45, 2.09, 14.97, 1, 12, 1)
        ..cubicTo(7.7, 1, 3.99, 3.47, 2.18, 7.06)
        ..relativeLineTo(3.66, 2.84)
        ..relativeCubicTo(.87, -2.6, 3.3, -4.52, 6.16, -4.52)
        ..close(),
      0xffea4335,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GoogleAuthIcon oldDelegate) => false;
}
