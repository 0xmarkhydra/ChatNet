import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'state/app_providers.dart';
import 'presentation/friend_list_presenter.dart';
import 'presentation/contact_friend_profile_sheet.dart';
import 'presentation/contact_metadata_editor.dart';
import 'call_translation_settings_screen.dart';
import 'features/interpretation/presentation/interpretation_screen.dart';
import 'localization.dart';
import 'feed_visitor_profile.dart';

import 'api.dart';
import 'call_history_screen.dart';
import 'call_surface.dart';
import 'presentation/conversation_avatar.dart';
import 'theme.dart';
import 'widgets.dart';

class ContactsScreen extends ConsumerStatefulWidget {
  const ContactsScreen({
    super.key,
    required this.api,
    required this.query,
    required this.onOpenConversation,
    required this.onAddFriend,
    required this.onCreateGroup,
    required this.onScanQr,
    this.onShowQr,
    this.onOpenSettings,
    this.newFriendRequest = 0,
    this.visible = true,
  });

  final Api api;
  final String query;
  final ValueChanged<Json> onOpenConversation;
  final VoidCallback onAddFriend;
  final VoidCallback onCreateGroup;
  final VoidCallback onScanQr;
  final VoidCallback? onShowQr;
  final VoidCallback? onOpenSettings;
  final int newFriendRequest;
  final bool visible;

  @override
  ConsumerState<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends ConsumerState<ContactsScreen> {
  final friendSearchController = TextEditingController();
  final groupSearchController = TextEditingController();
  List<Json> friends = [];
  Map<int, Json> contactMetadata = {};
  List<Json> groups = [];
  List<Json> otherContacts = [];
  String groupError = '';
  bool groupLoading = false;
  FriendListFilter friendFilter = FriendListFilter.all;
  List<Json> requests = [];
  List<Json> suggestions = [];
  bool loading = true;
  int contactTab = 0;
  String invitationTab = 'incoming';
  int? busyId;
  String error = '';
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    if (widget.newFriendRequest > 0) {
      contactTab = 2;
      invitationTab = 'incoming';
    }
    _load();
    if (widget.query.trim().isNotEmpty) {
      friendSearchController.text = widget.query;
      _scheduleSearch(widget.query);
    }
  }

  @override
  void didUpdateWidget(covariant ContactsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.newFriendRequest != widget.newFriendRequest) {
      // Match the PWA: the header's add-friend action opens invitations.
      setState(() {
        contactTab = 2;
        invitationTab = 'incoming';
      });
    }
    if (oldWidget.query != widget.query) {
      friendSearchController.text = widget.query;
      _scheduleSearch(widget.query);
      if (widget.query.trim().isNotEmpty) {
        setState(() => contactTab = 0);
      }
    }
  }

  void _scheduleSearch(String query) {
    // Provider state cannot be modified synchronously in didUpdateWidget.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && friendSearchController.text == query) {
        ref.read(contactSearchProvider.notifier).search(query);
      }
    });
  }

  Future<void> _load() async {
    if (_refreshing) return;
    setState(() {
      _refreshing = true;
      loading = true;
      error = '';
    });
    try {
      ref.invalidate(contactsProvider);
      final snapshot = await ref.read(contactsProvider.future);
      final invitations = objects(
        await widget.api.request('GET', '/api/friends/requests'),
      );
      List<Json> personalContacts = [];
      try {
        personalContacts = objects(
          await widget.api.request('GET', '/api/contacts'),
        );
      } catch (_) {
        // The directory remains usable if contact metadata is unavailable.
      }
      if (!mounted) return;
      setState(() {
        contactMetadata = {
          for (final record in personalContacts)
            if (record['id'] is num) (record['id'] as num).toInt(): record,
        };
        friends = snapshot.friends.map((friend) {
          final item = friend.toJson();
          final id = (item['id'] as num?)?.toInt();
          final meta = id == null ? null : contactMetadata[id];
          return <String, dynamic>{
            ...item,
            if (meta != null) ...{
              'nickname': meta['nickname'] ?? '',
              'favorite': meta['favorite'] == true,
            },
          };
        }).toList();
        requests = invitations;
        suggestions = snapshot.suggestions
            .map((person) => person.toJson())
            .toList();
        loading = false;
        error = '';
      });
      await _loadGroups();
    } catch (value) {
      if (mounted) {
        setState(() {
          loading = false;
          error = value.toString();
        });
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _loadGroups() async {
    if (groupLoading) return;
    if (mounted) {
      setState(() {
        groupLoading = true;
        groupError = '';
      });
    }
    try {
      final data = await Future.wait([
        widget.api.request('GET', '/api/conversations?type=group&limit=100'),
        widget.api.request('GET', '/api/conversations?limit=100'),
      ]);
      if (!mounted) return;
      final currentGroups = objects(data[0]);
      final conversations = objects(data[1]);
      final friendsById = friends.map((friend) => friend['id']).toSet();
      final friendsByUsername = friends
          .map((friend) => (friend['username']?.toString() ?? '').toLowerCase())
          .toSet();
      setState(() {
        groups = currentGroups
            .where((room) => room['type'] == 'group')
            .toList();
        otherContacts = conversations
            .where(
              (room) =>
                  room['type'] == 'direct' &&
                  !friendsById.contains(room['otherUserId']) &&
                  !friendsByUsername.contains(
                    (room['otherUsername']?.toString() ?? '').toLowerCase(),
                  ),
            )
            .toList();
        groupLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        groupLoading = false;
        groupError = 'Không tải được danh sách nhóm: $error';
      });
    }
  }

  String _relationship(int id) {
    if (friends.any((item) => item['id'] == id)) return 'accepted';
    final request = requests.where((item) => item['id'] == id);
    if (request.isEmpty) return 'none';
    return request.first['direction'] == 'incoming' ? 'incoming' : 'outgoing';
  }

  Future<void> _act(Json person, {bool decline = false}) async {
    final id = (person['id'] as num).toInt();
    final relationship = _relationship(id);
    setState(() => busyId = id);
    try {
      if (decline || relationship == 'outgoing') {
        await widget.api.request(
          'DELETE',
          '/api/friends/$id?direction=$relationship',
        );
      } else if (relationship == 'incoming') {
        await widget.api.request('POST', '/api/friends/$id/accept');
      } else if (relationship == 'none') {
        await widget.api.request('POST', '/api/friends/$id');
      }
      await _load();
    } catch (value) {
      _show(value.toString());
    } finally {
      if (mounted) setState(() => busyId = null);
    }
  }

  Json _metadataFor(Json person) {
    final id = (person['id'] as num?)?.toInt();
    return id == null ? <String, dynamic>{} : (contactMetadata[id] ?? {});
  }

  Future<void> _editMetadata(Json person, String field) async {
    final id = (person['id'] as num?)?.toInt();
    if (id == null) return;
    final previous = _metadataFor(person);
    final next = <String, dynamic>{
      'nickname': previous['nickname']?.toString() ?? '',
      'note': previous['note']?.toString() ?? '',
      'favorite': previous['favorite'] == true,
    };
    if (field == 'favorite') {
      next['favorite'] = !(next['favorite'] == true);
    } else {
      final value = await showContactMetadataEditor(
        context,
        field: field,
        initialValue: next[field]?.toString() ?? '',
      );
      if (value == null) return;
      next[field] = value;
    }
    try {
      final updated = object(
        await widget.api.request('PUT', '/api/contacts/$id', next),
      );
      if (!mounted) return;
      setState(() {
        contactMetadata[id] = {...next, ...updated, 'id': id};
        for (final friend in friends) {
          if (friend['id'] == id) {
            friend['nickname'] = contactMetadata[id]?['nickname'];
            friend['favorite'] = contactMetadata[id]?['favorite'] == true;
          }
        }
      });
      _show('Đã cập nhật thông tin liên hệ.');
    } catch (error) {
      _show('Không cập nhật được thông tin liên hệ: $error');
    }
  }

  Future<bool> _confirmAction({
    required String title,
    required String message,
    required String action,
  }) async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Hủy'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(action, style: const TextStyle(color: Colors.red)),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _removeFriend(Json person) async {
    final id = (person['id'] as num?)?.toInt();
    if (id == null) return;
    if (!await _confirmAction(
      title: 'Hủy kết bạn?',
      message: 'Hủy kết bạn với @${person['username'] ?? ''}?',
      action: 'Hủy kết bạn',
    )) {
      return;
    }
    try {
      await widget.api.request('DELETE', '/api/friends/$id?direction=accepted');
      await _load();
      _show('Đã hủy kết bạn.');
    } catch (error) {
      _show('Không thể hủy kết bạn: $error');
    }
  }

  Future<void> _toggleBlock(Json person) async {
    final id = (person['id'] as num?)?.toInt();
    if (id == null) return;
    final wasBlocked = person['blockedByMe'] == true;
    if (!await _confirmAction(
      title: wasBlocked ? 'Bỏ chặn?' : 'Chặn người dùng?',
      message: wasBlocked
          ? 'Bỏ chặn @${person['username'] ?? ''}?'
          : 'Hai bạn sẽ không thể nhắn tin, gọi điện hoặc kết bạn khi bị chặn.',
      action: wasBlocked ? 'Bỏ chặn' : 'Chặn',
    )) {
      return;
    }
    try {
      await widget.api.request(
        wasBlocked ? 'DELETE' : 'POST',
        '/api/users/$id/block',
      );
      if (!mounted) return;
      setState(() {
        for (final friend in friends) {
          if (friend['id'] == id) {
            friend['blockedByMe'] = !wasBlocked;
            if (!wasBlocked) friend['online'] = false;
          }
        }
      });
      _show(wasBlocked ? 'Đã bỏ chặn.' : 'Đã chặn người dùng.');
    } catch (error) {
      _show('Không thay đổi được trạng thái chặn: $error');
    }
  }

  Future<void> _reportFriend(Json person) async {
    final id = (person['id'] as num?)?.toInt();
    if (id == null) return;
    var reason = 'spam';
    var details = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refresh) => AlertDialog(
          title: const Text('Báo cáo tài khoản'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: reason,
                decoration: const InputDecoration(labelText: 'Lý do'),
                items: const [
                  DropdownMenuItem(value: 'spam', child: Text('Spam')),
                  DropdownMenuItem(
                    value: 'harassment',
                    child: Text('Quấy rối'),
                  ),
                  DropdownMenuItem(
                    value: 'impersonation',
                    child: Text('Giả mạo'),
                  ),
                  DropdownMenuItem(value: 'other', child: Text('Khác')),
                ],
                onChanged: (value) => refresh(() => reason = value ?? 'spam'),
              ),
              TextField(
                onChanged: (value) => details = value,
                maxLength: 1000,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Chi tiết (tùy chọn)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Gửi báo cáo'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    details = details.trim();
    try {
      await widget.api.request('POST', '/api/users/$id/report', {
        'reason': reason,
        'details': details,
      });
      _show('Đã gửi báo cáo.');
    } catch (error) {
      _show('Không gửi được báo cáo: $error');
    }
  }

  Future<void> _showFriendProfile(Json person) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierColor: const Color(0x8F111D38),
      builder: (sheetContext) => ContactFriendProfileSheet(
        person: person,
        metadata: _metadataFor(person),
        api: widget.api,
        onViewProfile: () {
          Navigator.pop(sheetContext);
          Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => FeedVisitorProfile(
                api: widget.api,
                username: person['username']?.toString() ?? '',
                onOpenConversation: widget.onOpenConversation,
              ),
            ),
          );
        },
        onMessage: () {
          Navigator.pop(sheetContext);
          _message(person);
        },
        onUpdateMetadata: (field) async {
          Navigator.pop(sheetContext);
          await _editMetadata(person, field);
        },
        onUnfriend: () async {
          Navigator.pop(sheetContext);
          await _removeFriend(person);
        },
        onBlock: () async {
          Navigator.pop(sheetContext);
          await _toggleBlock(person);
        },
        onReport: () async {
          Navigator.pop(sheetContext);
          await _reportFriend(person);
        },
      ),
    );
  }

  Future<void> _message(Json person) async {
    try {
      final room = object(
        await widget.api.request('POST', '/api/conversations/direct', {
          'username': person['username'],
        }),
      );
      widget.onOpenConversation(room);
    } catch (value) {
      _show(value.toString());
    }
  }

  void _show(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  void dispose() {
    friendSearchController.dispose();
    groupSearchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tabs = [
      'Bạn bè',
      'Nhóm chat',
      'Lời mời',
      'Cuộc gọi',
      'Khám phá',
      'Dịch AI',
      tr(context, 'calls.ambientTab'),
    ];
    final compact = MediaQuery.sizeOf(context).width <= 760;
    final incomingCount = requests
        .where((request) => request['direction'] == 'incoming')
        .length;
    const selectedColor = Color(0xFF245DEB);
    const selectedBackground = Color(0xFFE9EFFF);
    return Material(
      color: socoCanvas,
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: compact
                ? const EdgeInsets.fromLTRB(12, 5, 12, 5)
                : const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            color: Colors.white,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var index = 0; index < tabs.length; index++)
                    Padding(
                      padding: EdgeInsets.only(right: compact ? 5 : 14),
                      child: Semantics(
                        button: true,
                        selected: contactTab == index,
                        child: Material(
                          color: contactTab == index
                              ? selectedBackground
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(14),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            key: ValueKey('contacts-tab-$index'),
                            onTap: () {
                              if (contactTab == index) return;
                              setState(() {
                                friendSearchController.clear();
                                groupSearchController.clear();
                                contactTab = index;
                                if (index == 2) invitationTab = 'incoming';
                              });
                              _scheduleSearch('');
                            },
                            child: Container(
                              constraints: BoxConstraints(
                                minHeight: compact ? 34 : 44,
                              ),
                              alignment: Alignment.center,
                              padding: EdgeInsets.symmetric(
                                horizontal: compact ? 12 : 20,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    tabs[index],
                                    style: TextStyle(
                                      fontSize: compact ? 12 : 14,
                                      fontWeight: contactTab == index
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: contactTab == index
                                          ? selectedColor
                                          : const Color(0xFF64799E),
                                    ),
                                  ),
                                  if (index == 2 && incomingCount > 0) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      key: const ValueKey(
                                        'contacts-invitation-count',
                                      ),
                                      constraints: const BoxConstraints(
                                        minWidth: 21,
                                        minHeight: 21,
                                      ),
                                      alignment: Alignment.center,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFE94164),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        incomingCount > 99
                                            ? '99+'
                                            : '$incomingCount',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: switch (contactTab) {
              3 => CallHistoryScreen(
                api: widget.api,
                query: widget.query,
                onOpenConversation: widget.onOpenConversation,
                onOpenContacts: () => setState(() => contactTab = 0),
              ),
              5 => CallTranslationSettingsScreen(
                api: widget.api,
                onBack: () => setState(() => contactTab = 3),
              ),
              6 => InterpretationScreen(
                api: widget.api,
                visible: widget.visible,
              ),
              2 => _buildInvites(),
              1 => _buildGroups(),
              4 => _buildDiscover(),
              _ => _buildFriends(context),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildInvites() {
    final incoming = requests
        .where((item) => item['direction'] == 'incoming')
        .toList();
    final outgoing = requests
        .where((item) => item['direction'] == 'outgoing')
        .toList();
    if (loading) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        key: const ValueKey('friend-invitation-screen'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 32),
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Quay lại Danh bạ',
                onPressed: () => setState(() => contactTab = 0),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F4FB),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      for (final entry in const [
                        ('incoming', 'Lời mời đến'),
                        ('sent', 'Đã gửi'),
                        ('qr', 'Quét QR'),
                      ])
                        Expanded(
                          child: InkWell(
                            key: ValueKey('invitation-${entry.$1}'),
                            onTap: () =>
                                setState(() => invitationTab = entry.$1),
                            borderRadius: BorderRadius.circular(10),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              curve: Curves.easeOutCubic,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: invitationTab == entry.$1
                                    ? Colors.white
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                                boxShadow: invitationTab == entry.$1
                                    ? const [
                                        BoxShadow(
                                          color: Color(0x160F3370),
                                          blurRadius: 5,
                                          offset: Offset(0, 2),
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Text(
                                entry.$2,
                                maxLines: 1,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: invitationTab == entry.$1
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: invitationTab == entry.$1
                                      ? socoBlue
                                      : socoMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 6, right: 6),
            child: Text(
              '${incoming.length} đến · ${outgoing.length} đã gửi',
              textAlign: TextAlign.end,
              style: const TextStyle(color: socoMuted, fontSize: 11),
            ),
          ),
          if (invitationTab == 'qr')
            _section('Kết nối bằng mã QR', [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                child: Column(
                  children: [
                    Icon(
                      Icons.qr_code_scanner_rounded,
                      size: 65,
                      color: socoBlue,
                    ),
                    SizedBox(height: 10),
                    Text(
                      'Quét mã kết bạn hoặc chia sẻ mã QR của bạn.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: socoMuted),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                child: FilledButton.icon(
                  key: const ValueKey('invitations-scan-qr'),
                  onPressed: widget.onScanQr,
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  label: const Text('Mở trình quét QR'),
                ),
              ),
            ]),
          if (invitationTab == 'incoming') ...[
            _section('Lời mời đến', [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Text(
                  'Lời mời sẽ không tự động được chấp nhận',
                  style: TextStyle(color: socoMuted, fontSize: 12),
                ),
              ),
              if (incoming.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('Chưa có lời mời kết bạn đến.'),
                ),
              for (final person in incoming)
                _PersonRow(
                  person: person,
                  fetchProfileImage: !widget.api.isDemo,
                  busy: busyId == person['id'],
                  label: 'Chấp nhận',
                  onTap: () => _act(person),
                  secondaryLabel: 'Từ chối',
                  onSecondary: () => _act(person, decline: true),
                ),
              ListTile(
                title: Text(
                  'Đã gửi ${outgoing.length} lời mời',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text('Có thể hủy khi chưa được chấp nhận'),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
                onTap: () => setState(() => invitationTab = 'sent'),
              ),
            ]),
          ] else if (invitationTab == 'sent')
            _section('Đã gửi', [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Text(
                  'Những lời mời đang chờ người nhận phản hồi',
                  style: TextStyle(color: socoMuted, fontSize: 12),
                ),
              ),
              if (outgoing.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('Bạn chưa có lời mời đang chờ.'),
                ),
              for (final person in outgoing)
                _PersonRow(
                  person: person,
                  fetchProfileImage: !widget.api.isDemo,
                  busy: busyId == person['id'],
                  label: 'Hủy lời mời',
                  onTap: () => _act(person),
                ),
              ListTile(
                title: const Text('Tìm bạn bè mới'),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
                subtitle: const Text('Quay lại danh sách bạn bè để tìm kiếm'),
                onTap: () => setState(() => contactTab = 0),
              ),
            ]),
          _connectionQrPanel(),
        ],
      ),
    );
  }

  Widget _connectionQrPanel() {
    final username = widget.api.user['username']?.toString() ?? '';
    final url = username.isEmpty
        ? ''
        : '${Api.siteUrl}/?connect=${Uri.encodeQueryComponent(username)}';
    return _section('Kết bạn bằng QR', [
      const Padding(
        padding: EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Text(
          'Chia sẻ mã QR cá nhân để bạn bè dễ dàng kết nối.',
          style: TextStyle(fontSize: 12, color: socoMuted),
        ),
      ),
      Center(
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFF7F9FC),
            borderRadius: BorderRadius.circular(15),
          ),
          child: url.isEmpty
              ? const Text('Chưa có liên kết kết bạn.')
              : QrImageView(
                  key: const ValueKey('contacts-own-qr'),
                  data: url,
                  size: 180,
                  errorCorrectionLevel: QrErrorCorrectLevel.M,
                  backgroundColor: Colors.white,
                ),
        ),
      ),
      const Padding(
        padding: EdgeInsets.all(8),
        child: Center(
          child: Text(
            'Mã QR kết bạn của bạn',
            style: TextStyle(fontSize: 11, color: socoMuted),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('contacts-copy-qr-link'),
                onPressed: url.isEmpty
                    ? null
                    : () async {
                        try {
                          await Clipboard.setData(ClipboardData(text: url));
                          _show('Đã sao chép liên kết kết bạn.');
                        } catch (_) {
                          _show('Không thể sao chép liên kết.');
                        }
                      },
                icon: const Icon(Icons.copy_outlined, size: 16),
                label: const Text(
                  'Sao chép link',
                  style: TextStyle(fontSize: 11),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: widget.onScanQr,
                icon: const Icon(Icons.qr_code_scanner_rounded, size: 17),
                label: const Text('Quét QR', style: TextStyle(fontSize: 11)),
              ),
            ),
          ],
        ),
      ),
      const Padding(
        padding: EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Row(
          children: [
            Icon(Icons.shield_outlined, color: socoBlue, size: 20),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'An toàn khi kết nối: bạn quyết định ai có thể gửi yêu cầu.',
                style: TextStyle(fontSize: 11, color: socoMuted),
              ),
            ),
          ],
        ),
      ),
    ]);
  }

  void _openPersonProfile(Json person) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => FeedVisitorProfile(
        api: widget.api,
        username: person['username']?.toString() ?? '',
        onOpenConversation: widget.onOpenConversation,
      ),
    ),
  );

  Widget _contactStat({
    required String count,
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) => Expanded(
    child: Card(
      color: Colors.white,
      margin: const EdgeInsets.symmetric(horizontal: 3),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 5),
          child: Column(
            children: [
              Icon(icon, color: socoBlue, size: 22),
              const SizedBox(height: 5),
              Text(
                count,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: socoNavy,
                ),
              ),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: const TextStyle(fontSize: 10, color: socoMuted),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _buildDiscover() {
    if (loading) return const Center(child: CircularProgressIndicator());
    final searching = widget.query.trim().isNotEmpty;
    final asyncSearch = ref.watch(contactSearchProvider);
    if (searching && asyncSearch.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (searching && asyncSearch.hasError) {
      return EmptyState(
        icon: Icons.cloud_off_outlined,
        title: 'Không tìm được bạn bè',
        description: asyncSearch.error.toString(),
        action: FilledButton(
          onPressed: () =>
              ref.read(contactSearchProvider.notifier).search(widget.query),
          child: const Text('Thử lại'),
        ),
      );
    }
    final list = searching
        ? (asyncSearch.value ?? const [])
              .map((person) => person.toJson())
              .toList()
        : suggestions;
    final filtered = list.where((person) {
      final id = (person['id'] as num?)?.toInt();
      if (id == null || id == widget.api.user['id']) return false;
      return widget.query.trim().isNotEmpty || _relationship(id) == 'none';
    }).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 6, bottom: 32),
        children: [
          Padding(
            key: const ValueKey('contacts-discovery-stats'),
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
            child: Row(
              children: [
                _contactStat(
                  count: '${friends.length}',
                  label: 'Bạn bè',
                  icon: Icons.people_outline_rounded,
                  onTap: () => setState(() => contactTab = 0),
                ),
                _contactStat(
                  count:
                      '${requests.where((r) => r['direction'] == 'incoming').length}',
                  label: 'Lời mời đến',
                  icon: Icons.person_add_alt_1_outlined,
                  onTap: () => setState(() {
                    contactTab = 2;
                    invitationTab = 'incoming';
                  }),
                ),
                _contactStat(
                  count: '${filtered.length}',
                  label: 'Gợi ý kết nối hiện có',
                  icon: Icons.auto_awesome_outlined,
                  onTap: () => setState(() => contactTab = 0),
                ),
              ],
            ),
          ),
          _section('Lời mời kết bạn', [
            if (requests.where((r) => r['direction'] == 'incoming').isEmpty)
              const Padding(
                padding: EdgeInsets.all(18),
                child: Text(
                  'Bạn chưa có lời mời mới.',
                  style: TextStyle(color: socoMuted),
                ),
              ),
            for (final person
                in requests.where((r) => r['direction'] == 'incoming').take(3))
              _PersonRow(
                person: person,
                onProfile: () => _openPersonProfile(person),
                fetchProfileImage: !widget.api.isDemo,
                label: 'Chấp nhận',
                busy: busyId == person['id'],
                onTap: () => _act(person),
                secondaryLabel: 'Từ chối',
                onSecondary: () => _act(person, decline: true),
              ),
            ListTile(
              key: const ValueKey('discover-open-invitations'),
              title: const Text('Xem tất cả lời mời'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => setState(() {
                contactTab = 2;
                invitationTab = 'incoming';
              }),
            ),
          ]),
          _section(
            widget.query.trim().isEmpty
                ? 'Khám phá bạn bè'
                : 'Kết quả tìm kiếm',
            filtered.isEmpty
                ? [
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text(
                        'Chưa có gợi ý mới phù hợp.',
                        style: TextStyle(color: socoMuted),
                      ),
                    ),
                  ]
                : filtered.take(4).map((person) {
                    final relation = _relationship(
                      (person['id'] as num).toInt(),
                    );
                    return _PersonRow(
                      person: person,
                      fetchProfileImage: !widget.api.isDemo,
                      onProfile: () => _openPersonProfile(person),
                      busy: busyId == person['id'],
                      label: switch (relation) {
                        'accepted' => 'Nhắn tin',
                        'incoming' => 'Chấp nhận',
                        'outgoing' => 'Đã gửi',
                        _ => 'Kết bạn',
                      },
                      onTap: () => relation == 'accepted'
                          ? _message(person)
                          : _act(person),
                    );
                  }).toList(),
          ),
          _section('Kết nối thêm bạn bè', [
            ListTile(
              dense: true,
              leading: const Icon(Icons.explore_outlined, color: socoBlue),
              title: const Text('Khám phá'),
              subtitle: const Text('Tìm bạn bè trong danh bạ'),
              trailing: const Icon(Icons.arrow_forward_rounded, size: 17),
              onTap: () => setState(() => contactTab = 0),
            ),
          ]),
          _connectionQrPanel(),
          _section('Quyền riêng tư', [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                'Bạn kiểm soát ai có thể kết nối với mình.',
                style: TextStyle(color: socoMuted, fontSize: 12),
              ),
            ),
            if (widget.onOpenSettings != null)
              ListTile(
                dense: true,
                key: const ValueKey('discover-privacy-settings'),
                leading: const Icon(Icons.shield_outlined, color: socoBlue),
                title: const Text('Kiểm soát quyền riêng tư'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: widget.onOpenSettings,
              ),
            ListTile(
              dense: true,
              leading: const Icon(
                Icons.person_add_alt_1_outlined,
                color: socoBlue,
              ),
              title: const Text('Quản lý lời mời'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => setState(() {
                contactTab = 2;
                invitationTab = 'incoming';
              }),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _friendSearchResults() {
    final result = ref.watch(contactSearchProvider);
    if (result.isLoading) {
      return const Padding(
        padding: EdgeInsets.all(25),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (result.hasError) {
      return Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            Text('Không tìm được người dùng: ${result.error}'),
            TextButton(
              onPressed: () => _scheduleSearch(friendSearchController.text),
              child: const Text('Thử lại'),
            ),
          ],
        ),
      );
    }
    final entries = (result.value ?? const [])
        .map((person) => person.toJson())
        .where((person) => person['id'] != widget.api.user['id'])
        .toList();
    if (entries.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(22),
        child: Text(
          'Không tìm thấy người dùng phù hợp.',
          style: TextStyle(color: socoMuted),
        ),
      );
    }

    return Material(
      color: Colors.white,
      child: Column(
        children: [
          for (final person in entries)
            ListTile(
              key: ValueKey('contact-search-${person['id']}'),
              dense: true,
              visualDensity: VisualDensity.compact,
              minTileHeight: 52,
              minVerticalPadding: 2,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 0,
              ),
              onTap: () => _openPersonProfile(person),
              leading: UserAvatar(
                name:
                    person['displayName']?.toString() ??
                    person['username']?.toString() ??
                    '',
                username: person['username']?.toString(),
                size: 40,
                online: person['online'] == true,
                fetchProfileImage: !widget.api.isDemo,
              ),
              title: Text(
                person['displayName']?.toString() ??
                    person['username']?.toString() ??
                    '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: Text(
                '@${person['username'] ?? ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: TextButton(
                style: _contactActionStyle(
                  secondary:
                      _relationship((person['id'] as num).toInt()) ==
                      'outgoing',
                ),
                onPressed: busyId == person['id']
                    ? null
                    : () {
                        final relation = _relationship(
                          (person['id'] as num).toInt(),
                        );
                        if (relation == 'accepted') {
                          _message(person);
                        } else {
                          _act(person);
                        }
                      },
                child: Text(switch (_relationship(
                  (person['id'] as num).toInt(),
                )) {
                  'accepted' => 'Nhắn tin',
                  'incoming' => 'Chấp nhận',
                  'outgoing' => 'Hủy lời mời',
                  _ => 'Kết bạn',
                }, style: const TextStyle(fontSize: 12)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFriends(BuildContext context) {
    final searchQuery = friendSearchController.text.trim();
    final searching = searchQuery.isNotEmpty;
    final filtered = filterFriends(friends, filter: friendFilter);

    return ColoredBox(
      color: socoCanvas,
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 32),
          children: [
            Container(
              key: const ValueKey('friends-search-bar'),
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: socoLine),
                borderRadius: BorderRadius.circular(18),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0A1D3364),
                    blurRadius: 22,
                    offset: Offset(0, 5),
                  ),
                ],
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.search_rounded,
                    color: Color(0xFF2463EE),
                    size: 18,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('friends-local-search'),
                      controller: friendSearchController,
                      onChanged: (value) {
                        setState(() {});
                        _scheduleSearch(value);
                      },
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF223858),
                      ),
                      decoration: InputDecoration(
                        hintText: 'Tìm theo tên, số điện thoại hoặc ID Sovo',
                        hintStyle: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF7486A9),
                        ),
                        suffixIconConstraints: const BoxConstraints(
                          minWidth: 30,
                          minHeight: 30,
                        ),
                        suffixIcon: friendSearchController.text.isEmpty
                            ? null
                            : IconButton(
                                key: const ValueKey('friends-clear-search'),
                                tooltip: 'Xóa tìm kiếm bạn bè',
                                icon: const Icon(Icons.close_rounded, size: 16),
                                style: IconButton.styleFrom(
                                  minimumSize: const Size(30, 30),
                                  maximumSize: const Size(30, 30),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  visualDensity: VisualDensity.standard,
                                  padding: EdgeInsets.zero,
                                ),
                                constraints: const BoxConstraints.tightFor(
                                  width: 30,
                                  height: 30,
                                ),
                                padding: EdgeInsets.zero,
                                onPressed: () {
                                  friendSearchController.clear();
                                  setState(() {});
                                  _scheduleSearch('');
                                },
                              ),
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 5),
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  FilledButton.icon(
                    key: const ValueKey('friends-add-button'),
                    onPressed: () {
                      setState(() {
                        friendSearchController.clear();
                        contactTab = 2;
                        invitationTab = 'incoming';
                      });
                      _scheduleSearch('');
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: socoBlue,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 30),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.standard,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 14),
                    label: const Text(
                      'Kết bạn mới',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 9),
            Container(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: const Color(0xFFEDF0F8)),
                borderRadius: BorderRadius.circular(17),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x081D3364),
                    blurRadius: 25,
                    offset: Offset(0, 5),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(9, 1, 9, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                searching
                                    ? 'Kết quả tìm kiếm'
                                    : 'Tất cả bạn bè',
                                style: const TextStyle(
                                  fontSize: 18,
                                  height: 1.35,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF182947),
                                ),
                              ),
                              if (searching)
                                const Text(
                                  'Tìm người dùng theo tên, username hoặc email',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF7384A6),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (searching)
                          TextButton(
                            onPressed: () {
                              friendSearchController.clear();
                              setState(() {});
                              _scheduleSearch('');
                            },
                            child: const Text(
                              'Xóa tìm kiếm',
                              style: TextStyle(fontSize: 12),
                            ),
                          )
                        else ...[
                          Text(
                            '${friends.length} người',
                            style: const TextStyle(
                              color: Color(0xFF7384A6),
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Làm mới danh bạ',
                            onPressed: loading ? null : _load,
                            constraints: const BoxConstraints.tightFor(
                              width: 32,
                              height: 32,
                            ),
                            padding: EdgeInsets.zero,
                            style: IconButton.styleFrom(
                              backgroundColor: const Color(0xFFEDF3FF),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(9),
                              ),
                            ),
                            icon: loading
                                ? const SizedBox.square(
                                    dimension: 17,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(
                                    Icons.refresh_rounded,
                                    color: socoBlue,
                                    size: 17,
                                  ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (searching) _friendSearchResults(),
                  if (!searching)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(7, 2, 7, 6),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final entry in [
                            (FriendListFilter.all, 'A – Z'),
                            (FriendListFilter.online, 'Đang online'),
                            (FriendListFilter.favorites, 'Yêu thích'),
                          ])
                            TextButton(
                              onPressed: () =>
                                  setState(() => friendFilter = entry.$1),
                              style: TextButton.styleFrom(
                                foregroundColor: friendFilter == entry.$1
                                    ? const Color(0xFF2465EB)
                                    : const Color(0xFF64789C),
                                minimumSize: const Size(0, 30),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                visualDensity: VisualDensity.standard,
                                backgroundColor: friendFilter == entry.$1
                                    ? const Color(0xFFEBF0FF)
                                    : Colors.transparent,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 4,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: Text(
                                entry.$2,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: friendFilter == entry.$1
                                      ? FontWeight.w800
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (!searching && error.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.fromLTRB(7, 5, 7, 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF5F5),
                        border: Border.all(color: const Color(0xFFF7C8C8)),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              error,
                              style: const TextStyle(
                                color: Color(0xFFA23535),
                                fontSize: 12,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: loading ? null : _load,
                            child: const Text('Thử lại'),
                          ),
                        ],
                      ),
                    ),
                  if (!searching && filtered.isEmpty && error.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 23,
                        horizontal: 15,
                      ),
                      child: Center(
                        child: Text(
                          loading
                              ? 'Đang tải danh sách bạn bè...'
                              : friends.isEmpty
                              ? 'Bạn chưa có bạn bè. Nhấn Kết bạn mới để kết nối.'
                              : 'Không có bạn bè phù hợp.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFF8795AD),
                            fontSize: 13,
                          ),
                        ),
                      ),
                    )
                  else if (!searching)
                    for (final person in filtered)
                      InkWell(
                        key: ValueKey('friend-row-${person['id']}'),
                        onTap: () => _showFriendProfile(person),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          child: Row(
                            children: [
                              UserAvatar(
                                name:
                                    person['displayName']?.toString() ??
                                    person['username']?.toString() ??
                                    '',
                                username: person['username']?.toString(),
                                size: 42,
                                online: person['online'] == true,
                                fetchProfileImage: !widget.api.isDemo,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      (person['nickname']
                                                      ?.toString()
                                                      .isNotEmpty ==
                                                  true
                                              ? person['nickname'].toString()
                                              : person['displayName']
                                                    ?.toString()) ??
                                          person['username']?.toString() ??
                                          '',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        color: Color(0xFF1B2D4C),
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      [
                                        person['online'] == true
                                            ? 'Đang hoạt động'
                                            : 'Ngoại tuyến',
                                        if (person['favorite'] == true)
                                          'Yêu thích',
                                        if (person['blockedByOther'] == true)
                                          'Bạn đã bị chặn'
                                        else if (person['blockedByMe'] == true)
                                          'Đã chặn',
                                      ].join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF8190AD),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGroups() {
    final query =
        (groupSearchController.text.isNotEmpty
                ? groupSearchController.text
                : widget.query)
            .trim()
            .toLowerCase();
    bool matches(Json room) =>
        query.isEmpty ||
        (room['name']?.toString() ?? '').toLowerCase().contains(query);
    final matchingGroups = groups.where(matches).toList();
    final matchingContacts = otherContacts.where(matches).toList();

    Widget row(Json room, {required bool group}) => ListTile(
      dense: true,
      minTileHeight: 52,
      minVerticalPadding: 2,
      visualDensity: VisualDensity.compact,
      contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      leading: ConversationAvatarView(
        room: room,
        size: 40,
        fetchProfileImage: !widget.api.isDemo,
      ),
      title: Text(
        room['name']?.toString() ?? (group ? 'Nhóm' : 'Liên hệ'),
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        group
            ? '${room['memberCount'] ?? 0} thành viên'
            : room['online'] == true
            ? 'Đang hoạt động'
            : 'Trò chuyện riêng',
        style: const TextStyle(color: socoMuted),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final video in [false, true])
            Padding(
              padding: const EdgeInsets.only(left: 5),
              child: IconButton(
                key: ValueKey(
                  'contact-group-call-${room['id']}-${video ? 'video' : 'audio'}',
                ),
                tooltip: video ? 'Gọi video' : 'Gọi thoại',
                constraints: const BoxConstraints.tightFor(
                  width: 35,
                  height: 35,
                ),
                padding: EdgeInsets.zero,
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xFFEDF3FF),
                  foregroundColor: socoBlue,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
                onPressed:
                    room['blockedByMe'] == true ||
                        room['blockedByOther'] == true
                    ? null
                    : () => showCallSurface(
                        context,
                        api: widget.api,
                        conversation: room,
                        video: video,
                      ),
                icon: Icon(
                  video ? Icons.videocam_outlined : Icons.call_outlined,
                  size: 19,
                ),
              ),
            ),
        ],
      ),
      onTap: () => widget.onOpenConversation(room),
    );

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        key: const ValueKey('contacts-groups-screen'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 28),
        children: [
          TextField(
            key: const ValueKey('contacts-group-search'),
            controller: groupSearchController,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(fontSize: 12),
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 34,
                minHeight: 34,
              ),
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              hintText: 'Tìm nhóm hoặc liên hệ...',
              suffixIcon: groupSearchController.text.isNotEmpty
                  ? IconButton(
                      tooltip: 'Xóa tìm kiếm nhóm',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => setState(groupSearchController.clear),
                    )
                  : null,
            ),
          ),
          if (groupLoading)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (groupError.isNotEmpty) ...[
            Text(groupError, style: const TextStyle(color: Color(0xFFBE123C))),
            TextButton.icon(
              onPressed: _loadGroups,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Thử lại'),
            ),
          ],
          const SizedBox(height: 12),
          if (matchingGroups.isNotEmpty)
            _section('Nhóm của bạn · ${matchingGroups.length}', [
              for (final room in matchingGroups) row(room, group: true),
            ]),
          if (matchingContacts.isNotEmpty)
            _section('Liên hệ khác · ${matchingContacts.length}', [
              for (final room in matchingContacts) row(room, group: false),
            ]),
          if (!groupLoading &&
              groupError.isEmpty &&
              matchingGroups.isEmpty &&
              matchingContacts.isEmpty)
            EmptyState(
              icon: Icons.people_outline_rounded,
              title: query.isEmpty
                  ? 'Chưa có nhóm hoặc liên hệ khác'
                  : 'Không có kết quả phù hợp',
              description: query.isEmpty
                  ? 'Các nhóm chat và liên hệ khác sẽ xuất hiện tại đây.'
                  : 'Thử từ khóa khác.',
            ),
        ],
      ),
    );
  }

  Widget _section(String title, List<Widget> children) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980),
        child: Container(
          margin: const EdgeInsets.fromLTRB(11, 0, 11, 14),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: socoLine),
            borderRadius: BorderRadius.circular(19),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0D243572),
                blurRadius: 24,
                offset: Offset(0, 7),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(17, 15, 17, 11),
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xFF1A2948),
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              ...children.map(
                (child) =>
                    Material(type: MaterialType.transparency, child: child),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.person,
    required this.fetchProfileImage,
    required this.label,
    required this.onTap,
    this.busy = false,
    this.secondaryLabel,
    this.onSecondary,
    this.onProfile,
  });

  final Json person;
  final bool fetchProfileImage;
  final bool busy;
  final String label;
  final VoidCallback onTap;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final VoidCallback? onProfile;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onProfile,
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Color(0xFFEDF0F2))),
        ),
        child: Row(
          children: [
            UserAvatar(
              name:
                  person['displayName']?.toString() ??
                  person['username']?.toString() ??
                  '',
              username: person['username']?.toString(),
              size: 40,
              online: person['online'] == true,
              fetchProfileImage: fetchProfileImage,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    person['displayName']?.toString().isNotEmpty == true
                        ? person['displayName'].toString()
                        : '@${person['username']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: socoNavy,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '@${person['username']} · ${busy
                        ? 'Đang xử lý...'
                        : label == 'Chấp nhận'
                        ? 'Đang chờ phản hồi'
                        : label == 'Hủy lời mời'
                        ? 'Đang chờ chấp nhận'
                        : person['online'] == true
                        ? 'Đang hoạt động'
                        : 'Ngoại tuyến'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            if (secondaryLabel != null)
              TextButton(
                style: _contactActionStyle(secondary: true),
                onPressed: busy ? null : onSecondary,
                child: Text(secondaryLabel!),
              ),
            if (secondaryLabel != null) const SizedBox(width: 5),
            TextButton(
              style: _contactActionStyle(secondary: label == 'Hủy lời mời'),
              onPressed: busy ? null : onTap,
              child: busy
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(label, style: const TextStyle(fontSize: 12)),
                        if (label == 'Nhắn tin') ...[
                          const SizedBox(width: 3),
                          const Icon(Icons.chevron_right_rounded, size: 19),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

ButtonStyle _contactActionStyle({bool secondary = false}) =>
    TextButton.styleFrom(
      backgroundColor: secondary
          ? const Color(0xFFF2F4F8)
          : const Color(0xFFEDF3FF),
      foregroundColor: secondary ? socoMuted : socoBlue,
      minimumSize: const Size(0, 30),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
    );
