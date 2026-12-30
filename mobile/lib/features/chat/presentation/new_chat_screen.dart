import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../../../widgets.dart';
import '../../../core/theme/sovo_hues.dart';

String _name(Json person) =>
    person['displayName']?.toString() ?? person['username']?.toString() ?? '';

bool _matches(Json person, String query) =>
    _name(person).toLowerCase().contains(query) ||
    (person['username']?.toString().toLowerCase().contains(query) ?? false);

Widget _avatar(Json person, Api api, {double size = 42}) => UserAvatar(
  name: _name(person),
  username: person['username']?.toString(),
  size: size,
  online: person['online'] == true,
  fetchProfileImage: !api.isDemo,
);

Widget _personText(BuildContext context, Json person) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text(
      _name(person),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: SocoTokens.body,
        fontWeight: FontWeight.w600,
        color: context.sovo.text,
      ),
    ),
    Text(
      person['online'] == true
          ? tr(context, 'newChat.online')
          : '@${person['username']}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: SocoTokens.caption, color: context.sovo.text2),
    ),
  ],
);

Widget _notice(BuildContext context, String text, {bool error = false}) =>
    Padding(
      padding: const EdgeInsets.symmetric(vertical: SocoTokens.space3),
      child: Text(
        text,
        style: TextStyle(
          fontSize: SocoTokens.label,
          color: error
              ? Theme.of(context).colorScheme.error
              : context.sovo.text2,
        ),
      ),
    );

InputDecoration _searchDecoration(String hint) => InputDecoration(
  hintText: hint,
  prefixIcon: const Padding(
    padding: EdgeInsets.all(SocoTokens.space3),
    child: AppIcon(LucideIcons.search, size: SocoTokens.iconMd),
  ),
);

/// Loads the accepted friends for both screens of this flow.
mixin _FriendList<T extends StatefulWidget> on State<T> {
  Api get api;
  List<Json> friends = [];
  bool loading = true;
  bool busy = false;
  String error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = objects(await api.request('GET', '/api/friends'));
      if (mounted) setState(() => friends = data);
    } catch (value) {
      if (mounted) setState(() => error = apiErrorKey(value));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  /// Creates a conversation and returns it to the caller of the screen.
  Future<void> open(String path, Json body) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final room = object(await api.request('POST', path, body));
      if (mounted) Navigator.pop(context, room);
    } catch (value) {
      if (mounted) setState(() => error = apiErrorKey(value));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

/// Starts a direct or group chat. Pops with the created conversation.
class NewChatScreen extends StatefulWidget {
  const NewChatScreen({super.key, required this.api, this.onScanQr});

  final Api api;
  final VoidCallback? onScanQr;

  @override
  State<NewChatScreen> createState() => _NewChatScreenState();
}

class _NewChatScreenState extends State<NewChatScreen> with _FriendList {
  String query = '';

  @override
  Api get api => widget.api;

  void _direct(String username) =>
      open('/api/conversations/direct', {'username': username});

  Future<void> _group() async {
    final room = await Navigator.of(context).push<Json>(
      MaterialPageRoute(builder: (_) => CreateGroupScreen(api: widget.api)),
    );
    if (mounted && room != null) Navigator.pop(context, room);
  }

  @override
  Widget build(BuildContext context) {
    final username = query.replaceFirst('@', '');
    final needle = username.toLowerCase();
    final visible = friends.where((f) => _matches(f, needle)).toList();
    final exact = friends.any(
      (f) => f['username']?.toString().toLowerCase() == needle,
    );
    final scan = widget.onScanQr;
    return Scaffold(
      key: const ValueKey('new-chat-screen'),
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        title: tr(context, 'newChat.title'),
        actions: [
          if (scan != null)
            IconButton(
              key: const ValueKey('new-chat-scan'),
              tooltip: tr(context, 'newChat.scanQr'),
              onPressed: () {
                Navigator.pop(context);
                scan();
              },
              icon: const AppIcon(LucideIcons.qrCode),
            ),
        ],
      ),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(
          SocoTokens.space4,
          0,
          SocoTokens.space4,
          SocoTokens.space6,
        ),
        children: [
          TextField(
            key: const ValueKey('new-chat-search'),
            textInputAction: TextInputAction.search,
            decoration: _searchDecoration(tr(context, 'newChat.search')),
            onChanged: (value) => setState(() => query = value.trim()),
          ),
          const SizedBox(height: SocoTokens.space3),
          SovoCard(
            child: ListTile(
              key: const ValueKey('new-chat-group'),
              enabled: !busy,
              leading: const SovoIconTile(
                LucideIcons.users,
                color: SovoHues.blue600,
              ),
              title: Text(tr(context, 'newChat.createGroup')),
              subtitle: Text(tr(context, 'newChat.createGroupHint')),
              trailing: const AppIcon(LucideIcons.chevronRight),
              onTap: _group,
            ),
          ),
          if (error.isNotEmpty)
            _notice(context, tr(context, error), error: true),
          if (username.isNotEmpty && !exact) ...[
            const SizedBox(height: SocoTokens.space3),
            SovoCard(
              child: ListTile(
                key: const ValueKey('new-chat-username'),
                enabled: !busy,
                leading: const SovoIconTile(
                  LucideIcons.messageCircle,
                  color: SovoHues.brandViolet,
                ),
                title: Text(
                  tr(
                    context,
                    'newChat.messageTo',
                  ).replaceAll('{name}', username),
                ),
                onTap: () => _direct(username),
              ),
            ),
          ],
          SovoSectionTitle(tr(context, 'newChat.friends')),
          if (loading)
            const Center(child: CircularProgressIndicator())
          else if (visible.isEmpty)
            _notice(
              context,
              tr(
                context,
                friends.isEmpty ? 'newChat.noFriends' : 'newChat.noMatch',
              ),
            )
          else
            SovoCard(
              child: Column(
                children: [
                  for (final friend in visible)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SocoTokens.space3,
                        vertical: SocoTokens.space2,
                      ),
                      child: Row(
                        children: [
                          _avatar(friend, widget.api),
                          const SizedBox(width: SocoTokens.space3),
                          Expanded(child: _personText(context, friend)),
                          const SizedBox(width: SocoTokens.space2),
                          FilledButton(
                            key: ValueKey('new-chat-${friend['username']}'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(56, SocoTokens.touch),
                              padding: const EdgeInsets.symmetric(
                                horizontal: SocoTokens.space3,
                              ),
                              backgroundColor: context.sovo.primarySoft,
                              foregroundColor: context.sovo.onPrimarySoft,
                            ),
                            onPressed: busy
                                ? null
                                : () => _direct(friend['username'].toString()),
                            child: Text(tr(context, 'newChat.message')),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Names a group and picks its first members. Pops with the created group.
class CreateGroupScreen extends StatefulWidget {
  const CreateGroupScreen({super.key, required this.api});

  final Api api;

  @override
  State<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<CreateGroupScreen>
    with _FriendList {
  final name = TextEditingController();
  final selected = <String>{};
  String query = '';

  @override
  Api get api => widget.api;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  void _toggle(String username) => setState(() {
    if (!selected.remove(username)) selected.add(username);
  });

  @override
  Widget build(BuildContext context) {
    final visible = friends.where((f) => _matches(f, query)).toList();
    return Scaffold(
      key: const ValueKey('create-group-screen'),
      backgroundColor: context.sovo.bg,
      resizeToAvoidBottomInset: false,
      appBar: SkyAppBar(
        title: tr(context, 'newChat.createGroup'),
        subtitle: tr(
          context,
          'newGroup.selected',
        ).replaceAll('{count}', '${selected.length}'),
      ),
      bottomNavigationBar: SovoBottomBar(
        child: FilledButton(
          key: const ValueKey('create-group-submit'),
          onPressed: busy || name.text.trim().isEmpty || selected.isEmpty
              ? null
              : () => open('/api/conversations/groups', {
                  'name': name.text.trim(),
                  'usernames': selected.toList(),
                }),
          child: Text(
            busy
                ? tr(context, 'newGroup.creating')
                : tr(
                    context,
                    'newGroup.create',
                  ).replaceAll('{count}', '${selected.length + 1}'),
          ),
        ),
      ),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(
          SocoTokens.space4,
          0,
          SocoTokens.space4,
          SocoTokens.space6,
        ),
        children: [
          TextField(
            key: const ValueKey('create-group-name'),
            controller: name,
            enabled: !busy,
            maxLength: 120,
            decoration: InputDecoration(
              labelText: tr(context, 'newGroup.name'),
              hintText: tr(context, 'newGroup.nameHint'),
              counterText: '',
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (selected.isNotEmpty) ...[
            const SizedBox(height: SocoTokens.space3),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final friend in friends)
                    if (selected.contains(friend['username']))
                      _picked(context, friend),
                ],
              ),
            ),
          ],
          const SizedBox(height: SocoTokens.space3),
          TextField(
            key: const ValueKey('create-group-search'),
            decoration: _searchDecoration(
              tr(context, 'newGroup.searchFriends'),
            ),
            onChanged: (value) =>
                setState(() => query = value.trim().toLowerCase()),
          ),
          if (error.isNotEmpty)
            _notice(context, tr(context, error), error: true),
          const SizedBox(height: SocoTokens.space3),
          if (loading)
            const Center(child: CircularProgressIndicator())
          else if (visible.isEmpty)
            _notice(
              context,
              tr(
                context,
                friends.isEmpty ? 'newGroup.noFriends' : 'newChat.noMatch',
              ),
            )
          else
            SovoCard(
              child: Column(
                children: [
                  for (final friend in visible)
                    MergeSemantics(
                      child: Semantics(
                        checked: selected.contains(friend['username']),
                        child: InkWell(
                          key: ValueKey('create-group-${friend['username']}'),
                          onTap: busy
                              ? null
                              : () => _toggle(friend['username'].toString()),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: SocoTokens.space3,
                              vertical: SocoTokens.space2,
                            ),
                            child: Row(
                              children: [
                                _avatar(friend, widget.api),
                                const SizedBox(width: SocoTokens.space3),
                                Expanded(child: _personText(context, friend)),
                                const SizedBox(width: SocoTokens.space2),
                                SovoCheckMark(
                                  selected: selected.contains(
                                    friend['username'],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _picked(BuildContext context, Json friend) => Semantics(
    button: true,
    label: tr(context, 'newGroup.remove').replaceAll('{name}', _name(friend)),
    excludeSemantics: true,
    child: InkWell(
      key: ValueKey('create-group-picked-${friend['username']}'),
      borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
      onTap: busy ? null : () => _toggle(friend['username'].toString()),
      child: SizedBox(
        width: 68,
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                _avatar(friend, widget.api, size: 48),
                Positioned(
                  top: -2,
                  right: -4,
                  child: Container(
                    width: 20,
                    height: 20,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: SovoHues.slate600,
                      shape: BoxShape.circle,
                    ),
                    child: const AppIcon(
                      LucideIcons.x,
                      size: 12,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: SocoTokens.space1),
            Text(
              _name(friend),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: SocoTokens.caption,
                fontWeight: FontWeight.w500,
                color: context.sovo.text,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
