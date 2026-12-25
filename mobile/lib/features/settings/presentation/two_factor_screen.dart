import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../data/account_security.dart';
import 'account_form.dart';

/// Turns two-factor sign-in on or off and issues recovery codes.
class TwoFactorScreen extends StatefulWidget {
  const TwoFactorScreen({
    super.key,
    required this.api,
    required this.enabled,
    this.remaining = 0,
  });

  final Api api;
  final bool enabled;
  final int remaining;

  @override
  State<TwoFactorScreen> createState() => _TwoFactorScreenState();
}

class _TwoFactorScreenState extends State<TwoFactorScreen> {
  late final account = AccountSecurity(widget.api);
  final code = TextEditingController();
  String secret = '';
  String otpauth = '';
  String errorKey = '';
  List<String> recoveryCodes = const [];
  bool busy = false;

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy) return;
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

  Future<void> _setUp() => _run(() async {
    final result = await account.setUpTwoFactor();
    secret = '${result['secret']}';
    otpauth = '${result['otpauthUrl']}';
  });

  Future<void> _issue(String action) => _run(() async {
    recoveryCodes = await account.confirmTwoFactor(action, code.text.trim());
    code.clear();
  });

  Future<void> _disable() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr(context, 'account.twoFactorOffTitle')),
        content: Text(tr(context, 'account.twoFactorOffText')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr(context, 'common.cancel')),
          ),
          FilledButton(
            key: const ValueKey('two-factor-off-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr(context, 'account.twoFactorOff')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(() async {
      await account.confirmTwoFactor('disable', code.text.trim());
      if (mounted) Navigator.pop(context);
    });
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(tr(context, 'account.copied'))));
  }

  Future<void> _openApp() async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(otpauth),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      // No authenticator app answers this link.
    }
    if (!opened && mounted) {
      setState(() => errorKey = 'account.noAuthenticator');
    }
  }

  @override
  Widget build(BuildContext context) => AccountFormPage(
    title: tr(
      context,
      recoveryCodes.isEmpty ? 'account.twoFactor' : 'account.recoveryCodes',
    ),
    errorKey: errorKey,
    children: recoveryCodes.isNotEmpty
        ? _codes()
        : widget.enabled
        ? _manage()
        : secret.isEmpty
        ? _intro()
        : _enrol(),
  );

  List<Widget> _intro() => [
    AccountHint(tr(context, 'account.twoFactorIntro')),
    FilledButton(
      key: const ValueKey('two-factor-start'),
      onPressed: busy ? null : _setUp,
      child: Text(tr(context, 'account.twoFactorStart')),
    ),
  ];

  List<Widget> _enrol() => [
    AccountHint(tr(context, 'account.twoFactorScan')),
    // The code stays on white in both themes, so every camera can read it.
    Center(
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
        ),
        child: QrImageView(
          key: const ValueKey('two-factor-qr'),
          data: otpauth,
          size: 200,
          padding: const EdgeInsets.all(SocoTokens.space3),
        ),
      ),
    ),
    SovoCard(
      child: SovoRow(
        key: const ValueKey('two-factor-secret'),
        title: secret,
        subtitle: tr(context, 'account.twoFactorKey'),
        trailing: const AppIcon(LucideIcons.copy, size: 18),
        onTap: () => _copy(secret),
      ),
    ),
    OutlinedButton(
      onPressed: _openApp,
      child: Text(tr(context, 'account.openAuthenticator')),
    ),
    AccountCodeField(
      key: const ValueKey('two-factor-code'),
      controller: code,
      label: tr(context, 'account.sixDigits'),
      onChanged: () => setState(() {}),
    ),
    FilledButton(
      key: const ValueKey('two-factor-enable'),
      onPressed: busy || code.text.length != 6 ? null : () => _issue('enable'),
      child: Text(tr(context, 'account.twoFactorOn')),
    ),
  ];

  List<Widget> _manage() {
    final ready = !busy && code.text.trim().length >= 6;
    return [
      AccountHint(
        tr(
          context,
          'account.twoFactorManage',
        ).replaceAll('{count}', '${widget.remaining}'),
      ),
      AccountCodeField(
        key: const ValueKey('two-factor-code'),
        controller: code,
        label: tr(context, 'account.appOrRecoveryCode'),
        onChanged: () => setState(() {}),
        digitsOnly: false,
      ),
      FilledButton(
        key: const ValueKey('two-factor-new-codes'),
        onPressed: ready ? () => _issue('recovery-codes') : null,
        child: Text(tr(context, 'account.newRecoveryCodes')),
      ),
      OutlinedButton(
        key: const ValueKey('two-factor-disable'),
        onPressed: ready ? _disable : null,
        style: OutlinedButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.error,
        ),
        child: Text(tr(context, 'account.twoFactorOff')),
      ),
    ];
  }

  List<Widget> _codes() => [
    AccountHint(tr(context, 'account.recoveryCodesHint')),
    SovoCard(
      padding: const EdgeInsets.all(SocoTokens.space4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: SocoTokens.space2,
        children: [
          for (final value in recoveryCodes)
            Text(
              value,
              style: TextStyle(
                fontSize: SocoTokens.label,
                fontWeight: FontWeight.w600,
                color: context.sovo.text,
              ),
            ),
        ],
      ),
    ),
    OutlinedButton(
      key: const ValueKey('two-factor-copy-codes'),
      onPressed: () => _copy(recoveryCodes.join('\n')),
      child: Text(tr(context, 'account.copyAll')),
    ),
    FilledButton(
      key: const ValueKey('two-factor-done'),
      onPressed: () => Navigator.pop(context),
      child: Text(tr(context, 'account.codesSaved')),
    ),
  ];
}
