import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../localization.dart';

/// Page frame shared by the password and two-factor forms.
class AccountFormPage extends StatelessWidget {
  const AccountFormPage({
    super.key,
    required this.title,
    required this.children,
    this.errorKey = '',
  });

  final String title;
  final String errorKey;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.sovo.bg,
    appBar: SkyAppBar(scene: SkyScene.chat, title: title),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(SocoTokens.space4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: SocoTokens.space3,
        children: [
          ...children,
          if (errorKey.isNotEmpty)
            Semantics(
              liveRegion: true,
              child: Text(
                tr(context, errorKey),
                style: TextStyle(
                  fontSize: SocoTokens.label,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class AccountHint extends StatelessWidget {
  const AccountHint(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(fontSize: SocoTokens.label, color: context.sovo.text2),
  );
}

/// One-time code. Recovery codes hold letters, so [digitsOnly] is off there.
class AccountCodeField extends StatelessWidget {
  const AccountCodeField({
    super.key,
    required this.controller,
    required this.label,
    required this.onChanged,
    this.digitsOnly = true,
  });

  final TextEditingController controller;
  final String label;
  final VoidCallback onChanged;
  final bool digitsOnly;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    onChanged: (_) => onChanged(),
    autocorrect: false,
    enableSuggestions: false,
    keyboardType: digitsOnly ? TextInputType.number : TextInputType.text,
    autofillHints: const [AutofillHints.oneTimeCode],
    inputFormatters: [
      if (digitsOnly) FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(digitsOnly ? 6 : 64),
    ],
    decoration: InputDecoration(labelText: label),
  );
}

class AccountPasswordField extends StatefulWidget {
  const AccountPasswordField({
    super.key,
    required this.controller,
    required this.label,
    required this.onChanged,
    this.isNew = false,
  });

  final TextEditingController controller;
  final String label;
  final VoidCallback onChanged;
  final bool isNew;

  @override
  State<AccountPasswordField> createState() => _AccountPasswordFieldState();
}

class _AccountPasswordFieldState extends State<AccountPasswordField> {
  bool visible = false;

  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controller,
    onChanged: (_) => widget.onChanged(),
    obscureText: !visible,
    autofillHints: [
      widget.isNew ? AutofillHints.newPassword : AutofillHints.password,
    ],
    decoration: InputDecoration(
      labelText: widget.label,
      helperText: widget.isNew ? tr(context, 'account.passwordRule') : null,
      helperMaxLines: 2,
      suffixIcon: IconButton(
        tooltip: tr(
          context,
          visible ? 'account.hidePassword' : 'account.showPassword',
        ),
        onPressed: () => setState(() => visible = !visible),
        icon: AppIcon(visible ? LucideIcons.eyeOff : LucideIcons.eye, size: 20),
      ),
    ),
  );
}
