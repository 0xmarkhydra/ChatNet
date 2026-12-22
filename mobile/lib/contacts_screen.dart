import 'dart:async';

import 'package:flutter/material.dart';
import 'core/theme/soco_dark_theme.dart';
import 'core/widgets/mobile_subtab_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'core/widgets/app_icon.dart';

import 'state/app_providers.dart';
import 'presentation/friend_list_presenter.dart';
import 'presentation/mobile_reverse_scroll_region.dart';
import 'presentation/contact_friend_profile_sheet.dart';
import 'presentation/contact_metadata_editor.dart';
import 'call_translation_settings_screen.dart';
import 'feed_visitor_profile.dart';
import 'features/contacts/presentation/widgets/contact_invitation_load_failure.dart';

import 'api.dart';
import 'localization.dart';
import 'call_history_screen.dart';
import 'call_surface.dart';
import 'presentation/conversation_avatar.dart';
import 'theme.dart';
import 'widgets.dart';

enum _InviteStatus { idle, loading, ready, failed }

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
    this.mobileChromeHidden = false,
    this.onMobileReverseScroll,
    this.connectionSearchRequest = 0,
    this.onSearchScopeChanged,
    this.onSearchRequested,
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
  final bool mobileChromeHidden;
  final VoidCallback? onMobileReverseScroll;
  final int connectionSearchRequest;
  final VoidCallback? onSearchScopeChanged;
  final VoidCallback? onSearchRequested;

  @override
  ConsumerState<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends ConsumerState<ContactsScreen> {
  List<Json> friends = [];
  Map<int, Json> contactMetadata = {};
  List<Json> groups = [];
  List<Json> otherContacts = [];
  String groupError = '';
  bool groupLoading = false;
  FriendListFilter friendFilter = FriendListFilter.all;
  List<Json> requests = [];
  _InviteStatus _inviteStatus = _InviteStatus.idle;
  List<Json> suggestions = [];
  bool loading = true;
  int contactTab = 0;
  String invitationTab = 'incoming';
  int? busyId;
  String error = '';
  bool _refreshing = false;
  bool _checkingPresence = false;
  Timer? _presenceTimer;
  Timer? _presenceDebounce;
  bool _presencePending = false;

  void _queuePresence() {
    if (_presenceTimer == null || _presenceDebounce?.isActive == true) return;
    _presenceDebounce = Timer(const Duration(milliseconds: 350), () {
      if (_refreshing || _checkingPresence) {
        _presencePending = true;
      } else {
        unawaited(_refreshPresence());
      }
    });
  }

  void _flushPresence() {
    if (!mounted || !_presencePending) return;
    _presencePending = false;
    _queuePresence();
  }

  late final AppLifecycleListener _lifecycle;

  void _syncPresence({bool refresh = true}) {
    _presenceTimer?.cancel();
    _presenceTimer = null;
    if (!widget.visible ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _presenceTimer = Timer.periodic(const Duration(minutes: 1), (timer) {
      if (contactTab == 0 && friends.any((f) => f['offlineSince'] != null)) {
        setState(() {});
      }
      if (timer.tick % 3 == 0) unawaited(_refreshPresence());
    });
    if (refresh) unawaited(_refreshPresence());
  }

  Future<void> _refreshPresence() async {
    if (_presenceTimer == null ||
        _checkingPresence ||
        _refreshing ||
        friends.isEmpty) {
      return;
    }
    _checkingPresence = true;
    final current = friends;
    try {
      final latest = await ref.read(contactsRepositoryProvider).friends();
      if (!mounted ||
          _presenceTimer == null ||
          _refreshing ||
          current != friends) {
        return;
      }
      final visible = {
        for (final f in latest)
          if (f.blockedByMe != true && f.blockedByOther != true) f.id: f,
      };
      var changed = false;
      for (final person in friends) {
        final friend =
            person['blockedByMe'] == true || person['blockedByOther'] == true
            ? null
            : visible[person['id']];
        final active = friend?.online == true;
        final since = active ? null : friend?.offlineSince;
        if (person['online'] == active && person['offlineSince'] == since) {
          continue;
        }
        person['online'] = active;
        person['offlineSince'] = since;
        changed = true;
      }
      if (changed) setState(() {});
    } catch (_) {
      // Keep the last snapshot during an outage and retry on reconnect or timer.
    } finally {
      _checkingPresence = false;
      _flushPresence();
    }
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _syncPresence());
    _syncPresence(refresh: false);
    if (widget.newFriendRequest > 0) {
      contactTab = 2;
      invitationTab = 'incoming';
    }
    if (widget.connectionSearchRequest > 0 && widget.query.isNotEmpty)
      contactTab = 4;
    _load();
    if (contactTab == 4 && widget.query.trim().isNotEmpty)
      _scheduleSearch(widget.query);
  }

  @override
  void didUpdateWidget(covariant ContactsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible) _syncPresence();
    if (oldWidget.newFriendRequest != widget.newFriendRequest) {
      // Match the PWA: the header's add-friend action opens invitations.
      setState(() {
        contactTab = 2;
        invitationTab = 'incoming';
      });
    }
    if (oldWidget.connectionSearchRequest != widget.connectionSearchRequest) {
      contactTab = 4;
    }
    if (contactTab == 4 && oldWidget.query != widget.query ||
        oldWidget.connectionSearchRequest != widget.connectionSearchRequest) {
      _scheduleSearch(widget.query);
    }
  }

  void _scheduleSearch(String query) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && contactTab == 4 && widget.query == query) {
        ref.read(contactSearchProvider.notifier).search(query);
      }
    });
  }

  void _selectContactTab(int index) {
    if (contactTab == index) return;
    widget.onSearchScopeChanged?.call();
    setState(() {
      contactTab = index;
      if (index == 2) invitationTab = 'incoming';
    });
  }

  void _selectInvitationTab(String value) {
    if (value == invitationTab) return;
    widget.onSearchScopeChanged?.call();
    setState(() => invitationTab = value);
  }

  bool _matchesPerson(Json person) {
    final query = widget.query.trim().toLowerCase();
    return query.isEmpty ||
        "${person['displayName'] ?? ''} ${person['username'] ?? ''} ${person['nickname'] ?? ''}"
            .toLowerCase()
            .contains(query);
  }

  Future<void> _loadInvitations() async {
    if (_inviteStatus == _InviteStatus.loading) return;
    final api = widget.api;
    final generation = api.generation;
    bool current() =>
        mounted && identical(widget.api, api) && api.generation == generation;

    setState(() => _inviteStatus = _InviteStatus.loading);
    try {
      final result = await api.request('GET', '/api/friends/requests');
      if (!current()) return;
      if (result is! List) throw const FormatException();
      setState(() {
        requests = objects(result);
        _inviteStatus = _InviteStatus.ready;
      });
    } catch (_) {
      if (current()) setState(() => _inviteStatus = _InviteStatus.failed);
    }
  }

  Future<void> _load() async {
    if (_refreshing) return;
    unawaited(_loadInvitations());
    setState(() {
      _refreshing = true;
      loading = true;
      error = '';
    });
    try {
      ref.invalidate(contactsProvider);
      final snapshot = await ref.read(contactsProvider.future);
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
      _flushPresence();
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
    if (busyId != null || _inviteStatus != _InviteStatus.ready) return;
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
    _presenceTimer?.cancel();
    _presenceDebounce?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  Widget _compactContactsHeader(List<String> tabs, int incomingCount) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final navy = dark ? SocoDarkColors.ink : const Color(0xFF0F172A);
    final canvas = dark ? SocoDarkColors.canvas : socoCanvas;
    final panel = dark ? SocoDarkColors.surface : Colors.white;
    final line = dark ? SocoDarkColors.line : const Color(0xFFE2E8F0);
    final muted = dark ? SocoDarkColors.muted : const Color(0xFF64748B);
    final accent = dark ? SocoDarkColors.accentText : socoBlue;
    const selectedPanel = socoBlue;
    final onlineFriends = friends.where((f) => f['online'] == true).toList();
    final primary = contactTab == 0 || contactTab == 2;
    Widget segment(
      String label,
      int index, {
      int count = 0,
      bool alert = false,
    }) {
      final selected = contactTab == index;
      return Expanded(
        child: InkWell(
          key: ValueKey('contacts-tab-$index'),
          borderRadius: BorderRadius.circular(18),
          onTap: () => _selectContactTab(index),
          child: Container(
            height: 30,
            margin: const EdgeInsets.symmetric(vertical: 7, horizontal: 3),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? selectedPanel : panel,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Text(
                  !alert && count > 0 ? '$label ($count)' : label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: selected ? Colors.white : muted,
                  ),
                ),
                if (alert && count > 0)
                  Positioned(
                    // Small notification bubble on the label's top-right corner.
                    top: -8,
                    right: -14,
                    child: Container(
                      key: const ValueKey('contacts-invitation-count'),
                      constraints: const BoxConstraints(
                        minWidth: 16,
                        minHeight: 16,
                      ),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4466),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: panel, width: 1.5),
                      ),
                      child: Text(
                        count > 99 ? '99+' : '$count',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 9.5,
                          height: 1.1,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    final collapsed = contactTab == 0 && widget.mobileChromeHidden;
    Widget slidingControls(List<Widget> children) => ClipRect(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: collapsed ? 0.0 : 1.0),
        builder: (context, value, child) => Align(
          alignment: Alignment.bottomCenter,
          heightFactor: value,
          child: child,
        ),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 540),
        curve: Curves.easeInOutCubic,
        child: IgnorePointer(
          ignoring: collapsed,
          child: ExcludeSemantics(
            excluding: collapsed,
            child: Column(mainAxisSize: MainAxisSize.min, children: children),
          ),
        ),
      ),
    );

    return ColoredBox(
      key: const ValueKey('contacts-compact-header'),
      color: canvas,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            slidingControls([
              SizedBox(
                height: 44,
                child: Row(
                  children: [
                    if (!primary)
                      IconButton(
                        tooltip: tr(context, 'ui.back'),
                        onPressed: () => _selectContactTab(0),
                        icon: const Icon(Icons.arrow_back_rounded),
                        color: navy,
                      ),
                    Expanded(
                      child: Text(
                        primary
                            ? tr(context, 'nav.contactsTab')
                            : tabs[contactTab],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: navy,
                          letterSpacing: -.4,
                        ),
                      ),
                    ),
                    if (primary)
                      IconButton.outlined(
                        style: IconButton.styleFrom(
                          backgroundColor: panel,
                          side: BorderSide(color: line),
                        ),
                        constraints: const BoxConstraints.tightFor(
                          width: 44,
                          height: 44,
                        ),
                        tooltip: tr(context, 'contacts.scanQr'),
                        onPressed: widget.onScanQr,
                        icon: AppIcon(
                          LucideIcons.qrCode,
                          size: 18,
                          color: navy,
                        ),
                      ),
                    PopupMenuButton<int>(
                      tooltip: tr(context, 'ui.add'),
                      offset: const Offset(0, 46),
                      color: panel,
                      surfaceTintColor: Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      onSelected: _selectContactTab,
                      itemBuilder: (_) => [
                        for (final index in const [1, 3, 4, 5])
                          PopupMenuItem<int>(
                            value: index,
                            child: Text(tabs[index]),
                          ),
                      ],
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: panel,
                          shape: BoxShape.circle,
                          border: Border.all(color: line),
                        ),
                        child: const AppIcon(
                          LucideIcons.compass,
                          size: 20,
                          color: socoBlue,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: tr(context, 'contacts.addFriend'),
                      child: Semantics(
                        button: true,
                        child: Material(
                          color: socoBlue,
                          shape: const CircleBorder(),
                          child: InkWell(
                            key: const ValueKey('contacts-add-friend'),
                            customBorder: const CircleBorder(),
                            onTap: widget.onAddFriend,
                            child: const SizedBox.square(
                              dimension: 44,
                              child: AppIcon(
                                Icons.person_add_alt_1_rounded,
                                size: 19,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (primary) ...[
                const SizedBox(height: 8),
                InkWell(
                  key: const ValueKey('contacts-search-open'),
                  borderRadius: BorderRadius.circular(22),
                  onTap: widget.onSearchRequested,
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: panel,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: line),
                    ),
                    child: Row(
                      children: [
                        SocoIcon(SocoIconType.search, size: 19),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            tr(context, 'contacts.searchFriends'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14, color: muted),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (contactTab == 0 && onlineFriends.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Đang hoạt động (${onlineFriends.length})',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: navy,
                          ),
                        ),
                      ),
                      InkWell(
                        key: const ValueKey('contacts-online-all'),
                        onTap: () => setState(
                          () => friendFilter = FriendListFilter.online,
                        ),
                        child: Text(
                          tr(context, 'ui.viewAll'),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 56 + MediaQuery.textScalerOf(context).scale(14),
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 14),
                          child: SizedBox(
                            width: 52,
                            child: Column(
                              children: [
                                Container(
                                  width: 46,
                                  height: 46,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: socoBlue,
                                      width: 1.4,
                                    ),
                                  ),
                                  child: const AppIcon(
                                    LucideIcons.plus,
                                    color: socoBlue,
                                  ),
                                ),
                                SizedBox(height: 3),
                                Text(
                                  tr(context, 'contacts.addStory'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    height: 1.2,
                                    fontWeight: FontWeight.w700,
                                    color: accent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        for (final f in onlineFriends)
                          Padding(
                            padding: const EdgeInsets.only(right: 14),
                            child: InkWell(
                              onTap: () => _message(f),
                              child: SizedBox(
                                width: 52,
                                child: Column(
                                  children: [
                                    UserAvatar(
                                      name: f['displayName']?.toString() ?? '',
                                      username: f['username']?.toString(),
                                      imageUrl: f['avatarUrl']?.toString(),
                                      circular: true,
                                      size: 46,
                                      fetchProfileImage: false,
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      (f['displayName']?.toString() ?? '')
                                          .split(' ')
                                          .last,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        height: 1.2,
                                        color: dark
                                            ? SocoDarkColors.muted
                                            : const Color(0xFF475569),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 8),
              ],
            ]),
            if (primary)
              Row(
                children: [
                  segment('Bạn bè', 0, count: friends.length),
                  segment('Lời mời', 2, count: incomingCount, alert: true),
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(presenceEventsProvider, (_, next) {
      if (next.hasValue) _queuePresence();
    });
    ref.listen(realtimeEventProvider, (_, next) {
      if (next.asData?.value['type'] == 'reconnect') _queuePresence();
    });
    final tabs = [
      'Bạn bè',
      'Nhóm chat',
      'Lời mời',
      'Cuộc gọi',
      'Khám phá',
      'Dịch AI',
    ];
    final compact = MediaQuery.sizeOf(context).width <= 760;
    final incomingCount = requests
        .where((request) => request['direction'] == 'incoming')
        .length;
    const selectedColor = Color(0xFF245DEB);
    const selectedBackground = Color(0xFFE9EFFF);
    return Material(
      color: contactTab == 2
          ? _inviteTone(socoCanvas, SocoDarkColors.canvas)
          : socoCanvas,
      child: Column(
        children: [
          if (compact)
            _compactContactsHeader(tabs, incomingCount)
          else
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
                              onTap: () => _selectContactTab(index),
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
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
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
            child: GestureDetector(
              onHorizontalDragEnd: compact
                  ? (details) => MobileSubtabBar.selectAdjacent(
                      index: contactTab,
                      count: tabs.length,
                      velocity: details.primaryVelocity ?? 0,
                      onSelected: _selectContactTab,
                    )
                  : null,
              child: switch (contactTab) {
                3 => CallHistoryScreen(
                  api: widget.api,
                  query: widget.query,
                  onOpenConversation: widget.onOpenConversation,
                  onOpenContacts: () => _selectContactTab(0),
                  onSearchScopeChanged: widget.onSearchScopeChanged,
                ),
                5 => CallTranslationSettingsScreen(
                  api: widget.api,
                  onBack: () => _selectContactTab(3),
                ),
                2 => _buildInvites(),
                1 => _buildGroups(),
                4 => _buildDiscover(),
                _ => _buildFriends(context),
              },
            ),
          ),
        ],
      ),
    );
  }

  bool get _invitesOled => Theme.of(context).brightness == Brightness.dark;

  Color _inviteTone(Color light, Color oled) => _invitesOled ? oled : light;

  Widget _buildInvites() {
    final incoming = requests
        .where(
          (item) => item['direction'] == 'incoming' && _matchesPerson(item),
        )
        .toList();
    final outgoing = requests
        .where(
          (item) => item['direction'] == 'outgoing' && _matchesPerson(item),
        )
        .toList();
    return RefreshIndicator(
      onRefresh: _loadInvitations,
      child: ListView(
        key: const ValueKey('friend-invitation-screen'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 32),
        children: [
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: _inviteTone(
                      const Color(0xFFF1F4FB),
                      SocoDarkColors.surfaceSoft,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      for (final entry in [
                        ('incoming', 'Đến', incoming.length),
                        ('sent', 'Đã gửi', outgoing.length),
                        ('qr', 'Mã QR', 0),
                      ])
                        Expanded(
                          child: InkWell(
                            key: ValueKey('invitation-${entry.$1}'),
                            onTap: () => _selectInvitationTab(entry.$1),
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
                                    ? _inviteTone(
                                        Colors.white,
                                        SocoDarkColors.surface,
                                      )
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
                                entry.$3 > 0
                                    ? '${entry.$2} (${entry.$3})'
                                    : entry.$2,
                                maxLines: 1,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: invitationTab == entry.$1
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: invitationTab == entry.$1
                                      ? _inviteTone(
                                          socoBlue,
                                          SocoDarkColors.accentText,
                                        )
                                      : _inviteTone(
                                          socoMuted,
                                          SocoDarkColors.muted,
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
            ],
          ),
          if (invitationTab == 'qr')
            _connectionQrPanel()
          else if (_inviteStatus == _InviteStatus.failed)
            ContactInvitationLoadFailure(onRetry: _loadInvitations)
          else if (_inviteStatus != _InviteStatus.ready)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(
                child: CircularProgressIndicator(
                  key: ValueKey('invitations-loading'),
                ),
              ),
            )
          else
            _inviteList(
              hint: invitationTab == 'incoming'
                  ? 'Lời mời sẽ không tự động được chấp nhận'
                  : 'Những lời mời đang chờ người nhận phản hồi',
              emptyIcon: invitationTab == 'incoming'
                  ? LucideIcons.mail
                  : LucideIcons.hourglass,
              emptyText: invitationTab == 'incoming'
                  ? 'Chưa có lời mời kết bạn đến.'
                  : 'Bạn chưa có lời mời đang chờ.',
              rows: [
                for (final person
                    in invitationTab == 'incoming' ? incoming : outgoing)
                  _PersonRow(
                    person: person,
                    fetchProfileImage: !widget.api.isDemo,
                    busy: busyId == person['id'],
                    label: invitationTab == 'incoming'
                        ? 'Chấp nhận'
                        : 'Hủy lời mời',
                    onTap: () => _act(person),
                    secondaryLabel: invitationTab == 'incoming'
                        ? 'Từ chối'
                        : null,
                    onSecondary: invitationTab == 'incoming'
                        ? () => _act(person, decline: true)
                        : null,
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _inviteList({
    required String hint,
    required IconData emptyIcon,
    required String emptyText,
    required List<Widget> rows,
  }) => Container(
    key: const ValueKey('contacts-invitation-panel'),
    margin: const EdgeInsets.fromLTRB(2, 6, 2, 0),
    padding: const EdgeInsets.symmetric(vertical: 8),
    decoration: BoxDecoration(
      color: _inviteTone(Colors.white, SocoDarkColors.surface),
      border: Border.all(color: _inviteTone(socoLine, SocoDarkColors.line)),
      borderRadius: BorderRadius.circular(19),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: Text(
            hint,
            style: TextStyle(
              color: _inviteTone(socoMuted, SocoDarkColors.muted),
              fontSize: 12,
            ),
          ),
        ),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 36),
            child: Center(
              child: Column(
                children: [
                  AppIcon(emptyIcon, size: 44, color: const Color(0xFFB8C2D6)),
                  const SizedBox(height: 10),
                  Text(
                    emptyText,
                    style: TextStyle(
                      color: _inviteTone(socoMuted, SocoDarkColors.muted),
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          ...rows,
      ],
    ),
  );

  Widget _connectionQrPanel() {
    final mutedInk = _inviteTone(socoMuted, SocoDarkColors.muted);
    final accent = _inviteTone(socoBlue, SocoDarkColors.accentText);
    final username = widget.api.user['username']?.toString() ?? '';
    final url = username.isEmpty
        ? ''
        : '${Api.siteUrl}/?connect=${Uri.encodeQueryComponent(username)}';
    return _section(
      'Mã QR của tôi',
      [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Text(
            'Chia sẻ mã QR cá nhân để bạn bè dễ dàng kết nối.',
            style: TextStyle(fontSize: 12, color: mutedInk),
          ),
        ),
        Center(
          child: Container(
            key: const ValueKey('contacts-own-qr-mat'),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _inviteTone(
                const Color(0xFFF7F9FC),
                url.isEmpty ? SocoDarkColors.surfaceSoft : Colors.white,
              ),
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
        Padding(
          padding: const EdgeInsets.all(8),
          child: Center(
            child: Text(
              'Mã QR kết bạn của bạn',
              style: TextStyle(fontSize: 11, color: mutedInk),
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
                  key: const ValueKey('invitations-scan-qr'),
                  onPressed: widget.onScanQr,
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 17),
                  label: Text(
                    tr(context, 'contacts.scanQr'),
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Row(
            children: [
              AppIcon(Icons.shield_outlined, color: accent, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'An toàn khi kết nối: bạn quyết định ai có thể gửi yêu cầu.',
                  style: TextStyle(fontSize: 11, color: mutedInk),
                ),
              ),
            ],
          ),
        ),
      ],
      surfaceKey: const ValueKey('contacts-own-qr-section'),
      oled: _invitesOled,
    );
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
          _section(
            widget.query.trim().isEmpty
                ? 'Người quen có thể bạn biết'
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
          Padding(
            key: const ValueKey('contacts-discovery-stats'),
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
            child: Row(
              children: [
                _contactStat(
                  count: '${friends.length}',
                  label: 'Bạn bè',
                  icon: Icons.people_outline_rounded,
                  onTap: () => _selectContactTab(0),
                ),
                _contactStat(
                  count:
                      '${requests.where((r) => r['direction'] == 'incoming').length}',
                  label: 'Lời mời đến',
                  icon: Icons.person_add_alt_1_outlined,
                  onTap: () => _selectContactTab(2),
                ),
                _contactStat(
                  count: '${filtered.length}',
                  label: 'Gợi ý kết nối hiện có',
                  icon: Icons.auto_awesome_outlined,
                  onTap: () => _selectContactTab(0),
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
              onTap: () => _selectContactTab(2),
            ),
          ]),
          _section('Kết nối thêm bạn bè', [
            ListTile(
              dense: true,
              leading: const AppIcon(LucideIcons.compass, color: socoBlue),
              title: const Text('Khám phá'),
              subtitle: const Text('Tìm bạn bè trong danh bạ'),
              trailing: const Icon(Icons.arrow_forward_rounded, size: 17),
              onTap: () => _selectContactTab(0),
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
              onTap: () => _selectContactTab(2),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _buildFriends(BuildContext context) {
    final filtered = filterFriends(
      friends,
      query: widget.query,
      filter: friendFilter,
    );

    if (MediaQuery.sizeOf(context).width <= 760) {
      return MobileReverseScrollRegion(
        onReverseScroll: widget.onMobileReverseScroll,
        child: _buildCompactFriends(filtered),
      );
    }
    return ColoredBox(
      color: socoCanvas,
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          key: const ValueKey('contacts-friends-scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 32),
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: const ValueKey('friends-add-button'),
                onPressed: () => _selectContactTab(2),
                style: FilledButton.styleFrom(
                  backgroundColor: socoBlue,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(44, 44),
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
                icon: const AppIcon(LucideIcons.userPlus, size: 14),
                label: const Text(
                  'Kết bạn mới',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
                ),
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
                                'Tất cả bạn bè',
                                style: const TextStyle(
                                  fontSize: 18,
                                  height: 1.35,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF182947),
                                ),
                              ),
                            ],
                          ),
                        ),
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
                            width: 44,
                            height: 44,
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
                    ),
                  ),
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
                            onPressed: () {
                              if (friendFilter == entry.$1) return;
                              widget.onSearchScopeChanged?.call();
                              setState(() => friendFilter = entry.$1);
                            },
                            style: TextButton.styleFrom(
                              foregroundColor: friendFilter == entry.$1
                                  ? const Color(0xFF2465EB)
                                  : const Color(0xFF64789C),
                              minimumSize: const Size(44, 44),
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
                  if (error.isNotEmpty)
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
                  if (filtered.isEmpty && error.isEmpty)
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
                  else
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
                                        friendPresenceLabel(
                                          person,
                                          DateTime.now(),
                                          (key) => tr(context, key),
                                        ),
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

  String _friendName(Json person) =>
      (person['nickname']?.toString().isNotEmpty == true
          ? person['nickname'].toString()
          : person['displayName']?.toString()) ??
      person['username']?.toString() ??
      '';

  Widget _buildCompactFriends(List<Json> filtered) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final canvas = dark ? SocoDarkColors.canvas : socoCanvas;
    final panel = dark ? SocoDarkColors.surface : Colors.white;
    final line = dark ? SocoDarkColors.line : socoLine;
    final ink = dark ? SocoDarkColors.ink : const Color(0xFF0F172A);
    final actionInk = dark ? SocoDarkColors.ink : socoNavy;
    final actionAccent = dark ? SocoDarkColors.accentText : socoBlue;
    final actionSoft = dark ? SocoDarkColors.surfaceSoft : socoSoftBlue;
    final online = dark ? SocoDarkColors.emeraldText : const Color(0xFF16A34A);
    final offline = dark ? SocoDarkColors.muted : const Color(0xFF94A3B8);
    Widget action(
      Key key,
      IconData icon,
      bool soft,
      VoidCallback onTap,
      String label,
    ) => Tooltip(
      message: label,
      child: Semantics(
        button: true,
        child: SizedBox.square(
          dimension: 44,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: key,
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Center(
                child: Ink(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: soft ? actionSoft : panel,
                    border: soft ? null : Border.all(color: line),
                  ),
                  child: AppIcon(
                    icon,
                    size: 18,
                    color: soft ? actionAccent : actionInk,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return ColoredBox(
      key: const ValueKey('contacts-compact-friends-surface'),
      color: canvas,
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          key: const ValueKey('contacts-friends-scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(17.5, 4, 17.5, 110),
          children: [
            if (error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        error,
                        style: TextStyle(
                          color: dark
                              ? SocoDarkColors.reactionLike
                              : const Color(0xFFA23535),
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
            if (friendFilter != FriendListFilter.all)
              Align(
                alignment: Alignment.centerLeft,
                child: ActionChip(
                  label: Text(tr(context, 'contacts.onlineFilterOn')),
                  onPressed: () =>
                      setState(() => friendFilter = FriendListFilter.all),
                ),
              ),
            if (filtered.isEmpty && error.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Center(
                  child: Text(
                    loading
                        ? 'Đang tải danh sách bạn bè...'
                        : friends.isEmpty
                        ? 'Bạn chưa có bạn bè. Nhấn nút thêm bạn để kết nối.'
                        : 'Không có bạn bè phù hợp.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: dark
                          ? SocoDarkColors.muted
                          : const Color(0xFF8795AD),
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            for (final person in filtered)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: InkWell(
                  key: ValueKey('friend-row-${person['id']}'),
                  onTap: () => _showFriendProfile(person),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 7, 4, 7),
                    decoration: BoxDecoration(
                      color: panel,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: line),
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
                          fetchProfileImage: !widget.api.isDemo,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (person['nickname']?.toString().isNotEmpty ==
                                            true
                                        ? person['nickname'].toString()
                                        : person['displayName']?.toString()) ??
                                    person['username']?.toString() ??
                                    '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  color: ink,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                person['blockedByOther'] == true
                                    ? 'Bạn đã bị chặn'
                                    : person['blockedByMe'] == true
                                    ? 'Đã chặn'
                                    : friendPresenceLabel(
                                        person,
                                        DateTime.now(),
                                        (key) => tr(context, key),
                                      ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: person['online'] == true
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: person['online'] == true
                                      ? online
                                      : offline,
                                ),
                              ),
                            ],
                          ),
                        ),
                        action(
                          ValueKey('friend-chat-${person['id']}'),
                          LucideIcons.messageCircle,
                          true,
                          () => _message(person),
                          tr(
                            context,
                            'contacts.messageFriend',
                          ).replaceAll('{name}', _friendName(person)),
                        ),
                        action(
                          ValueKey('friend-call-${person['id']}'),
                          Icons.call_outlined,
                          false,
                          () => _show('Tính năng đang phát triển.'),
                          tr(
                            context,
                            'contacts.callFriend',
                          ).replaceAll('{name}', _friendName(person)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildGroups() {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final colors = theme.colorScheme;
    final query = widget.query.trim().toLowerCase();
    bool matches(Json room) =>
        query.isEmpty ||
        (room['name']?.toString() ?? '').toLowerCase().contains(query);
    final matchingGroups = groups.where(matches).toList();
    final matchingContacts = otherContacts.where(matches).toList();

    Widget row(Json room, {required bool group}) => ListTile(
      key: ValueKey("contacts-group-directory-row-${room['id']}"),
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
        style: TextStyle(color: dark ? colors.onSurfaceVariant : socoMuted),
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
                  width: 44,
                  height: 44,
                ),
                padding: EdgeInsets.zero,
                style: IconButton.styleFrom(
                  backgroundColor: dark
                      ? colors.surfaceContainer
                      : const Color(0xFFEDF3FF),
                  foregroundColor: dark ? colors.secondary : socoBlue,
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
                  video ? LucideIcons.video : LucideIcons.phone,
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
          if (groupLoading)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (groupError.isNotEmpty) ...[
            Text(
              groupError,
              style: TextStyle(
                color: dark ? colors.error : const Color(0xFFBE123C),
              ),
            ),
            TextButton.icon(
              onPressed: _loadGroups,
              icon: const Icon(Icons.refresh_rounded),
              label: Text(tr(context, 'ui.retry')),
            ),
          ],
          const SizedBox(height: 12),
          if (matchingGroups.isNotEmpty)
            _section(
              'Nhóm của bạn · ${matchingGroups.length}',
              [for (final room in matchingGroups) row(room, group: true)],
              oled: dark,
              surfaceKey: const ValueKey('contacts-group-directory-panel'),
            ),
          if (matchingContacts.isNotEmpty)
            _section('Liên hệ khác · ${matchingContacts.length}', [
              for (final room in matchingContacts) row(room, group: false),
            ], oled: dark),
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

  Widget _section(
    String title,
    List<Widget> children, {
    Key? surfaceKey,
    bool oled = false,
  }) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980),
        child: Container(
          key: surfaceKey,
          margin: const EdgeInsets.fromLTRB(11, 0, 11, 14),
          decoration: BoxDecoration(
            color: oled ? SocoDarkColors.surface : Colors.white,
            border: Border.all(color: oled ? SocoDarkColors.line : socoLine),
            borderRadius: BorderRadius.circular(19),
            boxShadow: oled
                ? null
                : const [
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
                  style: TextStyle(
                    color: oled ? SocoDarkColors.ink : const Color(0xFF1A2948),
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
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return InkWell(
      onTap: onProfile,
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: dark
                  ? theme.colorScheme.outlineVariant
                  : const Color(0xFFEDF0F2),
            ),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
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
                        style: TextStyle(
                          color: dark ? theme.colorScheme.onSurface : socoNavy,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '@${person['username']} · ${busy
                            ? 'Đang xử lý...'
                            : label == 'Chấp nhận'
                            ? 'Muốn kết bạn với bạn'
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
                if (secondaryLabel == null)
                  TextButton(
                    style: _contactActionStyle(
                      secondary: label == 'Hủy lời mời',
                    ),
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
                                const AppIcon(
                                  Icons.chevron_right_rounded,
                                  size: 19,
                                ),
                              ],
                            ],
                          ),
                  ),
              ],
            ),
            if (secondaryLabel != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(52, 4, 0, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        style: _contactActionStyle(secondary: true),
                        onPressed: busy ? null : onSecondary,
                        child: Text(secondaryLabel!),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextButton(
                        style: _contactActionStyle(),
                        onPressed: busy ? null : onTap,
                        child: busy
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(label, style: const TextStyle(fontSize: 12)),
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
}

ButtonStyle _contactActionStyle({bool secondary = false}) =>
    TextButton.styleFrom(
      backgroundColor: secondary
          ? const Color(0xFFF2F4F8)
          : const Color(0xFFEDF3FF),
      foregroundColor: secondary ? socoMuted : socoBlue,
      minimumSize: const Size(44, 44),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
    );
