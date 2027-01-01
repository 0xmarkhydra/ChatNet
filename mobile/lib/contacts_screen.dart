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

part 'features/contacts/presentation/contacts_screen/contacts_screen_data.dart';
part 'features/contacts/presentation/contacts_screen/contacts_screen_invites.dart';
part 'features/contacts/presentation/contacts_screen/contacts_screen_friends.dart';
part 'features/contacts/presentation/contacts_screen/contacts_screen_lists.dart';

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
  /// Part files extend this state; they rebuild through here because
  /// setState is protected.
  void _rebuild(VoidCallback fn) => setState(fn);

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
  Timer? _entityPresenceExpiry;
  LiveContactsRepository? _liveProjection;
  Timer? _presenceDebounce;
  bool _presencePending = false;

  late final AppLifecycleListener _lifecycle;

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

  @override
  void dispose() {
    _presenceTimer?.cancel();
    _entityPresenceExpiry?.cancel();
    _presenceDebounce?.cancel();
    _lifecycle.dispose();
    super.dispose();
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
