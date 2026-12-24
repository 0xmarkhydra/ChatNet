import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../data/account_security.dart';
import 'account_form.dart';

/// Changes or adds the password. Pops `true` when the server confirmed it.
class PasswordChangeScreen extends StatefulWidget {
  const PasswordChangeScreen({
    super.key,
    required this.api,
    required this.hasPassword,
    required this.twoFactorEnabled,
  });

  final Api api;
  final bool hasPassword;
  final bool twoFactorEnabled;

  @override
  State<PasswordChangeScreen> createState() => _PasswordChangeScreenState();
}

class _PasswordChangeScreenState extends State<PasswordChangeScreen> {
  late final account = AccountSecurity(widget.api);
  late bool byEmail = !widget.hasPassword;
  final current = TextEditingController();
  final code = TextEditingController();
  final next = TextEditingController();
  final twoFactor = TextEditingController();
  String token = '';
  String errorKey = '';
  bool busy = false;

  @override
  void dispose() {
    for (final field in [current, code, next, twoFactor]) {
      field.dispose();
    }
    super.dispose();
  }

  bool get ready =>
      !busy &&
      validNewPassword(next.text) &&
      (byEmail
          ? token.isNotEmpty && code.text.length == 6
          : current.text.isNotEmpty) &&
      (!widget.twoFactorEnabled || twoFactor.text.trim().isNotEmpty);

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      busy = true;
      errorKey = '';
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => errorKey = accountErrorKey(error));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _sendCode() => _run(() async {
    token = await account.sendPasswordCode();
    code.clear();
  });

  Future<void> _save() => _run(() async {
    await account.changePassword({
      'newPassword': next.text,
      if (byEmail) ...{
        'token': token,
        'code': code.text,
      } else
        'currentPassword': current.text,
      if (widget.twoFactorEnabled) 'twoFactorCode': twoFactor.text.trim(),
    });
    if (mounted) Navigator.pop(context, true);
  });

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) => AccountFormPage(
    title: tr(
      context,
      widget.hasPassword ? 'account.changePassword' : 'account.addPassword',
    ),
    errorKey: errorKey,
    children: [
      if (widget.hasPassword)
        SovoSegmented<bool>(
          items: {
            false: tr(context, 'account.currentPassword'),
            true: tr(context, 'account.emailCode'),
          },
          value: byEmail,
          itemKey: (value) =>
              ValueKey('password-by-${value ? 'email' : 'old'}'),
          onChanged: (value) => setState(() {
            byEmail = value;
            errorKey = '';
          }),
        ),
      if (!byEmail)
        AccountPasswordField(
          key: const ValueKey('password-current'),
          controller: current,
          label: tr(context, 'account.currentPassword'),
          onChanged: _changed,
        )
      else ...[
        AccountHint(
          tr(
            context,
            token.isEmpty ? 'account.emailCodeHint' : 'account.emailCodeSent',
          ).replaceAll(
            '{email}',
            maskEmail('${widget.api.user['email'] ?? ''}'),
          ),
        ),
        OutlinedButton(
          key: const ValueKey('password-send-code'),
          onPressed: busy ? null : _sendCode,
          child: Text(
            tr(
              context,
              token.isEmpty ? 'account.sendCode' : 'account.sendCodeAgain',
            ),
          ),
        ),
        if (token.isNotEmpty)
          AccountCodeField(
            key: const ValueKey('password-code'),
            controller: code,
            label: tr(context, 'account.sixDigits'),
            onChanged: _changed,
          ),
      ],
      AccountPasswordField(
        key: const ValueKey('password-new'),
        controller: next,
        label: tr(context, 'account.newPassword'),
        onChanged: _changed,
        isNew: true,
      ),
      if (widget.twoFactorEnabled)
        AccountCodeField(
          key: const ValueKey('password-two-factor'),
          controller: twoFactor,
          label: tr(context, 'account.appOrRecoveryCode'),
          onChanged: _changed,
          digitsOnly: false,
        ),
      AccountHint(tr(context, 'account.passwordSignsOut')),
      FilledButton(
        key: const ValueKey('password-save'),
        onPressed: ready ? _save : null,
        child: Text(tr(context, 'account.savePassword')),
      ),
    ],
  );
}
