import 'package:flutter/material.dart';

import 'api.dart';
import 'core/widgets/app_icon.dart';
import 'localization.dart';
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
                      icon: const Icon(Icons.person_add_alt_1_rounded),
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
  late final controller = TabController(length: 3, vsync: this);
  final values = <String, List<Json>>{};
  final loadingKinds = <String>{};
  final retryableFailures = <String, bool>{};

  @override
  void initState() {
    super.initState();
    _load('media');
    controller.addListener(() {
      if (!controller.indexIsChanging) {
        _load(const ['media', 'files', 'links'][controller.index]);
      }
    });
  }

  Future<void> _load(String kind, {bool retry = false}) async {
    if (values.containsKey(kind) ||
        loadingKinds.contains(kind) ||
        (!retry && retryableFailures.containsKey(kind))) {
      return;
    }
    setState(() {
      loadingKinds.add(kind);
      retryableFailures.remove(kind);
    });
    try {
      final result = object(
        await widget.api.request(
          'GET',
          '/api/conversations/${widget.conversation['id']}/shared?kind=$kind&limit=48&channelId=${widget.channelId}',
        ),
      );
      if (mounted) setState(() => values[kind] = objects(result['items']));
    } catch (value) {
      final status = value is ApiError ? value.status : null;
      final retryable = status == null || status == 408 || status >= 500;
      if (mounted) setState(() => retryableFailures[kind] = retryable);
    } finally {
      if (mounted) setState(() => loadingKinds.remove(kind));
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
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tr(context, 'chat.shared.title'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    tooltip: tr(context, 'chat.shared.close'),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            TabBar(
              controller: controller,
              tabs: [
                Tab(text: tr(context, 'chat.shared.media')),
                Tab(text: tr(context, 'chat.shared.files')),
                Tab(text: tr(context, 'chat.shared.links')),
              ],
            ),
            Expanded(
              child: TabBarView(
                controller: controller,
                children: [
                  for (final kind in const ['media', 'files', 'links'])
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

  Widget _items(String kind) {
    final items = values[kind];
    if (loadingKinds.contains(kind) && items == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final retryable = retryableFailures[kind];
    if (retryable != null && items == null) {
      return _sharedStatus(
        context,
        icon: Icons.cloud_off_outlined,
        title: tr(context, 'chat.shared.loadFailed'),
        description: tr(
          context,
          retryable ? 'chat.shared.temporary' : 'chat.shared.unavailable',
        ),
        action: retryable
            ? FilledButton(
                onPressed: () => _load(kind, retry: true),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                child: Text(tr(context, 'chat.shared.retry')),
              )
            : null,
      );
    }
    if (items == null || items.isEmpty) {
      return _sharedEmptyStatus(context);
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
          .toList();
      if (links.isEmpty) return _sharedEmptyStatus(context);
      return ListView.separated(
        key: const ValueKey('chat-shared-links'),
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
        itemCount: links.length,
        separatorBuilder: (_, _) => const SizedBox(height: 6),
        itemBuilder: (context, index) {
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
        .expand((message) => objects(message['attachments']))
        .where((attachment) {
          final attachmentKind = attachment['kind'];
          return kind == 'media'
              ? attachmentKind == 'image' || attachmentKind == 'video'
              : attachmentKind == 'file' || attachmentKind == 'audio';
        })
        .toList();
    if (kind == 'media') {
      return GridView.builder(
        key: const ValueKey('chat-shared-media-grid'),
        padding: const EdgeInsets.all(14),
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
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: attachments.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, index) =>
          _sharedFileTile(context, attachments[index], index),
    );
  }
}

Widget _sharedEmptyStatus(BuildContext context) => _sharedStatus(
  context,
  icon: Icons.collections_outlined,
  title: tr(context, 'chat.shared.emptyTitle'),
  description: tr(context, 'chat.shared.emptyBody'),
);

/// Empty and error states for one shared-content tab. Short sheets (under
/// 200 px) get a compact layout so the title stays inside the viewport;
/// taller ones keep the action pinned below the scrollable message.
Widget _sharedStatus(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String description,
  Widget? action,
}) => LayoutBuilder(
  builder: (context, constraints) {
    if (constraints.maxHeight < 200) {
      return SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
            if (action != null) ...[const SizedBox(height: 8), action],
          ],
        ),
      );
    }
    final status = Center(
      child: SingleChildScrollView(
        primary: false,
        child: EmptyState(icon: icon, title: title, description: description),
      ),
    );
    if (action == null) return status;
    return Column(
      children: [
        Expanded(child: status),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: action,
        ),
      ],
    );
  },
);

Widget _sharedFileTile(BuildContext context, Json item, int index) {
  final uri = Uri.tryParse(item['url']?.toString() ?? '');
  final host = uri?.scheme == 'https' || uri?.scheme == 'http' ? uri!.host : '';
  final details = [
    ?_sharedFileSize(item['sizeBytes']),
    if (host.isNotEmpty) host,
  ];
  return _SharedContentRow(
    key: ValueKey('chat-shared-file-$index'),
    glyph: LucideIcons.fileText,
    title: item['name']?.toString() ?? tr(context, 'chat.shared.unnamed'),
    subtitle: details.join(' · '),
    onOpen: () => openAttachment(context, item),
  );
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

String? _sharedFileSize(Object? raw) {
  const maxExactBytes = 9007199254740991; // Exact integer on Flutter Web.
  final bytes = switch (raw) {
    num value
        when value.isFinite &&
            value > 0 &&
            value <= maxExactBytes &&
            value % 1 == 0 =>
      value.toInt(),
    String value => int.tryParse(value.trim(), radix: 10),
    _ => null,
  };
  if (bytes == null || bytes <= 0 || bytes > maxExactBytes) return null;
  if (bytes < 1000) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB', 'PB'];
  var value = bytes / 1000;
  var unit = 0;
  while (value >= 1000 && unit < units.length - 1) {
    value /= 1000;
    unit++;
  }
  return '${value.toStringAsFixed(value < 10 ? 1 : 0)} ${units[unit]}';
}
