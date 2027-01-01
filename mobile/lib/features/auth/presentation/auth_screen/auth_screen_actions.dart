part of '../../../../auth_screen.dart';

/// Theme helpers, sign-in, registration and verification requests.
extension _AuthActions on _AuthScreenState {
  Color get blue => context.sovo.accent;

  Color get muted => context.sovo.text2;

  Color get line => context.sovo.line;

  String tr(String key) => authCopy[locale]![key]!;

  Future<void> _restorePreferences() async {
    try {
      final stored = await widget.api.storage.read(key: 'auth.locale');
      final email = await widget.api.storage.read(key: 'auth.rememberedEmail');
      if (!mounted) return;
      _rebuild(() {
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

  void _startTimer(int seconds) {
    timer?.cancel();
    _rebuild(() => secondsLeft = seconds);
    timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (secondsLeft <= 1) {
        timer.cancel();
        _rebuild(() => secondsLeft = 0);
      } else {
        _rebuild(() => secondsLeft--);
      }
    });
  }

  Future<void> _loginWithPassword() async {
    final email = emailController.text.trim();
    if (!email.contains('@') || passwordController.text.isEmpty) {
      _rebuild(() => error = tr('loginInvalid'));
      return;
    }
    if (busy) return;
    _rebuild(() {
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
        _rebuild(
          () => error = cause.status == 401
              ? tr('loginInvalid')
              : cause.toString(),
        );
      }
    } catch (cause) {
      if (mounted) _rebuild(() => error = tr('loginFailed'));
    } finally {
      if (mounted) _rebuild(() => busy = false);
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
    _rebuild(() {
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

  Future<void> _register() async {
    if (busy) return;
    final email = emailController.text.trim();
    final username = usernameController.text.trim().toLowerCase();
    if (nameController.text.trim().isEmpty ||
        !_usernamePattern.hasMatch(username) ||
        !email.contains('@') ||
        regPasswordController.text.length < 8) {
      _rebuild(
        () => error = t2(
          'Nhập đủ họ tên, tên người dùng (3-32 ký tự a-z, 0-9, . _ -), email hợp lệ và mật khẩu từ 8 ký tự.',
          'Enter your name, a username (3-32 chars a-z, 0-9, . _ -), a valid email and a password of 8+ characters.',
        ),
      );
      return;
    }
    _rebuild(() {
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
      if (mounted) _rebuild(() => busy = false);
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
      _rebuild(() => error = tr('emailInvalid'));
      return;
    }
    _rebuild(() {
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
      if (mounted) _rebuild(() => busy = false);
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
    _rebuild(() {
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
        _rebuild(() => verificationToken = null);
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
      if (mounted) _rebuild(() => busy = false);
    }
  }

  Future<void> _resend() async {
    if (busy || verificationToken == null) return;
    _rebuild(() {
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
      if (mounted) _rebuild(() => busy = false);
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

  void toggleMethod() => _rebuild(() {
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
}
