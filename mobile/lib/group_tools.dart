import 'package:flutter/material.dart';

import 'api.dart';
import 'localization.dart';
import 'core/widgets/app_icon.dart';
import 'features/chat/presentation/group_invites_screen.dart';
import 'media_viewer.dart';
import 'theme.dart';
import 'widgets.dart';

Future<Json?> showCreateGroupDialog(BuildContext context, Api api) {
  return showDialog<Json>(
    context: context,
    builder: (context) => _CreateGroupDialog(api: api),
  );
}

class _CreateGroupDialog extends StatefulWidget {
  const _CreateGroupDialog({required this.api});

  final Api api;

  @override
  State<_CreateGroupDialog> createState() => _CreateGroupDialogState();
}

class _CreateGroupDialogState extends State<_CreateGroupDialog> {
  final nameController = TextEditingController();
  List<Json> friends = [];
  final selected = <String>{};
  bool loading = true;
  bool saving = false;
  String error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = objects(await widget.api.request('GET', '/api/friends'));
      if (mounted) {
        setState(() {
          friends = data;
          loading = false;
        });
      }
    } catch (value) {
      if (mounted) {
        setState(() {
          error = value.toString();
          loading = false;
        });
      }
    }
  }

  Future<void> _create() async {
    final name = nameController.text.trim();
    if (name.isEmpty || selected.isEmpty) return;
    setState(() {
      saving = true;
      error = '';
    });
    try {
      final room = object(
        await widget.api.request('POST', '/api/conversations/groups', {
          'name': name,
          'usernames': selected.toList(),
        }),
      );
      if (mounted) Navigator.pop(context, room);
    } catch (value) {
      if (mounted) setState(() => error = value.toString());
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  void dispose() {
    nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Tạo nhóm mới'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              maxLength: 120,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Tên nhóm',
                counterText: '',
                prefixIcon: Icon(Icons.groups_rounded),
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Chọn bạn bè · ${selected.length} đã chọn',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 300),
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : friends.isEmpty
                  ? const EmptyState(
                      icon: Icons.people_outline,
                      title: 'Chưa có bạn bè',
                      description: 'Kết bạn trước khi tạo nhóm.',
                    )
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        for (final friend in friends)
                          CheckboxListTile(
                            value: selected.contains(friend['username']),
                            onChanged: saving
                                ? null
                                : (checked) {
                                    setState(() {
                                      if (checked == true) {
                                        selected.add(friend['username']);
                                      } else {
                                        selected.remove(friend['username']);
                                      }
                                    });
                                  },
                            secondary: UserAvatar(
                              name:
                                  friend['displayName']?.toString() ??
                                  friend['username']?.toString() ??
                                  '',
                              username: friend['username']?.toString(),
                              size: 42,
                              online: friend['online'] == true,
                              fetchProfileImage: !widget.api.isDemo,
                            ),
                            title: Text(
                              friend['displayName']?.toString() ??
                                  friend['username']?.toString() ??
                                  '',
                            ),
                            subtitle: Text('@${friend['username']}'),
                          ),
                      ],
                    ),
            ),
            if (error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  error,
                  style: const TextStyle(color: Color(0xFFBE123C)),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed:
              saving || nameController.text.trim().isEmpty || selected.isEmpty
              ? null
              : _create,
          child: Text(saving ? 'Đang tạo...' : 'Tạo nhóm'),
        ),
      ],
    );
  }
}

Future<bool> showGroupSettings(
  BuildContext context,
  Api api,
  Json conversation,
) async {
  return await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        builder: (context) =>
            _GroupSettingsSheet(api: api, conversation: conversation),
      ) ??
      false;
}

class _GroupSettingsSheet extends StatefulWidget {
  const _GroupSettingsSheet({required this.api, required this.conversation});

  final Api api;
  final Json conversation;

  @override
  State<_GroupSettingsSheet> createState() => _GroupSettingsSheetState();
}

class _GroupSettingsSheetState extends State<_GroupSettingsSheet> {
  late final nameController = TextEditingController(
    text: widget.conversation['name']?.toString(),
  );
  final inviteController = TextEditingController();
  List<Json> members = [];
  bool loading = true;
  bool busy = false;
  String error = '';

  int get roomId => (widget.conversation['id'] as num).toInt();
  Json? get currentMember {
    final found = members.where(
      (member) => member['id'] == widget.api.user['id'],
    );
    return found.isEmpty ? null : found.first;
  }

  bool get canManage =>
      currentMember?['role'] == 'owner' || currentMember?['role'] == 'admin';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = objects(
        await widget.api.request('GET', '/api/conversations/$roomId/members'),
      );
      if (mounted) {
        setState(() {
          members = data;
          loading = false;
          error = '';
        });
      }
    } catch (value) {
      if (mounted) {
        setState(() {
          error = value.toString();
          loading = false;
        });
      }
    }
  }

  Future<void> _rename() async {
    final name = nameController.text.trim();
    if (name.isEmpty || name == widget.conversation['name']) return;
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

  Future<void> _role(Json member, String role) async {
    await _run(() async {
      await widget.api.request(
        'PATCH',
        '/api/conversations/$roomId/members/${member['id']}',
        {'role': role},
      );
      await _load();
    });
  }

  Future<void> _remove(Json member) async {
    await _run(() async {
      await widget.api.request(
        'DELETE',
        '/api/conversations/$roomId/members/${member['id']}',
      );
      if (member['id'] == widget.api.user['id'] && mounted) {
        Navigator.pop(context, true);
      } else {
        await _load();
      }
    });
  }

  Future<void> _run(Future<void> Function() action) async {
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

  @override
  void dispose() {
    nameController.dispose();
    inviteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .82,
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Quản lý nhóm',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        Text(
                          currentMember?['role'] == 'owner'
                              ? 'Bạn là chủ nhóm'
                              : currentMember?['role'] == 'admin'
                              ? 'Bạn là quản trị viên'
                              : 'Bạn là thành viên',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: tr(context, 'common.close'),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              if (canManage) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: nameController,
                        enabled: !busy,
                        maxLength: 120,
                        decoration: const InputDecoration(
                          labelText: 'Tên nhóm',
                          counterText: '',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: busy ? null : _rename,
                      child: const Text('Đổi tên'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: inviteController,
                        enabled: !busy,
                        decoration: const InputDecoration(
                          labelText: 'Mời bằng @username',
                          hintText: 'linh, alex',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Thêm thành viên',
                      onPressed: busy ? null : _invite,
                      icon: const AppIcon(LucideIcons.userPlus),
                    ),
                    IconButton(
                      key: const ValueKey('group-invites-open'),
                      tooltip: tr(context, 'group.invites.title'),
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => GroupInvitesScreen(
                            api: widget.api,
                            conversationId: roomId,
                          ),
                        ),
                      ),
                      icon: const AppIcon(LucideIcons.link),
                    ),
                  ],
                ),
              ],
              if (error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    error,
                    style: const TextStyle(color: Color(0xFFBE123C)),
                  ),
                ),
              const SizedBox(height: 12),
              Expanded(
                child: loading
                    ? const Center(child: CircularProgressIndicator())
                    : ListView.separated(
                        itemCount: members.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final member = members[index];
                          final self = member['id'] == widget.api.user['id'];
                          final owner = currentMember?['role'] == 'owner';
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: UserAvatar(
                              name:
                                  member['displayName']?.toString() ??
                                  member['username']?.toString() ??
                                  '',
                              username: member['username']?.toString(),
                              size: 44,
                              online: member['online'] == true,
                              fetchProfileImage: !widget.api.isDemo,
                            ),
                            title: Text(
                              '${member['displayName'] ?? member['username']}${self ? ' · Bạn' : ''}',
                            ),
                            subtitle: Text(
                              '${member['role'] == 'owner'
                                  ? 'Chủ nhóm'
                                  : member['role'] == 'admin'
                                  ? 'Quản trị viên'
                                  : 'Thành viên'}${member['online'] == true ? ' · online' : ''}',
                            ),
                            trailing: self && member['role'] != 'owner'
                                ? TextButton(
                                    onPressed: busy
                                        ? null
                                        : () => _remove(member),
                                    child: const Text(
                                      'Rời nhóm',
                                      style: TextStyle(color: Colors.red),
                                    ),
                                  )
                                : owner && member['role'] != 'owner'
                                ? PopupMenuButton<String>(
                                    enabled: !busy,
                                    onSelected: (value) {
                                      if (value == 'remove') {
                                        _remove(member);
                                      } else {
                                        _role(member, value);
                                      }
                                    },
                                    itemBuilder: (context) => [
                                      PopupMenuItem(
                                        value: member['role'] == 'admin'
                                            ? 'member'
                                            : 'admin',
                                        child: Text(
                                          member['role'] == 'admin'
                                              ? 'Gỡ admin'
                                              : 'Đặt admin',
                                        ),
                                      ),
                                      const PopupMenuItem(
                                        value: 'owner',
                                        child: Text('Chuyển chủ nhóm'),
                                      ),
                                      const PopupMenuItem(
                                        value: 'remove',
                                        child: Text(
                                          'Xóa khỏi nhóm',
                                          style: TextStyle(color: Colors.red),
                                        ),
                                      ),
                                    ],
                                  )
                                : null,
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showSharedContent(
  BuildContext context,
  Api api,
  Json conversation, {
  int channelId = 0,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _SharedContentSheet(
      api: api,
      conversation: conversation,
      channelId: channelId,
    ),
  );
}

class _SharedContentSheet extends StatefulWidget {
  const _SharedContentSheet({
    required this.api,
    required this.conversation,
    required this.channelId,
  });

  final Api api;
  final Json conversation;
  final int channelId;

  @override
  State<_SharedContentSheet> createState() => _SharedContentSheetState();
}

class _SharedContentSheetState extends State<_SharedContentSheet>
    with SingleTickerProviderStateMixin {
  static const _tabs = ['media', 'files', 'links', 'audio'];
  late final controller = TabController(length: _tabs.length, vsync: this);

  String _requestKind(String tab) => tab == 'audio' ? 'files' : tab;
  final values = <String, List<Json>>{};
  final nextBefore = <String, int>{};
  final loading = <String>{};
  final errors = <String, String>{};
  bool _searchOpen = false;
  String _query = '';

  bool _matches(Iterable<Object?> fields) =>
      _query.isEmpty ||
      fields.any(
        (field) => field?.toString().toLowerCase().contains(_query) == true,
      );

  Widget _searchEmpty({Widget? footer}) => KeyedSubtree(
    key: const ValueKey('chat-shared-search-no-matches'),
    child: _scrollableState(
      icon: LucideIcons.search,
      title: tr(context, 'chat.sharedSearch.empty'),
      description: '',
      footer: footer,
    ),
  );

  @override
  void initState() {
    super.initState();
    _load('media');
    controller.addListener(() {
      if (!controller.indexIsChanging) {
        _load(_requestKind(_tabs[controller.index]));
      }
    });
  }

  Future<void> _load(String kind, {bool append = false}) async {
    final before = append ? nextBefore[kind] : null;
    if (loading.contains(kind) ||
        (append ? before == null : values.containsKey(kind))) {
      return;
    }
    setState(() {
      loading.add(kind);
      errors.remove(kind);
    });
    try {
      final cursor = before == null ? '' : '&before=$before';
      final result = object(
        await widget.api.request(
          'GET',
          '/api/conversations/${widget.conversation['id']}/shared?kind=$kind&limit=48&channelId=${widget.channelId}$cursor',
        ),
      );
      if (!mounted) return;
      final page = objects(result['items']);
      final previous = append ? values[kind] ?? const <Json>[] : const <Json>[];
      final seen = previous.map((item) => item['id']).whereType<int>().toSet();
      final next = result['nextBefore'];
      setState(() {
        values[kind] = <Json>[
          ...previous,
          for (final item in page)
            if (item['id'] is! int || seen.add(item['id'] as int)) item,
        ];
        if (page.isNotEmpty &&
            next is int &&
            next > 0 &&
            (before == null || next < before)) {
          nextBefore[kind] = next;
        } else {
          nextBefore.remove(kind);
        }
      });
    } catch (value) {
      if (mounted) setState(() => errors[kind] = value.toString());
    } finally {
      if (mounted) setState(() => loading.remove(kind));
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .8,
        child: Column(
          children: [
            // PL-01b: the search field replaces the title inside the same
            // 56px header, so opening search never moves the list.
            Container(
              key: const ValueKey('chat-shared-header'),
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: _searchOpen
                        ? TextField(
                            key: const ValueKey('chat-shared-search-field'),
                            autofocus: true,
                            textInputAction: TextInputAction.search,
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: tr(context, 'chat.sharedSearch.hint'),
                            ),
                            onChanged: (value) => setState(
                              () => _query = value.trim().toLowerCase(),
                            ),
                          )
                        : Text(
                            'Nội dung đã chia sẻ',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                  ),
                  IconButton(
                    key: const ValueKey('chat-shared-search-toggle'),
                    tooltip: tr(
                      context,
                      _searchOpen
                          ? 'common.clearSearch'
                          : 'chat.sharedSearch.hint',
                    ),
                    isSelected: _searchOpen,
                    onPressed: () => setState(() {
                      _searchOpen = !_searchOpen;
                      if (!_searchOpen) _query = '';
                    }),
                    icon: const AppIcon(LucideIcons.search),
                    selectedIcon: const AppIcon(LucideIcons.x),
                  ),
                  IconButton(
                    tooltip: tr(context, 'common.close'),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            TabBar(
              controller: controller,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                for (final tab in _tabs)
                  Tab(
                    key: ValueKey('chat-shared-tab-$tab'),
                    text: tr(context, 'chat.sharedTab.$tab'),
                  ),
              ],
            ),
            Expanded(
              child: TabBarView(
                controller: controller,
                children: [
                  for (final kind in _tabs)
                    KeyedSubtree(
                      key: ValueKey('chat-shared-page-$kind'),
                      child: _items(kind),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _scrollableState({
    required IconData icon,
    required String title,
    required String description,
    Widget? footer,
  }) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      primary: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        child: constraints.maxHeight >= 200 && footer == null
            ? EmptyState(icon: icon, title: title, description: description)
            : Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    ?footer,
                  ],
                ),
              ),
      ),
    ),
  );

  Widget _emptyState({Widget? footer}) => _scrollableState(
    icon: Icons.collections_outlined,
    title: 'Chưa có nội dung',
    description: 'Nội dung được chia sẻ trong cuộc trò chuyện sẽ hiện ở đây.',
    footer: footer,
  );

  Widget? _pageFooter(String kind) {
    final requestKind = _requestKind(kind);
    if (!nextBefore.containsKey(requestKind)) return null;
    return Align(
      alignment: Alignment.center,
      child: OutlinedButton(
        key: ValueKey('chat-shared-load-more-$kind'),
        onPressed: loading.contains(requestKind)
            ? null
            : () => _load(requestKind, append: true),
        child: Text(
          tr(
            context,
            errors.containsKey(requestKind)
                ? 'reactions.sheet.retry'
                : 'chat.find.loadMore',
          ),
        ),
      ),
    );
  }

  Widget _items(String kind) {
    final requestKind = _requestKind(kind);
    final items = values[requestKind];
    final footer = _pageFooter(kind);
    if (loading.contains(requestKind) && items == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = errors[requestKind];
    if (error != null && error.isNotEmpty && items == null) {
      return _scrollableState(
        icon: Icons.cloud_off_outlined,
        title: 'Chưa tải được nội dung',
        description: error,
      );
    }
    if (items == null || items.isEmpty) {
      return _query.isEmpty
          ? _emptyState(footer: footer)
          : _searchEmpty(footer: footer);
    }
    if (kind == 'links') {
      final links = items
          .expand(
            (message) => RegExp(r'https?://[^\s<>"]+', caseSensitive: false)
                .allMatches(message['text']?.toString() ?? '')
                .map(
                  (match) => (
                    url: match
                        .group(0)!
                        .replaceFirst(RegExp(r'[),.!?;:]+$'), ''),
                    sender: message['sender']?.toString().trim() ?? '',
                  ),
                ),
          )
          .where((item) => _matches([item.url, item.sender]))
          .toList();
      if (links.isEmpty) {
        return _query.isEmpty
            ? _emptyState(footer: footer)
            : _searchEmpty(footer: footer);
      }
      return ListView.separated(
        key: const ValueKey('chat-shared-links'),
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
        itemCount: links.length + (footer == null ? 0 : 1),
        separatorBuilder: (_, _) => const SizedBox(height: 6),
        itemBuilder: (context, index) {
          if (index == links.length) return footer!;
          final item = links[index];
          return _SharedContentRow(
            key: ValueKey('chat-shared-link-$index'),
            glyph: LucideIcons.link,
            title: item.url,
            subtitle: item.sender.isEmpty ? '' : '@${item.sender}',
            onOpen: () =>
                openAttachment(context, {'kind': 'file', 'url': item.url}),
          );
        },
      );
    }
    final attachments = items
        .expand(
          (message) => objects(message['attachments']).where(
            (item) => _matches([
              item['name'],
              if (kind == 'media') message['text'],
              Uri.tryParse(item['url']?.toString() ?? '')?.host,
            ]),
          ),
        )
        .where((attachment) {
          final attachmentKind = attachment['kind'];
          return switch (kind) {
            'media' => attachmentKind == 'image' || attachmentKind == 'video',
            'audio' => attachmentKind == 'audio',
            _ => attachmentKind == 'file',
          };
        })
        .toList();
    if (attachments.isEmpty) {
      return _query.isEmpty
          ? _emptyState(footer: footer)
          : _searchEmpty(footer: footer);
    }
    if (kind == 'media') {
      return CustomScrollView(
        key: const ValueKey('chat-shared-media-grid'),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(14),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 136,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
                childAspectRatio: 115 / 102,
              ),
              itemCount: attachments.length,
              itemBuilder: (context, index) {
                final item = attachments[index];
                final radius = BorderRadius.circular(12);
                return InkWell(
                  key: ValueKey('chat-shared-media-$index'),
                  borderRadius: radius,
                  onTap: () => openAttachment(context, item),
                  child: ClipRRect(
                    borderRadius: radius,
                    child: item['kind'] == 'image'
                        ? Image.network(
                            item['url']?.toString() ?? '',
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                const ColoredBox(color: socoSoftBlue),
                          )
                        : const ColoredBox(
                            color: socoNavy,
                            child: Align(
                              alignment: Alignment.bottomRight,
                              child: Padding(
                                padding: EdgeInsets.all(6),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.all(
                                      Radius.circular(10),
                                    ),
                                  ),
                                  child: SizedBox(
                                    width: 28,
                                    height: 20,
                                    child: Center(
                                      child: AppIcon(
                                        LucideIcons.play,
                                        size: 12,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
                );
              },
            ),
          ),
          if (footer != null) SliverToBoxAdapter(child: footer),
        ],
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: attachments.length + (footer == null ? 0 : 1),
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        if (index == attachments.length) return footer!;
        final item = attachments[index];
        return _SharedFileRow(
          key: ValueKey(
            'chat-shared-${kind == 'audio' ? 'audio' : 'file'}-$index',
          ),
          title: item['name']?.toString() ?? 'Nội dung',
          sizeBytes: item['sizeBytes'],
          host: Uri.tryParse(item['url']?.toString() ?? '')?.host ?? '',
          onOpen: () => openAttachment(context, item),
        );
      },
    );
  }
}

class _SharedFileRow extends StatelessWidget {
  const _SharedFileRow({
    super.key,
    required this.title,
    required this.sizeBytes,
    required this.host,
    required this.onOpen,
  });

  final String title;
  final Object? sizeBytes;
  final String host;
  final VoidCallback onOpen;

  String? get _formattedSize {
    final bytes = switch (sizeBytes) {
      int value => value,
      num value
          when value.isFinite &&
              value > 0 &&
              value < 9223372036854775808.0 &&
              value % 1 == 0 =>
        value.toInt(),
      String value => int.tryParse(value.trim(), radix: 10),
      _ => null,
    };
    if (bytes == null || bytes <= 0) return null;
    if (bytes < 1000) return '$bytes B';
    const units = ['KB', 'MB', 'GB', 'TB'];
    var value = bytes / 1000;
    var unit = 0;
    while (value >= 1000 && unit < units.length - 1) {
      value /= 1000;
      unit++;
    }
    return '${value.toStringAsFixed(value < 10 ? 1 : 0)} ${units[unit]}';
  }

  @override
  Widget build(BuildContext context) {
    final size = _formattedSize;
    return _SharedContentRow(
      glyph: LucideIcons.fileText,
      title: title,
      subtitle: [?size, if (host.isNotEmpty) host].join(' · '),
      onOpen: onOpen,
    );
  }
}

class _SharedContentRow extends StatelessWidget {
  const _SharedContentRow({
    super.key,
    required this.glyph,
    required this.title,
    required this.subtitle,
    required this.onOpen,
  });

  final IconData glyph;
  final String title;
  final String subtitle;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final radius = BorderRadius.circular(12);
    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 58),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: colors.secondaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: AppIcon(
                    glyph,
                    size: 18,
                    color: colors.onSecondaryContainer,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AppIcon(
                  LucideIcons.externalLink,
                  size: 16,
                  color: colors.primary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
