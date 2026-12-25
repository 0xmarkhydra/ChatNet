part of '../../../../auth_screen.dart';

/// Sign-in form, verification and footer.
extension _AuthForm on _AuthScreenState {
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
                onPressed: busy ? null : () => _rebuild(() => chooser = true),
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
                    : () => _rebuild(() => showPassword = !showPassword),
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
                          _rebuild(() {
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
                : () => _rebuild(() {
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
            onChanged: (_) => _rebuild(() {}),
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
                      _rebuild(() {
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

  void _setExpanded(bool value) {
    // Ignore scroll echoes while the sheet is still animating.
    if (expanded == value ||
        DateTime.now().difference(_toggledAt).inMilliseconds < 700) {
      return;
    }
    _toggledAt = DateTime.now();
    _rebuild(() => expanded = value);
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
                      _rebuild(() {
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
}
