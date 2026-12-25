part of '../../../../auth_screen.dart';

/// Method chooser and the registration form.
extension _AuthChooser on _AuthScreenState {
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
        () => _rebuild(() {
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
        () => _rebuild(() {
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
              : () => _rebuild(() {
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
      onChanged: (_) => _rebuild(() {}),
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
                  : () => _rebuild(() => showPassword = !showPassword),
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
                  : () => _rebuild(() {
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
}
