import 'package:soco/core/widgets/app_icon.dart';
import 'package:flutter/material.dart';

import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../api.dart';
import '../../../localization.dart';
import '../../../theme.dart';
import '../data/account_security.dart';
import 'password_change_screen.dart';
import 'two_factor_screen.dart';

/// 11b Security, sessions and translation preferences.
class SecuritySessionsScreen extends StatefulWidget {
  const SecuritySessionsScreen({
    super.key,
    required this.api,
    this.onOpenBlocked,
  });

  final Api api;
  final VoidCallback? onOpenBlocked;

  @override
  State<SecuritySessionsScreen> createState() => _SecuritySessionsScreenState();
}

class _SecuritySessionsScreenState extends State<SecuritySessionsScreen> {
  List<Json> sessions = const [];
  Json privacy = const {};
  Json preferences = const {};
  late final account = AccountSecurity(widget.api);

  /// Null while the server has not answered for that part.
  Json? password;
  Json? twoFactor;
  bool loading = true;
  bool busy = false;
  bool loadFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Map<String, String> get _refresh => {
    'refreshToken': '${widget.api.session?['refreshToken'] ?? ''}',
  };

  Future<void> _load() async {
    setState(() {
      loading = true;
      loadFailed = false;
    });
    // First, because this call renews an expired session. The refresh token
    // sent below must be the renewed one.
    await _loadSignIn();
    if (!mounted) return;
    try {
      final results = await Future.wait<dynamic>([
        widget.api.request('POST', '/api/auth/sessions/list', _refresh),
        widget.api.request('GET', '/api/privacy'),
        widget.api.request('GET', '/api/preferences'),
      ]);
      if (!mounted) return;
      setState(() {
        sessions = objects(results[0]);
        privacy = object(results[1]);
        preferences = object(results[2]);
        loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        loading = false;
        loadFailed = true;
      });
    }
  }

  Future<void> _loadSignIn() async {
    Json? nextPassword;
    Json? nextTwoFactor;
    try {
      nextPassword = await account.password();
      nextTwoFactor = await account.twoFactor();
    } catch (_) {
      // The rows say that the state is unknown; the devices still load.
    }
    if (!mounted) return;
    setState(() {
      password = nextPassword;
      twoFactor = nextTwoFactor;
    });
  }

  Future<void> _openPassword() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PasswordChangeScreen(
          api: widget.api,
          hasPassword: password!['hasPassword'] == true,
          twoFactorEnabled: twoFactor!['enabled'] == true,
        ),
      ),
    );
    if (changed != true || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr(context, 'account.passwordChanged'))),
    );
    await _load();
  }

  Future<void> _openTwoFactor() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TwoFactorScreen(
          api: widget.api,
          enabled: twoFactor!['enabled'] == true,
          remaining:
              (twoFactor!['recoveryCodesRemaining'] as num?)?.toInt() ?? 0,
        ),
      ),
    );
    if (mounted) await _loadSignIn();
  }

  List<Widget> _signIn() {
    String text(String key) => tr(context, key);
    final ready = password != null && twoFactor != null;
    final changed = DateTime.tryParse('${password?['changedAt']}')?.toLocal();
    final on = twoFactor?['enabled'] == true;
    final email = '${widget.api.user['email'] ?? ''}';
    return [
      _label(text('account.signIn')),
      _card([
        SovoRow(
          key: const ValueKey('security-password'),
          icon: LucideIcons.lock,
          color: SovoTileColors.orange,
          title: text('account.password'),
          subtitle: !ready
              ? text('account.stateUnknown')
              : password!['hasPassword'] != true
              ? text('account.noPassword')
              : changed == null
              ? text('account.passwordSet')
              : text('account.passwordChangedOn').replaceAll(
                  '{date}',
                  MaterialLocalizations.of(context).formatCompactDate(changed),
                ),
          onTap: ready ? _openPassword : null,
        ),
        if (email.isNotEmpty)
          SovoRow(
            icon: LucideIcons.mail,
            title: text('account.email'),
            subtitle: maskEmail(email),
          ),
        SovoRow(
          icon: LucideIcons.smartphone,
          color: SovoTileColors.teal,
          title: text('account.phone'),
          value: text('account.notYet'),
        ),
        SovoRow(
          icon: LucideIcons.scanFace,
          color: SovoTileColors.violet,
          title: text('account.faceUnlock'),
          value: text('account.notYet'),
        ),
      ]),
      _label(text('account.twoFactor')),
      _card([
        SovoRow(
          key: const ValueKey('security-two-factor'),
          icon: LucideIcons.shieldCheck,
          title: text('account.authenticator'),
          subtitle: text(
            !ready
                ? 'account.stateUnknown'
                : on
                ? 'account.on'
                : 'account.notSetUp',
          ),
          onTap: ready ? _openTwoFactor : null,
        ),
        if (on)
          SovoRow(
            key: const ValueKey('security-recovery-codes'),
            icon: LucideIcons.keyRound,
            color: SovoTileColors.amber,
            title: text('account.recoveryCodes'),
            subtitle: text(
              'account.codesLeft',
            ).replaceAll('{count}', '${twoFactor!['recoveryCodesRemaining']}'),
            onTap: _openTwoFactor,
          ),
        SovoRow(
          icon: LucideIcons.messageSquare,
          color: SovoTileColors.slate,
          title: text('account.smsCode'),
          value: text('account.notYet'),
        ),
      ]),
    ];
  }

  Future<void> _guard(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'security.actionUnconfirmed'))),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _revoke(Json item) => _guard(() async {
    await widget.api.request('POST', '/api/auth/sessions/revoke', {
      ..._refresh,
      'sessionId': item['id'],
    });
    await _load();
  });

  Future<void> _revokeOthers() => _guard(() async {
    await widget.api.request(
      'POST',
      '/api/auth/sessions/revoke-others',
      _refresh,
    );
    await _load();
  });

  Future<void> _toggle(String path, Json current, String key) =>
      _guard(() async {
        final updated = object(
          await widget.api.request('PUT', path, {
            ...current,
            key: current[key] != true,
          }),
        );
        if (!mounted) return;
        setState(() {
          if (path == '/api/privacy') {
            privacy = updated;
          } else {
            preferences = updated;
          }
        });
      });

  @override
  Widget build(BuildContext context) {
    final others = sessions.where((s) => s['current'] != true).length;
    return Scaffold(
      key: const ValueKey('security-sessions-screen'),
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        scene: SkyScene.chat,
        title: tr(context, 'security.title'),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : loadFailed
          ? _loadFailure()
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ..._signIn(),
                  _label(
                    '${tr(context, 'security.sessions')} (${sessions.length})',
                  ),
                  _card([
                    if (sessions.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(tr(context, 'security.noDevices')),
                      )
                    else
                      for (final s in sessions) _sessionTile(s),
                  ]),
                  if (others > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: OutlinedButton(
                        key: const ValueKey('security-revoke-others'),
                        onPressed: busy ? null : _revokeOthers,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: context.sovo.danger,
                          side: BorderSide(color: context.sovo.danger),
                          minimumSize: const Size.fromHeight(44),
                        ),
                        child: Text(tr(context, 'security.revokeOthers')),
                      ),
                    ),
                  _label(tr(context, 'security.privacy')),
                  _card([
                    _switch(
                      'security-online',
                      tr(context, 'security.showOnline'),
                      tr(context, 'security.showOnlineHint'),
                      privacy['showOnlineStatus'] == true,
                      () =>
                          _toggle('/api/privacy', privacy, 'showOnlineStatus'),
                    ),
                    _switch(
                      'security-requests',
                      tr(context, 'security.allowRequests'),
                      tr(context, 'security.allowRequestsHint'),
                      privacy['allowFriendRequests'] == true,
                      () => _toggle(
                        '/api/privacy',
                        privacy,
                        'allowFriendRequests',
                      ),
                    ),
                    if (widget.onOpenBlocked != null)
                      ListTile(
                        key: const ValueKey('security-blocked'),
                        title: Text(tr(context, 'security.blocked')),
                        subtitle: Text(tr(context, 'security.blockedHint')),
                        trailing: const AppIcon(LucideIcons.chevronRight),
                        onTap: widget.onOpenBlocked,
                      ),
                  ]),
                  _label(tr(context, 'security.translate')),
                  _card([
                    _switch(
                      'security-autotranslate',
                      tr(context, 'security.autoTranslate'),
                      tr(context, 'security.autoTranslateHint'),
                      preferences['autoTranslate'] == true,
                      () => _toggle(
                        '/api/preferences',
                        preferences,
                        'autoTranslate',
                      ),
                    ),
                  ]),
                ],
              ),
            ),
    );
  }

  Widget _loadFailure() => ListView(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
    children: [
      Semantics(
        liveRegion: true,
        child: Text(tr(context, 'security.loadFailed')),
      ),
      const SizedBox(height: 12),
      OutlinedButton(
        onPressed: _load,
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
        child: Text(tr(context, 'security.retry')),
      ),
    ],
  );

  Widget _sessionTile(Json s) {
    final current = s['current'] == true;
    final agent = s['userAgent'];
    final deviceLabel = agent is String ? agent.trim() : '';
    final seen = DateTime.tryParse('${s['lastSeenAt']}')?.toLocal();
    return ListTile(
      key: ValueKey('security-session-${s['id']}'),
      leading: SovoIconTile(
        current ? LucideIcons.smartphone : LucideIcons.monitorSmartphone,
        color: current ? SovoTileColors.violet : SovoTileColors.slate,
      ),
      title: Text(
        deviceLabel.isEmpty
            ? tr(context, 'security.unknownDevice')
            : deviceLabel,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
      subtitle: Text(
        current
            ? tr(context, 'security.currentDevice')
            : (seen == null
                  ? ''
                  : '${MaterialLocalizations.of(context).formatShortMonthDay(seen)} · ${seen.hour}:${seen.minute.toString().padLeft(2, '0')}'),
      ),
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 112),
        child: current
            ? Text(
                tr(context, 'security.inUse'),
                style: TextStyle(
                  color: context.sovo.accent,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              )
            : TextButton(
                onPressed: busy ? null : () => _revoke(s),
                style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                child: Text(
                  tr(context, 'security.logout'),
                  style: TextStyle(color: context.sovo.danger),
                ),
              ),
      ),
    );
  }

  Widget _switch(
    String key,
    String title,
    String hint,
    bool value,
    VoidCallback onTap,
  ) => SwitchListTile(
    key: ValueKey(key),
    value: value,
    onChanged: busy ? null : (_) => onTap(),
    title: Text(
      title,
      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
    ),
    subtitle: Text(hint),
  );

  Widget _label(String text) => SovoSectionTitle(text);

  Widget _card(List<Widget> children) =>
      SovoCard(child: Column(children: children));
}
