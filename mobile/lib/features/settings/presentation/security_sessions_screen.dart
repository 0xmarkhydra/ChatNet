import 'package:soco/core/widgets/app_icon.dart';
import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../localization.dart';
import '../../../theme.dart';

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
      backgroundColor: socoCanvas,
      appBar: AppBar(
        backgroundColor: socoCanvas,
        title: Text(tr(context, 'security.title')),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : loadFailed
          ? _loadFailure()
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              children: [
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
                        foregroundColor: socoRed,
                        side: const BorderSide(color: socoRed),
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
                    () => _toggle('/api/privacy', privacy, 'showOnlineStatus'),
                  ),
                  _switch(
                    'security-requests',
                    tr(context, 'security.allowRequests'),
                    tr(context, 'security.allowRequestsHint'),
                    privacy['allowFriendRequests'] == true,
                    () =>
                        _toggle('/api/privacy', privacy, 'allowFriendRequests'),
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
      leading: AppIcon(
        current ? LucideIcons.smartphone : LucideIcons.monitorSmartphone,
        color: socoBlue,
      ),
      title: Text(
        deviceLabel.isEmpty
            ? tr(context, 'security.unknownDevice')
            : deviceLabel,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
      ),
      subtitle: Text(
        current
            ? tr(context, 'security.currentDevice')
            : (seen == null
                  ? ''
                  : '${seen.day}/${seen.month} ${seen.hour}:${seen.minute.toString().padLeft(2, '0')}'),
      ),
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 112),
        child: current
            ? Text(
                tr(context, 'security.inUse'),
                style: const TextStyle(
                  color: socoTeal,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              )
            : TextButton(
                onPressed: busy ? null : () => _revoke(s),
                style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                child: Text(
                  tr(context, 'security.logout'),
                  style: const TextStyle(color: socoRed),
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
      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
    ),
    subtitle: Text(hint),
  );

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 16, 0, 8),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w800,
        color: socoMuted,
        letterSpacing: .4,
      ),
    ),
  );

  Widget _card(List<Widget> children) => Material(
    color: Colors.white,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: socoLine),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(children: children),
  );
}
