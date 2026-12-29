import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../../../widgets.dart';

/// Page frame and load states shared by the group admin screens.
class _AdminPage extends StatelessWidget {
  const _AdminPage({
    required this.title,
    required this.groupName,
    required this.loading,
    required this.error,
    required this.onRetry,
    required this.children,
  });

  final String title;
  final String groupName;
  final bool loading;

  /// Set when the first load failed; the content is hidden.
  final String error;
  final VoidCallback onRetry;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.sovo.bg,
    appBar: SkyAppBar(
      title: title,
      subtitle: groupName,
      scene: SkyScene.explore,
    ),
    body: loading
        ? const Center(child: CircularProgressIndicator())
        : error.isNotEmpty
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(SocoTokens.space6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    error,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.sovo.text2),
                  ),
                  const SizedBox(height: SocoTokens.space3),
                  FilledButton(
                    onPressed: onRetry,
                    child: Text(tr(context, 'groupAdmin.retry')),
                  ),
                ],
              ),
            ),
          )
        : ListView(
            padding: const EdgeInsets.fromLTRB(
              SocoTokens.space4,
              0,
              SocoTokens.space4,
              SocoTokens.space8,
            ),
            children: children,
          ),
  );
}

void _sayFailed(BuildContext context) => ScaffoldMessenger.of(
  context,
).showSnackBar(SnackBar(content: Text(tr(context, 'groupAdmin.saveFailed'))));

/// What admins may do, on `/api/conversations/{id}/group-settings`.
/// Only the owner can change it; the server enforces that.
class GroupPermissionsScreen extends StatefulWidget {
  const GroupPermissionsScreen({
    super.key,
    required this.api,
    required this.conversationId,
    required this.groupName,
    required this.isOwner,
  });

  final Api api;
  final int conversationId;
  final String groupName;
  final bool isOwner;

  @override
  State<GroupPermissionsScreen> createState() => _GroupPermissionsScreenState();
}

class _GroupPermissionsScreenState extends State<GroupPermissionsScreen> {
  static const _keys = [
    'requireApproval',
    'adminCanInvite',
    'adminCanApprove',
    'adminCanEditInfo',
  ];

  Map<String, bool> settings = {};
  bool loading = true, busy = false;
  String error = '';

  String get _path =>
      '/api/conversations/${widget.conversationId}/group-settings';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Map<String, bool> _read(Object? value) {
    final data = object(value);
    return {for (final key in _keys) key: data[key] == true};
  }

  Future<void> _load() async {
    try {
      final data = _read(await widget.api.request('GET', _path));
      if (mounted) setState(() => settings = data);
      error = '';
    } catch (_) {
      if (mounted) error = tr(context, 'groupAdmin.loadFailed');
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _set(String key, bool value) async {
    final before = settings;
    setState(() {
      busy = true;
      settings = {...before, key: value};
    });
    try {
      // The server replaces every field, so always send all of them.
      final saved = _read(await widget.api.request('PATCH', _path, settings));
      if (mounted) setState(() => settings = saved);
    } catch (_) {
      if (!mounted) return;
      setState(() => settings = before);
      _sayFailed(context);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _row(String key, IconData icon, Color color) => SovoRow(
    icon: icon,
    color: color,
    title: tr(context, 'groupAdmin.$key'),
    trailing: Switch(
      key: ValueKey('group-permission-$key'),
      value: settings[key] ?? false,
      onChanged: widget.isOwner && !busy ? (value) => _set(key, value) : null,
    ),
  );

  @override
  Widget build(BuildContext context) => _AdminPage(
    title: tr(context, 'groupAdmin.permissions'),
    groupName: widget.groupName,
    loading: loading,
    error: error,
    onRetry: _load,
    children: [
      SovoSectionTitle(tr(context, 'groupAdmin.joining')),
      SovoCard(
        child: _row(
          'requireApproval',
          LucideIcons.userCheck,
          SovoTileColors.teal,
        ),
      ),
      SovoSectionTitle(tr(context, 'groupAdmin.adminsCan')),
      SovoCard(
        child: Column(
          children: [
            _row('adminCanInvite', LucideIcons.userPlus, SovoTileColors.blue),
            _row(
              'adminCanApprove',
              LucideIcons.shieldCheck,
              SovoTileColors.violet,
            ),
            _row('adminCanEditInfo', LucideIcons.pencil, SovoTileColors.orange),
          ],
        ),
      ),
      if (!widget.isOwner)
        Padding(
          padding: const EdgeInsets.only(top: SocoTokens.space3),
          child: Text(
            tr(context, 'groupAdmin.ownerOnly'),
            style: TextStyle(
              fontSize: SocoTokens.caption,
              color: context.sovo.text2,
            ),
          ),
        ),
    ],
  );
}

enum _LogFilter { all, members, permissions, links }

/// Actions the server writes to `group_admin_audit`, and where each belongs.
const _logActions = {
  'settings.updated': _LogFilter.permissions,
  'member.role.updated': _LogFilter.permissions,
  'invite.created': _LogFilter.links,
  'invite.revoked': _LogFilter.links,
  'join.requested': _LogFilter.members,
  'join.approved': _LogFilter.members,
  'join.rejected': _LogFilter.members,
  'member.joined': _LogFilter.members,
  'member.added': _LogFilter.members,
  'member.removed': _LogFilter.members,
  'member.left': _LogFilter.members,
  'community.join.member': _LogFilter.members,
  'community.join.pending': _LogFilter.members,
  'community.updated': null,
  'group.renamed': null,
  'group.avatar.updated': null,
  'channel.created': null,
  'channel.updated': null,
  'channel.deleted': null,
  'channel.avatar.updated': null,
  'message.pinned': null,
  'message.unpinned': null,
};

/// Admin history on `/api/conversations/{id}/admin-audit`, newest first.
class GroupAuditScreen extends StatefulWidget {
  const GroupAuditScreen({
    super.key,
    required this.api,
    required this.conversationId,
    required this.groupName,
  });

  final Api api;
  final int conversationId;
  final String groupName;

  @override
  State<GroupAuditScreen> createState() => _GroupAuditScreenState();
}

class _GroupAuditScreenState extends State<GroupAuditScreen> {
  static const _pageSize = 50;

  List<Json> items = [];
  bool loading = true, loadingMore = false, hasMore = false;
  String error = '';
  _LogFilter filter = _LogFilter.all;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (items.isNotEmpty) setState(() => loadingMore = true);
    final before = items.isEmpty ? '' : '?before=${items.last['id']}';
    try {
      final page = objects(
        await widget.api.request(
          'GET',
          '/api/conversations/${widget.conversationId}/admin-audit$before',
        ),
      );
      items = [...items, ...page];
      hasMore = page.length == _pageSize;
      error = '';
    } catch (_) {
      if (!mounted) return;
      if (items.isEmpty) {
        error = tr(context, 'groupAdmin.loadFailed');
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'groupAdmin.loadFailed'))),
        );
      }
    }
    if (mounted) setState(() => loading = loadingMore = false);
  }

  String _detail(Json item) {
    final details = item['details'];
    if (details is! Map) return '';
    return switch (item['action']) {
      'group.renamed' => '${details['before']} → ${details['after']}',
      'member.removed' => '@${details['username']}',
      _ => '',
    };
  }

  Widget _entry(Json item) {
    final action = item['action']?.toString() ?? '';
    final actor = item['actor']?.toString() ?? '';
    final date = DateTime.tryParse('${item['createdAt']}')?.toLocal();
    return SovoRow(
      key: ValueKey('group-audit-${item['id']}'),
      leading: UserAvatar(
        name: actor.isEmpty ? '?' : actor,
        username: actor,
        size: 38,
        fetchProfileImage: !widget.api.isDemo && actor.isNotEmpty,
      ),
      title: tr(
        context,
        _logActions.containsKey(action)
            ? 'groupAdmin.log.$action'
            : 'groupAdmin.log.other',
      ),
      subtitle: [
        if (actor.isNotEmpty) '@$actor',
        _detail(item),
        if (date != null)
          MaterialLocalizations.of(
            context,
          ).formatTimeOfDay(TimeOfDay.fromDateTime(date)),
      ].where((part) => part.isNotEmpty).join(' · '),
    );
  }

  @override
  Widget build(BuildContext context) {
    final days = <DateTime, List<Json>>{};
    for (final item in items) {
      if (filter != _LogFilter.all && _logActions[item['action']] != filter) {
        continue;
      }
      final date = DateTime.tryParse('${item['createdAt']}')?.toLocal();
      days
          .putIfAbsent(DateUtils.dateOnly(date ?? DateTime(1970)), () => [])
          .add(item);
    }
    final today = DateUtils.dateOnly(DateTime.now());
    return _AdminPage(
      title: tr(context, 'groupAdmin.audit'),
      groupName: widget.groupName,
      loading: loading,
      error: error,
      onRetry: () {
        setState(() => loading = true);
        _load();
      },
      children: [
        SovoSegmented<_LogFilter>(
          items: {
            for (final item in _LogFilter.values)
              item: tr(context, 'groupAdmin.filter.${item.name}'),
          },
          value: filter,
          onChanged: (value) => setState(() => filter = value),
          itemKey: (value) => ValueKey('group-audit-filter-${value.name}'),
        ),
        if (days.isEmpty)
          Padding(
            padding: const EdgeInsets.all(SocoTokens.space8),
            child: Text(
              tr(context, 'groupAdmin.auditEmpty'),
              textAlign: TextAlign.center,
              style: TextStyle(color: context.sovo.text2),
            ),
          ),
        for (final MapEntry(key: day, value: entries) in days.entries) ...[
          SovoSectionTitle(
            day == today
                ? tr(context, 'noti.today')
                : MaterialLocalizations.of(context).formatMediumDate(day),
          ),
          SovoCard(
            child: Column(children: [for (final item in entries) _entry(item)]),
          ),
        ],
        if (hasMore)
          Padding(
            padding: const EdgeInsets.only(top: SocoTokens.space3),
            child: OutlinedButton(
              key: const ValueKey('group-audit-more'),
              style: OutlinedButton.styleFrom(
                foregroundColor: context.sovo.accent,
              ),
              onPressed: loadingMore ? null : _load,
              child: Text(tr(context, 'groupAdmin.older')),
            ),
          ),
      ],
    );
  }
}

/// My notification choices for one group and each of its channels.
class GroupNotificationsScreen extends StatefulWidget {
  const GroupNotificationsScreen({
    super.key,
    required this.api,
    required this.conversationId,
    required this.groupName,
  });

  final Api api;
  final int conversationId;
  final String groupName;

  @override
  State<GroupNotificationsScreen> createState() =>
      _GroupNotificationsScreenState();
}

class _GroupNotificationsScreenState extends State<GroupNotificationsScreen> {
  bool messages = true, mentions = true;

  /// The timed mute picked on this screen. The server does not report the
  /// remaining time, so a mute set earlier only shows as messages off.
  int muteMinutes = 0;
  List<Json> channels = [];
  final channelMuted = <int, bool>{};
  bool loading = true, busy = false;
  String error = '';

  String get _base => '/api/conversations/${widget.conversationId}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = object(
        await widget.api.request('GET', '$_base/notification-settings'),
      );
      messages = data['messageNotifications'] == true;
      mentions = data['mentionNotifications'] == true;
      error = '';
    } catch (_) {
      if (mounted) error = tr(context, 'groupAdmin.loadFailed');
    }
    if (mounted) setState(() => loading = false);
    if (error.isEmpty) await _loadChannels();
  }

  Future<void> _loadChannels() async {
    try {
      final rows = objects(await widget.api.request('GET', '$_base/channels'));
      await Future.wait([
        for (final row in rows)
          if ((row['id'] as num?)?.toInt() case final id? when id >= 0)
            widget.api
                .request('GET', '$_base/channels/$id/notifications')
                .then(
                  (value) => channelMuted[id] = object(value)['muted'] == true,
                )
                .catchError((_) => false),
      ]);
      // A channel whose setting could not be read is left out, not guessed.
      if (mounted) {
        setState(
          () => channels = rows
              .where((row) => channelMuted.containsKey(row['id']))
              .toList(),
        );
      }
    } catch (_) {
      // The group switches above still work without the channel list.
    }
  }

  Future<void> _save({
    bool? messageOn,
    bool? mentionOn,
    int minutes = 0,
  }) async {
    setState(() => busy = true);
    final nextMentions = mentionOn ?? mentions;
    try {
      final saved = object(
        await widget.api.request('PUT', '$_base/notification-settings', {
          // A timed mute keeps messages on once it runs out.
          'messageNotifications': minutes > 0 || (messageOn ?? messages),
          'mentionNotifications': nextMentions,
          if (minutes > 0) 'muteMinutes': minutes,
        }),
      );
      if (!mounted) return;
      setState(() {
        muteMinutes = minutes;
        messages = minutes == 0 && saved['messageNotifications'] == true;
        mentions = saved['mentionNotifications'] == true;
      });
    } catch (_) {
      if (mounted) _sayFailed(context);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _setChannel(int id, bool on) async {
    setState(() => channelMuted[id] = !on);
    try {
      await widget.api.request('PUT', '$_base/channels/$id/notifications', {
        'muted': !on,
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => channelMuted[id] = on);
      _sayFailed(context);
    }
  }

  @override
  Widget build(BuildContext context) => _AdminPage(
    title: tr(context, 'groupAdmin.notifications'),
    groupName: widget.groupName,
    loading: loading,
    error: error,
    onRetry: _load,
    children: [
      SovoCard(
        child: Column(
          children: [
            SovoRow(
              icon: LucideIcons.messageCircle,
              title: tr(context, 'groupAdmin.newMessages'),
              subtitle: tr(context, 'groupAdmin.newMessagesHint'),
              trailing: Switch(
                key: const ValueKey('group-notify-messages'),
                value: messages,
                onChanged: busy ? null : (on) => _save(messageOn: on),
              ),
            ),
            SovoRow(
              icon: LucideIcons.atSign,
              color: SovoTileColors.violet,
              title: tr(context, 'groupAdmin.mentions'),
              subtitle: tr(context, 'groupAdmin.mentionsHint'),
              trailing: Switch(
                key: const ValueKey('group-notify-mentions'),
                value: mentions,
                onChanged: busy
                    ? null
                    : (on) => _save(mentionOn: on, minutes: muteMinutes),
              ),
            ),
          ],
        ),
      ),
      if (channels.isNotEmpty) ...[
        SovoSectionTitle(tr(context, 'groupAdmin.byChannel')),
        SovoCard(
          child: Column(
            children: [
              for (final channel in channels)
                SovoRow(
                  icon: LucideIcons.hash,
                  color: SovoTileColors.slate,
                  title: channel['id'] == 0
                      ? tr(context, 'inbox.general')
                      : '${channel['name'] ?? ''}',
                  trailing: Switch(
                    key: ValueKey('group-notify-channel-${channel['id']}'),
                    value: channelMuted[channel['id']] != true,
                    onChanged: (on) =>
                        _setChannel((channel['id'] as num).toInt(), on),
                  ),
                ),
            ],
          ),
        ),
      ],
      SovoSectionTitle(tr(context, 'groupAdmin.mute')),
      Wrap(
        spacing: SocoTokens.space2,
        runSpacing: SocoTokens.space1,
        children: [
          // The only durations the server accepts.
          for (final (minutes, key) in const [
            (60, 'mute1h'),
            (240, 'mute4h'),
            (1440, 'mute24h'),
            (10080, 'mute7d'),
          ])
            ChoiceChip(
              key: ValueKey('group-mute-$minutes'),
              label: Text(tr(context, 'groupAdmin.$key')),
              selected: muteMinutes == minutes,
              showCheckmark: false,
              onSelected: busy ? null : (_) => _save(minutes: minutes),
            ),
          ChoiceChip(
            key: const ValueKey('group-mute-0'),
            label: Text(tr(context, 'groupAdmin.muteForever')),
            selected: !messages && muteMinutes == 0,
            showCheckmark: false,
            onSelected: busy ? null : (_) => _save(messageOn: false),
          ),
        ],
      ),
    ],
  );
}
