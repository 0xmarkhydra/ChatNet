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
import '../data/chat_records.dart';
import 'group_admin_screens.dart';
import 'group_invites_screen.dart';
import 'group_nicknames_screen.dart';
import 'widgets/report_sheet.dart';

String _name(Json member) =>
    member['displayName']?.toString() ?? member['username']?.toString() ?? '';

enum _Filter { all, admins, online }

/// Members and roles of a group. Pops with `true` when the group leaves the
/// inbox: after leaving or archiving it.
class GroupMembersScreen extends StatefulWidget {
  const GroupMembersScreen({
    super.key,
    required this.api,
    required this.conversation,
    this.leaveOnOpen = false,
  });

  final Api api;
  final Json conversation;

  /// Asks to leave as soon as the members are there; cancelling goes back.
  final bool leaveOnOpen;

  @override
  State<GroupMembersScreen> createState() => _GroupMembersScreenState();
}

class _GroupMembersScreenState extends State<GroupMembersScreen> {
  late final nameController = TextEditingController(text: groupName);
  final inviteController = TextEditingController();
  List<Json> members = [];
  bool loading = true;
  bool busy = false;
  String error = '';
  String query = '';
  _Filter filter = _Filter.all;

  int get roomId => (widget.conversation['id'] as num).toInt();
  String get groupName => widget.conversation['name']?.toString() ?? '';
  Object? get myId => widget.api.user['id'];
  Object? get myRole =>
      members.where((member) => member['id'] == myId).firstOrNull?['role'];
  bool get isOwner => myRole == 'owner';
  bool get canManage => isOwner || myRole == 'admin';

  String t(String key, [String? name]) =>
      tr(context, key).replaceAll('{name}', name ?? '');

  @override
  void initState() {
    super.initState();
    widget.leaveOnOpen ? _openLeave() : _load();
  }

  @override
  void dispose() {
    nameController.dispose();
    inviteController.dispose();
    super.dispose();
  }

  Future<void> _openLeave() async {
    await _load();
    if (!mounted || members.isEmpty) return;
    if (!await _leave() && mounted) Navigator.pop(context);
  }

  Future<void> _load() async {
    try {
      final data = objects(
        await widget.api.request('GET', '/api/conversations/$roomId/members'),
      );
      if (mounted) setState(() => members = data);
    } catch (value) {
      if (mounted) setState(() => error = value.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await action();
    } catch (value) {
      if (mounted) setState(() => error = value.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _open(Widget screen) => Navigator.of(
    context,
  ).push<void>(MaterialPageRoute<void>(builder: (_) => screen));

  Future<void> _rename() async {
    final name = nameController.text.trim();
    if (name.isEmpty || name == groupName) return;
    await _run(() async {
      final updated = object(
        await widget.api.request('PATCH', '/api/conversations/$roomId', {
          'name': name,
        }),
      );
      widget.conversation
        ..clear()
        ..addAll(updated);
    });
  }

  Future<void> _invite() async {
    final usernames = inviteController.text
        .split(RegExp(r'[\s,]+'))
        .map((item) => item.trim().replaceFirst('@', ''))
        .where((item) => item.isNotEmpty)
        .toSet()
        .toList();
    if (usernames.isEmpty) return;
    await _run(() async {
      await widget.api.request('POST', '/api/conversations/$roomId/members', {
        'usernames': usernames,
      });
      inviteController.clear();
      await _load();
    });
  }

  Future<void> _setRole(Object? memberId, String role) => widget.api.request(
    'PATCH',
    '/api/conversations/$roomId/members/$memberId',
    {'role': role},
  );

  Future<void> _delete(Object? memberId) => widget.api.request(
    'DELETE',
    '/api/conversations/$roomId/members/$memberId',
  );

  Future<bool> _confirm(String title, String body, String action) async =>
      await showModalBottomSheet<bool>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) =>
            _ConfirmSheet(title: title, body: body, actionLabel: action),
      ) ??
      false;

  /// Returns false when the user cancels.
  Future<bool> _leave() async {
    if (!isOwner) {
      final yes = await _confirm(
        t('group.leaveTitle', groupName),
        t('group.leaveHint'),
        t('group.leave'),
      );
      if (yes && mounted) await _run(_leaveNow);
      return yes;
    }
    final heirs = members.where((member) => member['id'] != myId).toList();
    if (heirs.isEmpty) return true;
    final heir = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ConfirmSheet(
        title: t('group.leaveTitle', groupName),
        body: t('group.leaveOwnerHint'),
        actionLabel: t('group.leaveTransfer'),
        heirs: heirs,
        api: widget.api,
      ),
    );
    if (heir == null || !mounted) return false;
    await _run(() async {
      await _setRole(heir, 'owner');
      // If leaving fails, the list must already show the new owner.
      await _load();
      await _leaveNow();
    });
    return true;
  }

  Future<void> _leaveNow() async {
    await _delete(myId);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _archive() => _run(() async {
    await ChatRecords(widget.api).setArchived(roomId, true);
    if (mounted) Navigator.pop(context, true);
  });

  Future<void> _report() async {
    final sent = await showReportSheet(
      context,
      title: t('chatx.reportGroup'),
      send: (reason, details) =>
          ChatRecords(widget.api).reportGroup(roomId, reason, details),
    );
    if (!sent || !mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(t('friend.reportSent'))));
  }

  Future<void> _memberActions(Json member) async {
    final admin = member['role'] == 'admin';
    final name = _name(member);
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          SocoTokens.space4,
          0,
          SocoTokens.space4,
          SocoTokens.space6,
        ),
        child: Column(
          children: [
            Row(
              children: [
                _avatar(member),
                const SizedBox(width: SocoTokens.space3),
                Expanded(child: _nameText(name)),
              ],
            ),
            const SizedBox(height: SocoTokens.space3),
            SovoCard(
              child: Column(
                children: [
                  for (final (value, icon, key) in [
                    (
                      admin ? 'member' : 'admin',
                      LucideIcons.shieldCheck,
                      admin
                          ? 'group.action.removeAdmin'
                          : 'group.action.makeAdmin',
                    ),
                    ('owner', LucideIcons.crown, 'group.action.transfer'),
                    ('remove', LucideIcons.userMinus, 'group.action.remove'),
                  ])
                    ListTile(
                      key: ValueKey('group-member-action-$value'),
                      leading: AppIcon(
                        icon,
                        size: SocoTokens.iconMd,
                        color: value == 'remove'
                            ? Theme.of(sheet).colorScheme.error
                            : context.sovo.text,
                      ),
                      title: Text(
                        t(key),
                        style: value == 'remove'
                            ? TextStyle(
                                color: Theme.of(sheet).colorScheme.error,
                              )
                            : null,
                      ),
                      onTap: () => Navigator.pop(sheet, value),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    final confirmed = switch (action) {
      'remove' => await _confirm(
        t('group.confirmRemove', name),
        t('group.confirmRemoveHint'),
        t('group.action.remove'),
      ),
      'owner' => await _confirm(
        t('group.confirmTransfer', name),
        t('group.confirmTransferHint'),
        t('group.action.transfer'),
      ),
      _ => true,
    };
    if (!confirmed || !mounted) return;
    await _run(() async {
      await (action == 'remove'
          ? _delete(member['id'])
          : _setRole(member['id'], action));
      await _load();
    });
  }

  Widget _avatar(Json member) => UserAvatar(
    name: _name(member),
    username: member['username']?.toString(),
    size: 42,
    online: member['online'] == true,
    fetchProfileImage: !widget.api.isDemo,
  );

  Widget _nameText(String name) => Text(
    name,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: SocoTokens.body,
      fontWeight: FontWeight.w600,
      color: context.sovo.text,
    ),
  );

  Widget _memberRow(Json member) {
    final self = member['id'] == myId;
    final role = member['role']?.toString() ?? 'member';
    final lead = role == 'owner' || role == 'admin';
    return ConstrainedBox(
      key: ValueKey('group-member-${member['id']}'),
      constraints: const BoxConstraints(minHeight: 58),
      child: Padding(
        padding: const EdgeInsets.only(
          left: SocoTokens.space3,
          right: SocoTokens.space1,
        ),
        child: Row(
          children: [
            _avatar(member),
            const SizedBox(width: SocoTokens.space3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _nameText(
                    self
                        ? '${_name(member)} · ${t('group.you')}'
                        : _name(member),
                  ),
                  Text(
                    member['online'] == true
                        ? t('newChat.online')
                        : '@${member['username']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: SocoTokens.caption,
                      color: context.sovo.text2,
                    ),
                  ),
                ],
              ),
            ),
            if (lead)
              Container(
                margin: const EdgeInsets.symmetric(
                  horizontal: SocoTokens.space2,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: context.sovo.primarySoft,
                  borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
                ),
                child: Text(
                  t('group.role.$role'),
                  style: TextStyle(
                    fontSize: SocoTokens.caption,
                    fontWeight: FontWeight.w600,
                    color: context.sovo.onPrimarySoft,
                  ),
                ),
              ),
            if (isOwner && !self && role != 'owner')
              IconButton(
                key: ValueKey('group-member-options-${member['id']}'),
                tooltip: t('group.action.options', _name(member)),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  foregroundColor: context.sovo.text2,
                ),
                onPressed: busy ? null : () => _memberActions(member),
                icon: const AppIcon(LucideIcons.ellipsis),
              ),
          ],
        ),
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    String? hint,
    required Widget action,
  }) => Row(
    children: [
      Expanded(
        child: TextField(
          controller: controller,
          enabled: !busy,
          maxLength: controller == nameController ? 120 : null,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            counterText: '',
          ),
        ),
      ),
      const SizedBox(width: SocoTokens.space2),
      action,
    ],
  );

  @override
  Widget build(BuildContext context) {
    final needle = query.toLowerCase();
    final visible = members.where((member) {
      final lead = member['role'] == 'owner' || member['role'] == 'admin';
      return (_name(member).toLowerCase().contains(needle) ||
              '${member['username']}'.toLowerCase().contains(needle)) &&
          switch (filter) {
            _Filter.all => true,
            _Filter.admins => lead,
            _Filter.online => member['online'] == true,
          };
    }).toList();
    final canLeave =
        myRole != null && (!isOwner || members.any((m) => m['id'] != myId));
    return Scaffold(
      key: const ValueKey('group-members-screen'),
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        title: t('group.manage.title'),
        subtitle: groupName,
        scene: SkyScene.explore,
        actions: [
          if (canManage)
            IconButton(
              key: const ValueKey('group-invites-open'),
              tooltip: t('group.invites.title'),
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => GroupInvitesScreen(
                    api: widget.api,
                    conversationId: roomId,
                    groupName: groupName,
                  ),
                ),
              ),
              icon: const AppIcon(LucideIcons.link),
            ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(
                SocoTokens.space4,
                0,
                SocoTokens.space4,
                SocoTokens.space8,
              ),
              children: [
                if (canManage) ...[
                  SovoCard(
                    padding: const EdgeInsets.all(SocoTokens.space3),
                    child: Column(
                      children: [
                        _field(
                          controller: nameController,
                          label: t('newGroup.name'),
                          action: FilledButton(
                            onPressed: busy ? null : _rename,
                            child: Text(t('group.manage.rename')),
                          ),
                        ),
                        const SizedBox(height: SocoTokens.space3),
                        _field(
                          controller: inviteController,
                          label: t('group.manage.invite'),
                          hint: '@username',
                          action: IconButton(
                            tooltip: t('group.manage.add'),
                            onPressed: busy ? null : _invite,
                            icon: const AppIcon(LucideIcons.userPlus),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: SocoTokens.space3),
                ],
                if (error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: SocoTokens.space3),
                    child: Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                TextField(
                  key: const ValueKey('group-member-search'),
                  decoration: InputDecoration(
                    hintText: t('group.manage.search'),
                    prefixIcon: const Padding(
                      padding: EdgeInsets.all(SocoTokens.space3),
                      child: AppIcon(
                        LucideIcons.search,
                        size: SocoTokens.iconMd,
                      ),
                    ),
                  ),
                  onChanged: (value) => setState(() => query = value.trim()),
                ),
                const SizedBox(height: SocoTokens.space3),
                SovoSegmented<_Filter>(
                  items: {
                    for (final item in _Filter.values)
                      item: t('group.filter.${item.name}'),
                  },
                  value: filter,
                  onChanged: (value) => setState(() => filter = value),
                  itemKey: (value) => ValueKey('group-filter-${value.name}'),
                ),
                SovoSectionTitle('${t('group.members')} · ${visible.length}'),
                if (visible.isEmpty)
                  Text(
                    t('newChat.noMatch'),
                    style: TextStyle(color: context.sovo.text2),
                  )
                else
                  SovoCard(
                    child: Column(
                      children: [for (final m in visible) _memberRow(m)],
                    ),
                  ),
                SovoSectionTitle(t('groupAdmin.section')),
                SovoCard(
                  child: Column(
                    children: [
                      SovoRow(
                        key: const ValueKey('group-nicknames-open'),
                        icon: LucideIcons.pencil,
                        color: SovoTileColors.pink,
                        title: t('chatx.nicknames'),
                        onTap: () => _open(
                          GroupNicknamesScreen(
                            api: widget.api,
                            conversationId: roomId,
                            groupName: groupName,
                          ),
                        ),
                      ),
                      SovoRow(
                        key: const ValueKey('group-notifications-open'),
                        icon: LucideIcons.bell,
                        title: t('groupAdmin.notifications'),
                        onTap: () => _open(
                          GroupNotificationsScreen(
                            api: widget.api,
                            conversationId: roomId,
                            groupName: groupName,
                          ),
                        ),
                      ),
                      if (canManage) ...[
                        SovoRow(
                          key: const ValueKey('group-permissions-open'),
                          icon: LucideIcons.shieldCheck,
                          color: SovoTileColors.violet,
                          title: t('groupAdmin.permissions'),
                          onTap: () => _open(
                            GroupPermissionsScreen(
                              api: widget.api,
                              conversationId: roomId,
                              groupName: groupName,
                              isOwner: isOwner,
                            ),
                          ),
                        ),
                        SovoRow(
                          key: const ValueKey('group-audit-open'),
                          icon: LucideIcons.history,
                          color: SovoTileColors.slate,
                          title: t('groupAdmin.audit'),
                          onTap: () => _open(
                            GroupAuditScreen(
                              api: widget.api,
                              conversationId: roomId,
                              groupName: groupName,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: SocoTokens.space4),
                SovoCard(
                  child: Column(
                    children: [
                      SovoRow(
                        key: const ValueKey('group-archive'),
                        icon: LucideIcons.archive,
                        color: SovoTileColors.slate,
                        title: t('chatx.archive'),
                        onTap: busy ? null : _archive,
                      ),
                      SovoRow(
                        key: const ValueKey('group-report'),
                        icon: LucideIcons.flag,
                        color: SovoTileColors.red,
                        title: t('chatx.reportGroup'),
                        onTap: _report,
                      ),
                    ],
                  ),
                ),
                if (canLeave) ...[
                  const SizedBox(height: SocoTokens.space4),
                  SovoCard(
                    child: ListTile(
                      key: const ValueKey('group-leave'),
                      enabled: !busy,
                      leading: AppIcon(
                        LucideIcons.logOut,
                        size: SocoTokens.iconMd,
                        color: Theme.of(context).colorScheme.error,
                      ),
                      title: Text(
                        t('group.leave'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                      onTap: _leave,
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

/// Confirms a destructive action. With [heirs] it pops the chosen member id,
/// otherwise `true`.
class _ConfirmSheet extends StatefulWidget {
  const _ConfirmSheet({
    required this.title,
    required this.body,
    required this.actionLabel,
    this.heirs = const [],
    this.api,
  });

  final String title;
  final String body;
  final String actionLabel;
  final List<Json> heirs;
  final Api? api;

  @override
  State<_ConfirmSheet> createState() => _ConfirmSheetState();
}

class _ConfirmSheetState extends State<_ConfirmSheet> {
  Object? heir;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    key: const ValueKey('group-confirm-sheet'),
    padding: const EdgeInsets.fromLTRB(
      SocoTokens.space4,
      0,
      SocoTokens.space4,
      SocoTokens.space6,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.title,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: SocoTokens.page,
            fontWeight: FontWeight.w700,
            color: context.sovo.text,
          ),
        ),
        const SizedBox(height: SocoTokens.space2),
        Text(
          widget.body,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: SocoTokens.label,
            color: context.sovo.text2,
          ),
        ),
        const SizedBox(height: SocoTokens.space4),
        if (widget.heirs.isNotEmpty) ...[
          SovoCard(
            child: Column(
              children: [
                for (final member in widget.heirs)
                  ListTile(
                    key: ValueKey('group-heir-${member['id']}'),
                    selected: heir == member['id'],
                    leading: UserAvatar(
                      name: _name(member),
                      username: member['username']?.toString(),
                      size: 40,
                      fetchProfileImage: !widget.api!.isDemo,
                    ),
                    title: Text(_name(member)),
                    trailing: SovoCheckMark(selected: heir == member['id']),
                    onTap: () => setState(() => heir = member['id']),
                  ),
              ],
            ),
          ),
          const SizedBox(height: SocoTokens.space3),
        ],
        FilledButton(
          key: const ValueKey('group-confirm-action'),
          style: FilledButton.styleFrom(backgroundColor: context.sovo.badge),
          onPressed: widget.heirs.isNotEmpty && heir == null
              ? null
              : () => Navigator.pop(context, heir ?? true),
          child: Text(widget.actionLabel),
        ),
        const SizedBox(height: SocoTokens.space2),
        OutlinedButton(
          style: OutlinedButton.styleFrom(foregroundColor: context.sovo.accent),
          onPressed: () => Navigator.pop(context),
          child: Text(tr(context, 'group.stay')),
        ),
      ],
    ),
  );
}
