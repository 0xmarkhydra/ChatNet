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
import 'widgets/chat_load_state.dart';

String _name(Json member) =>
    '${member['displayName'] ?? member['username'] ?? ''}';
String _nickname(Json member) => '${member['nickname'] ?? ''}'.trim();

/// Nicknames that everyone in the group sees. Members set their own; the owner
/// and admins also set those of others, but only the owner names the owner.
class GroupNicknamesScreen extends StatefulWidget {
  const GroupNicknamesScreen({
    super.key,
    required this.api,
    required this.conversationId,
    required this.groupName,
  });

  final Api api;
  final int conversationId;
  final String groupName;

  @override
  State<GroupNicknamesScreen> createState() => _GroupNicknamesScreenState();
}

class _GroupNicknamesScreenState extends State<GroupNicknamesScreen> {
  late final records = ChatRecords(widget.api);
  List<Json> members = [];
  bool loading = true, failed = false;
  String query = '';

  Object? get _me => widget.api.user['id'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      members = await records.members(widget.conversationId);
      failed = false;
    } catch (_) {
      failed = true;
    }
    if (mounted) setState(() => loading = false);
  }

  bool _canEdit(Json member) {
    final role = members.where((m) => m['id'] == _me).firstOrNull?['role'];
    return member['id'] == _me ||
        role == 'owner' ||
        (role == 'admin' && member['role'] != 'owner');
  }

  Future<void> _edit(Json member) async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => _NicknameDialog(member: member),
    );
    if (value == null || value == _nickname(member) || !mounted) return;
    try {
      await records.setNickname(widget.conversationId, member['id'], value);
      if (mounted) setState(() => member['nickname'] = value);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, 'chatx.nicknameFailed'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final needle = query.toLowerCase();
    final visible = members
        .where(
          (m) => '${_name(m)} ${m['username']} ${_nickname(m)}'
              .toLowerCase()
              .contains(needle),
        )
        .toList();
    return Scaffold(
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        title: tr(context, 'chatx.nicknames'),
        subtitle: tr(context, 'chatx.nicknamesHint'),
        scene: SkyScene.explore,
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : failed
          ? ChatLoadState(tr(context, 'groupAdmin.loadFailed'), onRetry: _load)
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                SocoTokens.space4,
                0,
                SocoTokens.space4,
                SocoTokens.space8,
              ),
              children: [
                TextField(
                  decoration: InputDecoration(
                    hintText: tr(context, 'group.manage.search'),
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
                if (visible.isEmpty)
                  Text(
                    tr(context, 'newChat.noMatch'),
                    style: TextStyle(color: context.sovo.text2),
                  )
                else
                  SovoCard(
                    child: Column(
                      children: [
                        for (final member in visible)
                          SovoRow(
                            key: ValueKey('group-nickname-${member['id']}'),
                            leading: UserAvatar(
                              name: _name(member),
                              username: member['username']?.toString(),
                              size: 42,
                              fetchProfileImage: !widget.api.isDemo,
                            ),
                            title: _nickname(member).isEmpty
                                ? _name(member)
                                : _nickname(member),
                            subtitle: _nickname(member).isEmpty
                                ? tr(context, 'chatx.nicknameNone')
                                : _name(member),
                            trailing: _canEdit(member)
                                ? AppIcon(
                                    LucideIcons.pencil,
                                    size: SocoTokens.iconSm,
                                    color: context.sovo.text2,
                                  )
                                : const SizedBox.shrink(),
                            onTap: _canEdit(member)
                                ? () => _edit(member)
                                : null,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

class _NicknameDialog extends StatefulWidget {
  const _NicknameDialog({required this.member});

  final Json member;

  @override
  State<_NicknameDialog> createState() => _NicknameDialogState();
}

class _NicknameDialogState extends State<_NicknameDialog> {
  late final input = TextEditingController(text: _nickname(widget.member));

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(_name(widget.member)),
    content: TextField(
      key: const ValueKey('group-nickname-field'),
      controller: input,
      autofocus: true,
      maxLength: 64,
      decoration: InputDecoration(
        labelText: tr(context, 'chatx.nicknames'),
        helperText: tr(context, 'chatx.nicknameClear'),
        helperMaxLines: 2,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr(context, 'common.cancel')),
      ),
      FilledButton(
        key: const ValueKey('group-nickname-save'),
        onPressed: () => Navigator.pop(context, input.text.trim()),
        child: Text(tr(context, 'friend.save')),
      ),
    ],
  );
}
