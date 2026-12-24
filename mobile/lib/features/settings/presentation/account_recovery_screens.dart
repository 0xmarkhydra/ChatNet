import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../localization.dart';
import '../data/account_security.dart';
import 'account_form.dart';

/// Second step of signing in. Pops `true` once the session is saved.
class TwoFactorSignInScreen extends StatefulWidget {
  const TwoFactorSignInScreen({
    super.key,
    required this.api,
    required this.ticket,
  });

  final Api api;
  final String ticket;

  @override
  State<TwoFactorSignInScreen> createState() => _TwoFactorSignInScreenState();
}

class _TwoFactorSignInScreenState extends State<TwoFactorSignInScreen> {
  final code = TextEditingController();
  String errorKey = '';
  bool busy = false;

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    setState(() {
      busy = true;
      errorKey = '';
    });
    try {
      final session = object(
        await widget.api.request('POST', '/api/auth/2fa/verify', {
          'ticket': widget.ticket,
          'code': code.text.trim(),
        }),
      );
      await widget.api.authenticate(session);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => errorKey = accountErrorKey(error));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AccountFormPage(
    title: tr(context, 'account.twoFactor'),
    errorKey: errorKey,
    children: [
      AccountHint(tr(context, 'account.signInCodeHint')),
      AccountCodeField(
        key: const ValueKey('sign-in-two-factor-code'),
        controller: code,
        label: tr(context, 'account.appOrRecoveryCode'),
        onChanged: () => setState(() {}),
        digitsOnly: false,
      ),
      FilledButton(
        key: const ValueKey('sign-in-two-factor-verify'),
        onPressed: busy || code.text.trim().length < 6 ? null : _verify,
        child: Text(tr(context, 'account.continue')),
      ),
    ],
  );
}

/// Sets a new password with an emailed code. Pops the email when it is done.
class PasswordResetScreen extends StatefulWidget {
  const PasswordResetScreen({super.key, required this.api, this.email = ''});

  final Api api;
  final String email;

  @override
  State<PasswordResetScreen> createState() => _PasswordResetScreenState();
}

class _PasswordResetScreenState extends State<PasswordResetScreen> {
  late final email = TextEditingController(text: widget.email);
  final code = TextEditingController();
  final next = TextEditingController();
  final twoFactor = TextEditingController();
  String token = '';
  String errorKey = '';
  bool needsTwoFactor = false;
  bool busy = false;

  @override
  void dispose() {
    for (final field in [email, code, next, twoFactor]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      busy = true;
      errorKey = '';
    });
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        errorKey = accountErrorKey(error);
        if (isWrongTwoFactorCode(error) && !needsTwoFactor) {
          // The first refusal only says that this account asks for a code.
          needsTwoFactor = true;
          errorKey = 'account.needsTwoFactor';
        }
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _sendCode() => _run(() async {
    final result = object(
      await widget.api.request('POST', '/api/auth/password/forgot', {
        'email': email.text.trim(),
      }),
    );
    token = '${result['token']}';
    code.clear();
  });

  Future<void> _save() => _run(() async {
    await widget.api.request('POST', '/api/auth/password/reset', {
      'token': token,
      'code': code.text,
      'newPassword': next.text,
      if (needsTwoFactor) 'twoFactorCode': twoFactor.text.trim(),
    });
    if (mounted) Navigator.pop(context, email.text.trim());
  });

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final ready =
        !busy &&
        code.text.length == 6 &&
        validNewPassword(next.text) &&
        (!needsTwoFactor || twoFactor.text.trim().isNotEmpty);
    return AccountFormPage(
      title: tr(context, 'account.resetPassword'),
      errorKey: errorKey,
      children: [
        AccountHint(
          tr(
            context,
            token.isEmpty ? 'account.resetHint' : 'account.resetSent',
          ),
        ),
        TextField(
          key: const ValueKey('reset-email'),
          controller: email,
          enabled: token.isEmpty && !busy,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          onChanged: (_) => _changed(),
          decoration: InputDecoration(labelText: tr(context, 'account.email')),
        ),
        if (token.isNotEmpty) ...[
          AccountCodeField(
            key: const ValueKey('reset-code'),
            controller: code,
            label: tr(context, 'account.sixDigits'),
            onChanged: _changed,
          ),
          AccountPasswordField(
            key: const ValueKey('reset-new'),
            controller: next,
            label: tr(context, 'account.newPassword'),
            onChanged: _changed,
            isNew: true,
          ),
          if (needsTwoFactor)
            AccountCodeField(
              key: const ValueKey('reset-two-factor'),
              controller: twoFactor,
              label: tr(context, 'account.appOrRecoveryCode'),
              onChanged: _changed,
              digitsOnly: false,
            ),
          FilledButton(
            key: const ValueKey('reset-save'),
            onPressed: ready ? _save : null,
            child: Text(tr(context, 'account.savePassword')),
          ),
        ],
        if (token.isEmpty)
          FilledButton(
            key: const ValueKey('reset-send-code'),
            onPressed: busy || !email.text.contains('@') ? null : _sendCode,
            child: Text(tr(context, 'account.sendCode')),
          )
        else
          TextButton(
            onPressed: busy ? null : _sendCode,
            child: Text(tr(context, 'account.sendCodeAgain')),
          ),
      ],
    );
  }
}
