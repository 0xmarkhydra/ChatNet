import 'package:soco/core/theme/sovo_colors.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:soco/core/theme/sovo_font.dart';

import 'core/widgets/mobile_page_header.dart';
import 'core/widgets/sky_app_bar.dart';
import 'core/widgets/sky_scene.dart';
import 'core/theme/soco_tokens.dart';
import 'features/contacts/presentation/widgets/friends_sky.dart';
import 'features/contacts/data/live_contacts_repository.dart';
import 'features/contacts/state/entity_store_providers.dart';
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
import 'widgets.dart';
import 'core/theme/sovo_hues.dart';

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
    this.headerSearch,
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
  final Widget? headerSearch;

  @override
  ConsumerState<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends ConsumerState<ContactsScreen> {
  /// Empty once disposed, so async callbacks can use it safely.
  String _t(String key) => mounted ? tr(context, key) : '';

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
    if (widget.connectionSearchRequest > 0 && widget.query.isNotEmpty) {
      contactTab = 4;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
    if (contactTab == 4 && widget.query.trim().isNotEmpty) {
      _scheduleSearch(widget.query);
    }
  }

  @override
  void didUpdateWidget(covariant ContactsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible) _syncPresence();
    if (!oldWidget.visible && widget.visible) {
      final live = ref.read(liveContactsRepositoryProvider);
      if (live.hasSnapshot) unawaited(_refreshLiveContacts(live));
    }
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
      final live = ref.read(liveContactsRepositoryProvider);
      final liveLoaded = await live.sync();
      ContactsSnapshot? snapshot;
      if (!liveLoaded) {
        ref.invalidate(contactsProvider);
        snapshot = await ref.read(contactsProvider.future);
      }
      List<Json> nextSuggestions = [];
      if (liveLoaded) {
        try {
          nextSuggestions = (await ref.read(contactsRepositoryProvider).suggestions())
              .map((person) => person.toJson()).toList();
        } catch (_) {
          // Suggestions are optional.
        }
      } else {
        nextSuggestions = snapshot!.suggestions.map((person) => person.toJson()).toList();
      }
      List<Json> personalContacts = [];
      if (!liveLoaded) {
        try {
          personalContacts = objects(
            await widget.api.request('GET', '/api/contacts'),
          );
        } catch (_) {
          // The directory remains usable if contact metadata is unavailable.
        }
      }
      if (!mounted) return;
      final projection = liveLoaded ? live.project() : null;
      final nextFriends = projection?.friends ?? snapshot!.friends;
      setState(() {
        contactMetadata = projection?.metadata ?? {
          for (final record in personalContacts)
            if (record['id'] is num) (record['id'] as num).toInt(): record,
        };
        friends = nextFriends.map((friend) {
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
        suggestions = nextSuggestions;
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

  void _showLiveContacts(LiveContactsRepository live) {
    if (!mounted || !live.isCurrent) return;
    final projection = live.project();
    setState(() {
      contactMetadata = projection.metadata;
      friends = projection.friends.map((friend) {
        final item = friend.toJson();
        final meta = contactMetadata[friend.id];
        return <String, dynamic>{
          ...item,
          'nickname': meta?['nickname'] ?? '',
          'favorite': meta?['favorite'] == true,
        };
      }).toList();
    });
  }

  Future<void> _refreshLiveContacts(LiveContactsRepository live) async {
    try {
      if (await live.sync()) _showLiveContacts(live);
    } catch (_) {
      // Keep the last authorized snapshot until the next reconnect.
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
        groupError = '${_t('ui.couldNotLoadTheGroups')}: $error';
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
      _show(_t('ui.contactUpdated'));
    } catch (error) {
      _show('${_t('ui.couldNotUpdateTheContact')}: $error');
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
                child: Text(_t('common.cancel')),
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
      title: _t('ui.removeFriend'),
      message: _t(
        'ui.removeFromYourFriends',
      ).replaceFirst('{name}', '${person['username'] ?? ''}'),
      action: _t('friend.unfriend'),
    )) {
      return;
    }
    try {
      await widget.api.request('DELETE', '/api/friends/$id?direction=accepted');
      await _load();
      _show(_t('ui.friendRemoved'));
    } catch (error) {
      _show('${_t('ui.couldNotRemoveTheFriend')}: $error');
    }
  }

  Future<void> _toggleBlock(Json person) async {
    final id = (person['id'] as num?)?.toInt();
    if (id == null) return;
    final wasBlocked = person['blockedByMe'] == true;
    if (!await _confirmAction(
      title: wasBlocked ? _t('ui.unblock') : _t('ui.blockThisUser'),
      message: wasBlocked
          ? _t(
              'ui.unblock2',
            ).replaceFirst('{name}', '${person['username'] ?? ''}')
          : _t('ui.whileBlockedYouCannotMessageCall'),
      action: wasBlocked ? _t('friend.unblock') : _t('friend.block'),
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
        // A block ends the friendship on the server; the old chat stays.
        if (!wasBlocked) {
          friends.removeWhere((friend) => friend['id'] == id);
        } else {
          for (final friend in friends) {
            if (friend['id'] == id) friend['blockedByMe'] = false;
          }
        }
      });
      _show(wasBlocked ? _t('ui.unblocked') : _t('ui.userBlocked'));
    } catch (error) {
      _show('${_t('ui.couldNotChangeTheBlockStatus')}: $error');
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
          title: Text(tr(dialogContext, 'friend.report')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: reason,
                decoration: InputDecoration(
                  labelText: tr(dialogContext, 'friend.reportReason'),
                ),
                items: [
                  for (final value in const [
                    'spam',
                    'harassment',
                    'impersonation',
                    'other',
                  ])
                    DropdownMenuItem(
                      value: value,
                      child: Text(tr(dialogContext, 'friend.reason.$value')),
                    ),
                ],
                onChanged: (value) => refresh(() => reason = value ?? 'spam'),
              ),
              TextField(
                onChanged: (value) => details = value,
                maxLength: 1000,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: tr(dialogContext, 'friend.reportDetails'),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr(dialogContext, 'common.cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tr(dialogContext, 'friend.reportSend')),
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
      if (mounted) _show(tr(context, 'friend.reportSent'));
    } catch (_) {
      if (mounted) _show(tr(context, 'friend.reportFailed'));
    }
  }

  Future<void> _showFriendProfile(Json person) async {
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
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
          onCallHistory: () async {
            Navigator.pop(sheetContext);
            try {
              final room = object(
                await widget.api.request('POST', '/api/conversations/direct', {
                  'username': person['username'],
                }),
              );
              if (!mounted) return;
              await openConversationCallHistory(
                context,
                api: widget.api,
                conversation: {
                  ...room,
                  if (room['name'] == null) 'name': person['displayName'],
                },
              );
            } catch (_) {
              if (mounted) _show(tr(context, 'calls.history.openFailed'));
            }
          },
        ),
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
    final canvas = context.sovo.bg;
    final panel = context.sovo.surface;
    final primary = contactTab == 0 || contactTab == 2;
    final tall = MobilePageHeader.fitsTabScene(context);

    final collapsed = contactTab == 0 && widget.mobileChromeHidden;
    Widget slidingControls(Widget child) => ClipRect(
      clipper: SkySlotClipper(skyTopInset(context)),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: collapsed ? 0.0 : 1.0),
        builder: (context, value, child) => Align(
          alignment: Alignment.bottomCenter,
          heightFactor: value,
          child: Opacity(opacity: value, child: child),
        ),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 540),
        curve: Curves.easeInOutCubic,
        child: IgnorePointer(
          ignoring: collapsed,
          child: ExcludeSemantics(excluding: collapsed, child: child),
        ),
      ),
    );

    final sections = PopupMenuButton<int>(
      tooltip: tr(context, 'ui.add'),
      offset: const Offset(0, 46),
      color: panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      onSelected: _selectContactTab,
      itemBuilder: (_) => [
        for (final index in const [1, 3, 4, 5])
          PopupMenuItem<int>(value: index, child: Text(tabs[index])),
      ],
      child: SizedBox.square(
        dimension: SocoTokens.touch,
        // The bar of the sub-screens has plain icons.
        child: primary
            ? const SkyActionCircle(LucideIcons.layoutGrid)
            : const AppIcon(
                LucideIcons.layoutGrid,
                size: 22,
                color: SkyColors.ink,
              ),
      ),
    );
    if (!primary && widget.headerSearch == null) {
      return SkyAppBar(
        key: const ValueKey('contacts-compact-header'),
        title: tabs[contactTab],
        onBack: () => _selectContactTab(0),
        actions: [
          sections,
          IconButton(
            key: const ValueKey('contacts-add-friend'),
            tooltip: tr(context, 'contacts.addFriend'),
            onPressed: widget.onAddFriend,
            icon: const AppIcon(LucideIcons.userPlus, size: 22),
          ),
        ],
      );
    }
    return ColoredBox(
      key: const ValueKey('contacts-compact-header'),
      color: canvas,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            slidingControls(
              MobilePageHeader(
                scene: primary ? SkyScene.contacts : null,
                sceneHeight: tall ? MobilePageHeader.tabScene : 96,
                body: FriendsSky(
                  friends: friends,
                  showPeople: tall,
                  fetchProfileImage: !widget.api.isDemo,
                  onOpen: _showFriendProfile,
                ),
                expandedSearch: widget.headerSearch,
                title: primary
                    ? tr(context, 'nav.contactsTab')
                    : tabs[contactTab],
                leading: primary
                    ? null
                    : IconButton(
                        tooltip: tr(context, 'ui.back'),
                        onPressed: () => _selectContactTab(0),
                        icon: const AppIcon(LucideIcons.arrowLeft),
                      ),
                actions: [
                  if (primary)
                    IconButton(
                      tooltip: tr(context, 'contacts.scanQr'),
                      onPressed: widget.onScanQr,
                      icon: const AppIcon(
                        LucideIcons.qrCode,
                        size: SocoTokens.iconMd,
                      ),
                    ),
                  sections,
                  IconButton(
                    key: const ValueKey('contacts-add-friend'),
                    tooltip: tr(context, 'contacts.addFriend'),
                    style: primary
                        ? skyButtonStyle(solid: true)
                        : MobilePageHeader.actionStyle(context, primary: true),
                    onPressed: widget.onAddFriend,
                    icon: const AppIcon(
                      LucideIcons.userPlus,
                      size: SocoTokens.iconMd,
                    ),
                  ),
                ],
                search: primary
                    ? MobileHeaderSearchPrompt(
                        key: const ValueKey('contacts-search-open'),
                        label: tr(context, 'contacts.searchFriends'),
                        onTap: widget.onSearchRequested,
                      )
                    : null,
              ),
            ),
            if (primary)
              MobileSubtabBar(
                key: const ValueKey('contacts-fixed-tabs'),
                labels: [
                  friends.isEmpty ? tabs[0] : '${tabs[0]} ${friends.length}',
                  tabs[2],
                ],
                tabKeys: const [
                  ValueKey('contacts-tab-0'),
                  ValueKey('contacts-tab-2'),
                ],
                selectedIndex: contactTab == 0 ? 0 : 1,
                onSelected: (i) => _selectContactTab(i == 0 ? 0 : 2),
                badges: {
                  if (incomingCount > 0)
                    1: Badge(
                      key: const ValueKey('contacts-invitation-count'),
                      backgroundColor: context.sovo.badge,
                      textColor: Colors.white,
                      label: Text(
                        incomingCount > 99 ? '99+' : '$incomingCount',
                      ),
                    ),
                },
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
      final event = next.asData?.value;
      if (event?['type'] == 'contacts.changed' || event?['type'] == 'contacts.resync') {
        final live = ref.read(liveContactsRepositoryProvider);
        final applied = live.receive(event!);
        if (widget.visible && live.hasSnapshot) {
          if (applied) {
            _showLiveContacts(live);
          } else {
            unawaited(_refreshLiveContacts(live));
          }
        }
        return;
      }
      if (event?['type'] == 'reconnect') _queuePresence();
      if (widget.visible &&
          (event?['scope'] == 'all' ||
              event?['type'] == 'friend.updated' ||
              event?['type'] == 'privacy.updated')) {
        unawaited(_load());
      }
    });
    final tabs = [
      _t('settings.friendsOnly'),
      _t('explore.groups'),
      _t('ui.requests'),
      _t('callHistory.unknown'),
      _t('explore.title'),
      _t('chat.translationMenu'),
    ];
    final compact = MediaQuery.sizeOf(context).width <= 760;
    final incomingCount = requests
        .where((request) => request['direction'] == 'incoming')
        .length;
    final selectedColor = context.sovo.accent;
    final selectedBackground = context.sovo.primarySoft;
    return Material(
      color: context.sovo.bg,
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
              color: context.sovo.surface,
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
                                            : context.sovo.text2,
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
                                          color: context.sovo.badge,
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
                                            fontSize: 12,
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
                    color: context.sovo.surface2,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      for (final entry in [
                        ('incoming', _t('ui.received'), incoming.length),
                        ('sent', _t('ui.sent'), outgoing.length),
                        ('qr', _t('qr.title'), 0),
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
                                    ? context.sovo.surface
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                                boxShadow: invitationTab == entry.$1
                                    ? const [
                                        BoxShadow(
                                          color: SovoHues.shadowNavyA16,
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
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  color: invitationTab == entry.$1
                                      ? context.sovo.accent
                                      : context.sovo.text2,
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
          if (invitationTab == 'qr') ...[
            const SizedBox(height: 12),
            _connectionQrPanel(),
          ] else if (_inviteStatus == _InviteStatus.failed)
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
                  ? _t('ui.requestsAreNeverAcceptedAutomatically')
                  : _t('ui.requestsWaitingForAReply'),
              emptyIcon: invitationTab == 'incoming'
                  ? LucideIcons.mail
                  : LucideIcons.hourglass,
              emptyText: invitationTab == 'incoming'
                  ? _t('ui.noFriendRequestsYet')
                  : _t('ui.youHaveNoPendingRequests'),
              rows: [
                for (final person
                    in invitationTab == 'incoming' ? incoming : outgoing)
                  _PersonRow(
                    person: person,
                    fetchProfileImage: !widget.api.isDemo,
                    busy: busyId == person['id'],
                    label: invitationTab == 'incoming'
                        ? _t('noti.accept')
                        : _t('explore.friendCancel'),
                    onTap: () => _act(person),
                    secondaryLabel: invitationTab == 'incoming'
                        ? _t('noti.decline')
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
      color: context.sovo.surface,
      border: Border.all(color: context.sovo.line),
      borderRadius: BorderRadius.circular(19),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: Text(
            hint,
            style: TextStyle(color: context.sovo.text2, fontSize: 12),
          ),
        ),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 36),
            child: Center(
              child: Column(
                children: [
                  AppIcon(emptyIcon, size: 44, color: context.sovo.text3),
                  const SizedBox(height: 10),
                  Text(emptyText, style: TextStyle(color: context.sovo.text2)),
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
    final mutedInk = context.sovo.text2;
    final accent = context.sovo.accent;
    final username = widget.api.user['username']?.toString() ?? '';
    final url = username.isEmpty
        ? ''
        : '${Api.siteUrl}/?connect=${Uri.encodeQueryComponent(username)}';
    return _section(
      _t('ui.myQrCode'),
      [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Text(
            _t('ui.shareYourQrCodeSoFriends'),
            style: TextStyle(fontSize: 12, color: mutedInk),
          ),
        ),
        Center(
          child: Container(
            key: const ValueKey('contacts-own-qr-mat'),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _inviteTone(
                context.sovo.surface2,
                url.isEmpty ? context.sovo.surface2 : Colors.white,
              ),
              borderRadius: BorderRadius.circular(15),
            ),
            child: url.isEmpty
                ? Text(_t('ui.noFriendLinkYet'))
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
              _t('ui.yourFriendQrCode'),
              style: TextStyle(fontSize: 12, color: mutedInk),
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
                            _show(_t('ui.friendLinkCopied'));
                          } catch (_) {
                            _show(_t('ui.couldNotCopyTheLink'));
                          }
                        },
                  icon: const AppIcon(LucideIcons.copy, size: 16),
                  label: Text(
                    _t('qr.copyLink'),
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('invitations-scan-qr'),
                  onPressed: widget.onScanQr,
                  icon: const AppIcon(LucideIcons.scanLine, size: 17),
                  label: Text(
                    tr(context, 'contacts.scanQr'),
                    style: const TextStyle(fontSize: 12),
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
              AppIcon(LucideIcons.shield, color: accent, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _t('ui.connectSafelyYouDecideWhoCan'),
                  style: TextStyle(fontSize: 12, color: mutedInk),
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
              AppIcon(icon, color: context.sovo.accent, size: 22),
              const SizedBox(height: 5),
              Text(
                count,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: context.sovo.text,
                ),
              ),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: TextStyle(fontSize: 12, color: context.sovo.text2),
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
        icon: LucideIcons.cloudOff,
        title: _t('ui.couldNotFindFriends'),
        description: asyncSearch.error.toString(),
        action: FilledButton(
          onPressed: () =>
              ref.read(contactSearchProvider.notifier).search(widget.query),
          child: Text(_t('ui.retry')),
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
                ? _t('explore.familiar')
                : _t('ui.searchResults'),
            filtered.isEmpty
                ? [
                    Padding(
                      padding: EdgeInsets.all(20),
                      child: Text(
                        _t('ui.noNewSuggestions'),
                        style: TextStyle(color: context.sovo.text2),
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
                        'accepted' => _t('friend.message'),
                        'incoming' => _t('noti.accept'),
                        'outgoing' => _t('ui.sent'),
                        _ => _t('map.addFriend'),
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
                  label: _t('settings.friendsOnly'),
                  icon: LucideIcons.users,
                  onTap: () => _selectContactTab(0),
                ),
                _contactStat(
                  count:
                      '${requests.where((r) => r['direction'] == 'incoming').length}',
                  label: _t('ui.receivedRequests'),
                  icon: LucideIcons.userPlus,
                  onTap: () => _selectContactTab(2),
                ),
                _contactStat(
                  count: '${filtered.length}',
                  label: _t('ui.suggestions'),
                  icon: LucideIcons.sparkles,
                  onTap: () => _selectContactTab(0),
                ),
              ],
            ),
          ),
          _section(_t('ui.friendRequests'), [
            if (requests.where((r) => r['direction'] == 'incoming').isEmpty)
              Padding(
                padding: EdgeInsets.all(18),
                child: Text(
                  _t('ui.youHaveNoNewRequests'),
                  style: TextStyle(color: context.sovo.text2),
                ),
              ),
            for (final person
                in requests.where((r) => r['direction'] == 'incoming').take(3))
              _PersonRow(
                person: person,
                onProfile: () => _openPersonProfile(person),
                fetchProfileImage: !widget.api.isDemo,
                label: _t('noti.accept'),
                busy: busyId == person['id'],
                onTap: () => _act(person),
                secondaryLabel: _t('noti.decline'),
                onSecondary: () => _act(person, decline: true),
              ),
            ListTile(
              key: const ValueKey('discover-open-invitations'),
              title: Text(_t('ui.seeAllRequests')),
              trailing: const AppIcon(LucideIcons.chevronRight),
              onTap: () => _selectContactTab(2),
            ),
          ]),
          _section(_t('ui.findMoreFriends'), [
            ListTile(
              dense: true,
              leading: AppIcon(LucideIcons.compass, color: context.sovo.accent),
              title: Text(_t('explore.title')),
              subtitle: Text(_t('ui.findFriendsInYourContacts')),
              trailing: const AppIcon(LucideIcons.arrowRight, size: 17),
              onTap: () => _selectContactTab(0),
            ),
          ]),
          _connectionQrPanel(),
          _section(_t('settings.privacy'), [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                _t('ui.youControlWhoCanConnectWith'),
                style: TextStyle(color: context.sovo.text2, fontSize: 12),
              ),
            ),
            if (widget.onOpenSettings != null)
              ListTile(
                dense: true,
                key: const ValueKey('discover-privacy-settings'),
                leading: AppIcon(
                  LucideIcons.shield,
                  color: context.sovo.accent,
                ),
                title: Text(_t('ui.privacyControls')),
                trailing: const AppIcon(LucideIcons.chevronRight),
                onTap: widget.onOpenSettings,
              ),
            ListTile(
              dense: true,
              leading: AppIcon(
                LucideIcons.userPlus,
                color: context.sovo.accent,
              ),
              title: Text(_t('ui.manageRequests')),
              trailing: const AppIcon(LucideIcons.chevronRight),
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
      color: context.sovo.bg,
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
                  backgroundColor: context.sovo.accent,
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
                label: Text(
                  _t('ui.addFriend'),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(height: 9),
            Container(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: context.sovo.line),
                borderRadius: BorderRadius.circular(17),
                boxShadow: const [
                  BoxShadow(
                    color: SovoHues.shadowSoftA08,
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
                                _t('ui.allFriends'),
                                style: TextStyle(
                                  fontSize: 18,
                                  height: 1.35,
                                  fontWeight: FontWeight.w700,
                                  color: context.sovo.text,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          _t(
                            'explore.personCount',
                          ).replaceFirst('{n}', '${friends.length}'),
                          style: TextStyle(
                            color: context.sovo.text2,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: _t('ui.refreshContacts'),
                          onPressed: loading ? null : _load,
                          constraints: const BoxConstraints.tightFor(
                            width: 44,
                            height: 44,
                          ),
                          padding: EdgeInsets.zero,
                          style: IconButton.styleFrom(
                            backgroundColor: context.sovo.primarySoft,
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
                              : AppIcon(
                                  LucideIcons.refreshCw,
                                  color: context.sovo.accent,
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
                          (FriendListFilter.online, _t('ui.online')),
                          (FriendListFilter.favorites, _t('ui.favorite')),
                        ])
                          TextButton(
                            onPressed: () {
                              if (friendFilter == entry.$1) return;
                              widget.onSearchScopeChanged?.call();
                              setState(() => friendFilter = entry.$1);
                            },
                            style: TextButton.styleFrom(
                              foregroundColor: friendFilter == entry.$1
                                  ? context.sovo.accent
                                  : context.sovo.text2,
                              minimumSize: const Size(44, 44),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              visualDensity: VisualDensity.standard,
                              backgroundColor: friendFilter == entry.$1
                                  ? context.sovo.primarySoft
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
                                    ? FontWeight.w700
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
                        color: Theme.of(context).colorScheme.errorContainer,
                        border: Border.all(
                          color: Theme.of(context).colorScheme.errorContainer,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              error,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: loading ? null : _load,
                            child: Text(_t('ui.retry')),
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
                              ? _t('ui.loadingFriends')
                              : friends.isEmpty
                              ? _t('ui.noFriendsYetTapAddFriend')
                              : _t('ui.noMatchingFriends'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: context.sovo.text2,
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
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: context.sovo.text,
                                        fontWeight: FontWeight.w700,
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
                                          _t('ui.favorite'),
                                        if (person['blockedByOther'] == true)
                                          _t('friend.blockedByOther')
                                        else if (person['blockedByMe'] == true)
                                          _t('ui.blocked'),
                                      ].join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: context.sovo.text2,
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
    final canvas = context.sovo.bg;
    final panel = context.sovo.surface;
    final line = context.sovo.line;
    final ink = context.sovo.text;
    final actionInk = context.sovo.text;
    final actionAccent = context.sovo.accent;
    final actionSoft = context.sovo.surface2;
    final online = context.sovo.online;
    final offline = context.sovo.text2;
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
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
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
                              ? context.sovo.like
                              : Theme.of(context).colorScheme.error,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: loading ? null : _load,
                      child: Text(_t('ui.retry')),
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
                        ? _t('ui.loadingFriends')
                        : friends.isEmpty
                        ? _t('ui.noFriendsYetTapTheAdd')
                        : _t('ui.noMatchingFriends'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.sovo.text2, fontSize: 13),
                  ),
                ),
              ),
            for (final person in filtered)
              Padding(
                padding: EdgeInsets.zero,
                child: InkWell(
                  key: ValueKey('friend-row-${person['id']}'),
                  onTap: () => _showFriendProfile(person),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 64),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        UserAvatar(
                          name:
                              person['displayName']?.toString() ??
                              person['username']?.toString() ??
                              '',
                          username: person['username']?.toString(),
                          size: 48,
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
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                person['blockedByOther'] == true
                                    ? _t('friend.blockedByOther')
                                    : person['blockedByMe'] == true
                                    ? _t('ui.blocked')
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
                          LucideIcons.phone,
                          false,
                          () => _show(_t('settings.soon')),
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
        room['name']?.toString() ??
            (group ? _t('callHistory.group') : _t('ui.contact')),
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        group
            ? _t(
                'feedx.members',
              ).replaceFirst('{n}', '${room['memberCount'] ?? 0}')
            : room['online'] == true
            ? _t('newChat.online')
            : _t('ui.privateChat2'),
        style: TextStyle(
          color: dark ? colors.onSurfaceVariant : context.sovo.text2,
        ),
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
                tooltip: video ? _t('callHistory.video') : _t('friend.call'),
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                padding: EdgeInsets.zero,
                style: IconButton.styleFrom(
                  backgroundColor: dark
                      ? colors.surfaceContainer
                      : context.sovo.primarySoft,
                  foregroundColor: dark
                      ? colors.secondary
                      : context.sovo.accent,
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
                icon: AppIcon(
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
                color: dark
                    ? colors.error
                    : Theme.of(context).colorScheme.error,
              ),
            ),
            TextButton.icon(
              onPressed: _loadGroups,
              icon: const AppIcon(LucideIcons.refreshCw),
              label: Text(tr(context, 'ui.retry')),
            ),
          ],
          const SizedBox(height: 12),
          if (matchingGroups.isNotEmpty)
            _section(
              _t(
                'ui.yourGroups',
              ).replaceFirst('{n}', '${matchingGroups.length}'),
              [for (final room in matchingGroups) row(room, group: true)],
              oled: dark,
              surfaceKey: const ValueKey('contacts-group-directory-panel'),
            ),
          if (matchingContacts.isNotEmpty)
            _section(
              _t(
                'ui.otherContacts',
              ).replaceFirst('{n}', '${matchingContacts.length}'),
              [for (final room in matchingContacts) row(room, group: false)],
              oled: dark,
            ),
          if (!groupLoading &&
              groupError.isEmpty &&
              matchingGroups.isEmpty &&
              matchingContacts.isEmpty)
            EmptyState(
              icon: LucideIcons.users,
              title: query.isEmpty
                  ? _t('ui.noGroupsOrOtherContactsYet')
                  : _t('callHistory.noMatch'),
              description: query.isEmpty
                  ? _t('ui.groupChatsAndOtherContactsShow')
                  : _t('ui.tryAnotherKeyword'),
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
            color: context.sovo.surface,
            border: Border.all(color: context.sovo.line),
            borderRadius: BorderRadius.circular(19),
            boxShadow: oled
                ? null
                : const [
                    BoxShadow(
                      color: SovoHues.shadowCardA0D,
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
                    color: context.sovo.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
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
                  : context.sovo.line,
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
                          color: dark
                              ? theme.colorScheme.onSurface
                              : context.sovo.text,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '@${person['username']} · ${busy
                            ? tr(context, 'ui.working')
                            : label == tr(context, 'noti.accept')
                            ? tr(context, 'ui.wantsToBeYourFriend')
                            : label == tr(context, 'explore.friendCancel')
                            ? tr(context, 'ui.waitingForApproval')
                            : person['online'] == true
                            ? tr(context, 'newChat.online')
                            : tr(context, 'contacts.offline')}',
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
                      context,
                      secondary: label == tr(context, 'explore.friendCancel'),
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
                              if (label == tr(context, 'friend.message')) ...[
                                const SizedBox(width: 3),
                                const AppIcon(
                                  LucideIcons.chevronRight,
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
                        style: _contactActionStyle(context, secondary: true),
                        onPressed: busy ? null : onSecondary,
                        child: Text(secondaryLabel!),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextButton(
                        style: _contactActionStyle(context),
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

ButtonStyle _contactActionStyle(
  BuildContext context, {
  bool secondary = false,
}) => TextButton.styleFrom(
  backgroundColor: secondary ? context.sovo.surface2 : context.sovo.primarySoft,
  foregroundColor: secondary ? context.sovo.text2 : context.sovo.accent,
  minimumSize: const Size(44, 44),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
  textStyle: const TextStyle(
    fontFamily: kSovoFontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w700,
  ),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
);
