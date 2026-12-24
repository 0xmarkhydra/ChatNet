import 'package:soco/core/theme/sovo_colors.dart';

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/widgets/app_icon.dart';
import 'core/widgets/mobile_page_header.dart';
import 'core/widgets/sky_scene.dart';
import 'core/theme/soco_tokens.dart';
import 'features/chat/presentation/inbox_stories_strip.dart';
import 'presentation/mobile_shell_state.dart';
import 'presentation/mobile_header_search.dart';
import 'presentation/mobile_header_menu.dart';
import 'presentation/mobile_scroll_chrome.dart';
import 'features/interpretation/presentation/interpretation_screen.dart';
import 'features/interpretation/presentation/interpretation_shortcut.dart';
import 'features/feed/presentation/widgets/soco_collapsed_feed_navigation.dart';
import 'presentation/soco_bottom_navigation.dart';
import 'core/widgets/soco_nav_clearance.dart';

import 'api.dart';
import 'features/profile/presentation/active_trip.dart';
import 'features/profile/presentation/travel_passport_summary_screen.dart';
import 'features/profile/presentation/travel_screen.dart' show openTravelTrip;
import 'core/theme/soco_dark_theme.dart';
import 'data/chat_local_state.dart';
import 'chat_screen.dart';
import 'localization.dart';
import 'contacts_screen.dart';
import 'explore_screen.dart';
import 'feed_screen.dart';

import 'package:soco/features/market/market.dart';

import 'features/search/presentation/global_search_screen.dart';
import 'features/feed/presentation/widgets/feed_recovery_sheet.dart';
import 'notification_sheet.dart';
import 'presentation/notification_store.dart';
import 'state/app_providers.dart';
import 'profile_qr.dart';
import 'profile_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({
    super.key,
    required this.api,
    required this.onLogout,
    required this.onLocaleChanged,
  });

  final Api api;
  final Future<void> Function() onLogout;
  final ValueChanged<String> onLocaleChanged;

  @override
  ConsumerState<HomeShell> createState() => HomeShellState();
}

class HomeShellState extends ConsumerState<HomeShell> {
  SocoTab get tab => ref.read(mobileShellProvider).tab;
  bool get conversationOpen => ref.read(mobileShellProvider).conversationOpen;
  bool _topicPickerOpen = false;
  // Where the user left the floating interpretation button (null = default).
  Offset? _shortcutPosition;
  // The live interpreter modal is up; the shortcut steps aside meanwhile.
  bool _liveInterpretationOpen = false;
  final int _interpretationRequest = 0;
  bool _exploreInterpretationSelected = false;
  int get unreadTotal => ref.read(mobileShellProvider).unreadTotal;
  late NotificationStore notificationStore;
  Timer? notificationPoll;
  Timer? outgoingPoll;
  Timer? notificationRefresh;
  @override
  void initState() {
    super.initState();
    searchController.addListener(_searchTextChanged);
    unawaited(_restoreDestination());
    unawaited(_loadActiveTrip());
    notificationStore = NotificationStore(widget.api);
    unawaited(notificationStore.refresh());
    if (!widget.api.isDemo) {
      outgoingPoll = Timer.periodic(
        const Duration(seconds: 5),
        (_) => _drainOutgoing(),
      );
      _drainOutgoing();
      notificationPoll = Timer.periodic(
        const Duration(seconds: 30),
        (_) => _scheduleNotificationRefresh(),
      );
    }
  }

  void _drainOutgoing() {
    if (!mounted ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final state = ChatLocalState.shared(widget.api);
    unawaited(
      state
          .drain(
            foreground: () =>
                mounted &&
                WidgetsBinding.instance.lifecycleState ==
                    AppLifecycleState.resumed,
          )
          .catchError((Object _) {}),
    );
  }

  void _scheduleNotificationRefresh() {
    notificationRefresh?.cancel();
    notificationRefresh = Timer(const Duration(milliseconds: 150), () {
      if (mounted) unawaited(notificationStore.refresh());
    });
  }

  String get search => searchController.text;
  String _lastSearchText = '';

  void _searchTextChanged() {
    if (search == _lastSearchText) return;
    _lastSearchText = search;
    if (mounted) setState(() {});
  }

  bool _mobileSearchOpen = false;
  bool _profileFullscreen = false;
  final _headerSearchFocus = FocusNode();

  void _openMobileSearch() {
    if (!mounted) return;
    _scrollChrome.reveal();
    setState(() => _mobileSearchOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _mobileSearchOpen) _headerSearchFocus.requestFocus();
    });
  }

  void _closeMobileSearch({bool clear = true}) {
    _headerSearchFocus.unfocus();
    setState(() {
      _mobileSearchOpen = false;
      if (clear) {
        searchController.clear();
      }
    });
  }

  void _submitMobileSearch(String value) {
    _headerSearchFocus.unfocus();
    final query = value.trim();
    if (query.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => GlobalSearchScreen(
          api: widget.api,
          initialQuery: query,
          onOpenConversation: (room) {
            Navigator.of(routeContext).pop();
            _openChat(room);
          },
          onOpenFeedPost: (postId) {
            Navigator.of(routeContext).pop();
            openFeedPost(postId);
          },
        ),
      ),
    );
  }

  void _resetSearchScope() {
    if (search.isNotEmpty || _mobileSearchOpen) _closeMobileSearch();
  }

  void _toggleCommunities() {
    _resetSearchScope();
    setState(() => feedCommunitiesOpen = !feedCommunitiesOpen);
  }

  Json? requestedConversation;
  int openConversationRequest = 0;
  int createChatRequest = 0;
  int folderMenuRequest = 0;
  int createFolderRequest = 0;
  int chatHomeRequest = 0;
  int createPostRequest = 0;
  int openPostRequest = 0;
  int? requestedPostId;
  int newFriendRequest = 0;
  int connectionSearchRequest = 0;
  int profileVisitRequest = 0;
  int profileSettingsRequest = 0;
  bool feedCommunitiesOpen = false;
  // Mount screens only after their first visit; IndexedStack still preserves
  // navigation state and scroll positions for every previously opened tab.
  final Set<SocoTab> _visitedTabs = <SocoTab>{};
  final contentKey = GlobalKey();
  final _scrollChrome = MobileScrollChrome();
  // Controls scroll-driven visibility of both navigation bars.
  bool get _hideChromeOnScroll => true;
  bool get _chromeHidden =>
      _hideChromeOnScroll &&
      _scrollChrome.hidden &&
      !(tab == SocoTab.chat && _topicPickerOpen);
  bool get _usesCollapsibleFeedNavigation =>
      tab == SocoTab.feed && !feedCommunitiesOpen;
  SocoTab? _lastChromeTab;
  bool _lastConversationOpen = false;
  bool _chromeFramePending = false;
  // The compact dock moves between wrappers when changing tabs. Keep the
  // same navigation element so its active-tab animation can continue.
  final _compactDockContentKey = GlobalKey(debugLabel: 'compact-dock-content');
  PointerScrollEvent? _feedWheel;
  late final TextEditingController searchController = TextEditingController();

  void _onFeedPointerSignal(PointerSignalEvent signal) {
    if (signal is! PointerScrollEvent ||
        signal.scrollDelta.dy.abs() <= signal.scrollDelta.dx.abs()) {
      return;
    }
    _feedWheel = signal;
    // Scrollable resolves the signal during dispatch. Do not let a later
    // layout correction or a nested horizontal scroller reuse it.
    scheduleMicrotask(() {
      if (identical(_feedWheel, signal)) _feedWheel = null;
    });
  }

  void _onMobileScroll(
    ScrollNotification notification, {
    String source = 'page',
  }) {
    if (!_hideChromeOnScroll ||
        _mobileSearchOpen ||
        notification.metrics.axis != Axis.vertical) {
      return;
    }
    // A scroll ending at the last pixel must NOT reveal the bars. Flutter
    // forwards the direct drag flag so momentum/bounce never mimics a swipe.
    final delta = switch (notification) {
      ScrollUpdateNotification update => update.scrollDelta ?? 0.0,
      OverscrollNotification overscroll => overscroll.overscroll,
      _ => null,
    };
    if (delta == null) return;
    final isUserDrag = switch (notification) {
      ScrollUpdateNotification update => update.dragDetails != null,
      OverscrollNotification overscroll => overscroll.dragDetails != null,
      _ => false,
    };
    final wheelDelta = _feedWheel?.scrollDelta.dy;
    final isDirectFeedWheel =
        _usesCollapsibleFeedNavigation &&
        notification is ScrollUpdateNotification &&
        !isUserDrag &&
        wheelDelta != null &&
        wheelDelta.sign == delta.sign &&
        delta.abs() <= wheelDelta.abs() + .01;
    if (isDirectFeedWheel) _feedWheel = null;
    final metrics = notification.metrics;
    if (_scrollChrome.update(
      offset: metrics.pixels - metrics.minScrollExtent,
      scrollRange: metrics.maxScrollExtent - metrics.minScrollExtent,
      delta: delta,
      isUserDrag: isUserDrag,
      isDirectWheel: isDirectFeedWheel,
      isChat: tab == SocoTab.chat || tab == SocoTab.contacts,
      hideOffset: _usesCollapsibleFeedNavigation ? 48 : null,
      source: source,
    )) {
      // Scroll notifications arrive during layout; rebuild after this frame.
      if (_chromeFramePending) return;
      _chromeFramePending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _chromeFramePending = false;
        if (mounted) setState(() {});
      });
    }
  }

  // A genuine reverse finger drag or upward wheel/trackpad event can occur
  // while the inbox is clamped at an edge, producing no scroll notification.
  // Reveal both bars together without changing the list's scroll position.
  void _revealMobileChrome() {
    if (!_hideChromeOnScroll ||
        !mounted ||
        (tab != SocoTab.contacts &&
            (tab != SocoTab.chat || conversationOpen))) {
      return;
    }
    if (_scrollChrome.reveal()) setState(() {});
  }

  void _select(int index) {
    final destination = SocoTab.values[index];
    // IA-006: only a second tap on Chat returns to the inbox. Switching from
    // another tab keeps the open conversation and its scroll position.
    final reselectedChat = destination == SocoTab.chat && tab == SocoTab.chat;
    // IA-007: light selection feedback when the destination changes.
    if (destination != tab) unawaited(HapticFeedback.selectionClick());
    ref.read(mobileShellProvider.notifier).select(destination);
    setState(() {
      _mobileSearchOpen = false;
      _headerSearchFocus.unfocus();
      searchController.clear();
      if (reselectedChat) chatHomeRequest++;
      if (destination == SocoTab.profile) profileVisitRequest++;
    });
    // Trips are edited from the profile, so refresh when returning to Chat.
    if (destination == SocoTab.chat && !reselectedChat) {
      unawaited(_loadActiveTrip());
    }
  }

  bool _shellCanPop(bool compact) =>
      !_mobileSearchOpen &&
      tab == SocoTab.chat &&
      !(compact && conversationOpen);

  void _handleShellBack(bool compact) {
    if (!mounted) return;
    if (_mobileSearchOpen) {
      _closeMobileSearch();
      return;
    }
    if (tab == SocoTab.chat) {
      if (compact && conversationOpen) setState(() => chatHomeRequest++);
      return;
    }
    // The market opens from Khám phá, so back returns there first.
    _select(
      tab == SocoTab.market ? SocoTab.discover.index : SocoTab.chat.index,
    );
  }

  String _destination = '';
  String get _destinationKey => 'sovo.destination.${widget.api.user['id']}';

  Future<void> _restoreDestination() async {
    final key = _destinationKey;
    try {
      final value = widget.api.isDemo
          ? widget.api.user['demoDestination'] as String?
          : await widget.api.storage.read(key: key);
      if (mounted && key == _destinationKey && value != null) {
        setState(() => _destination = value);
      }
    } catch (_) {
      if (mounted) _showTravelError();
    }
  }

  void _showTravelError() {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr(context, 'chat.localError'))));
  }

  /// Trip in progress. Travel Mode shows it and opens today's plan.
  ActiveTrip? _activeTrip;
  int _activeTripLoad = 0;

  Future<void> _loadActiveTrip() async {
    final load = ++_activeTripLoad;
    final generation = widget.api.generation;
    final ActiveTrip? trip;
    try {
      trip = await loadActiveTrip(widget.api);
    } catch (_) {
      // Keep what is shown; a failed refresh should not hide a known trip.
      return;
    }
    if (!mounted ||
        load != _activeTripLoad ||
        generation != widget.api.generation) {
      return;
    }
    setState(() => _activeTrip = trip);
  }

  Future<void> _openActiveTrip(ActiveTrip trip) async {
    await openTravelTrip(
      context,
      widget.api,
      trip.trip,
      focusStageId: trip.todayStageId,
    );
    if (mounted) unawaited(_loadActiveTrip());
  }

  String _todayLabel(ActiveTrip trip) {
    final day = trip.day, total = trip.total;
    if (day == null || total == null) return tr(context, 'travel.todayPlan');
    return tr(
      context,
      'travel.today',
    ).replaceAll('{day}', '$day').replaceAll('{total}', '$total');
  }

  Future<void> _travelMode() async {
    var destination = _destination;
    final key = _destinationKey;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(tr(context, 'travel.hub')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: destination,
              maxLength: 60,
              decoration: InputDecoration(
                labelText: tr(context, 'travel.destination'),
              ),
              onChanged: (value) => destination = value.trim(),
            ),
            ListTile(
              leading: const AppIcon(LucideIcons.languages),
              title: Text(tr(context, 'calls.ambientTab')),
              onTap: () => Navigator.pop(context, 'interpret'),
            ),
            ListTile(
              leading: const AppIcon(LucideIcons.mapPin),
              title: Text(tr(context, 'travel.explore')),
              onTap: () => Navigator.pop(context, 'discover'),
            ),
            ListTile(
              leading: const AppIcon(LucideIcons.globe),
              title: Text(tr(context, 'profile.travelPassport')),
              onTap: () => Navigator.pop(context, 'passport'),
            ),
            if (_destination.isNotEmpty)
              TextButton(
                onPressed: () {
                  destination = '';
                  Navigator.pop(context, 'save');
                },
                child: Text(tr(context, 'travel.stop')),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr(context, 'common.close')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: Text(tr(context, 'common.save')),
          ),
        ],
      ),
    );
    if (!mounted || action == null || key != _destinationKey) return;
    if (action == 'passport') {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TravelPassportSummaryScreen(api: widget.api),
        ),
      );
      return;
    }
    if (action == 'interpret') {
      _openInterpretation();
      return;
    }
    if (action == 'discover') {
      _select(SocoTab.discover.index);
      return;
    }
    try {
      if (!widget.api.isDemo) {
        await widget.api.storage.write(key: key, value: destination);
      }
      if (mounted && key == _destinationKey) {
        setState(() => _destination = destination);
      }
    } catch (_) {
      if (mounted) _showTravelError();
    }
  }

  /// Travel Mode on the chat scene: the trip in progress, or the
  /// destination and its tools when there is none.
  Widget _travelRow() {
    final trip = _activeTrip;
    final place = trip == null ? _destination : trip.title;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: const ValueKey('travel-mode'),
        onTap: trip == null ? _travelMode : () => _openActiveTrip(trip),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      place.isEmpty ? tr(context, 'travel.mode') : place,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SkyColors.ink,
                        fontSize: SocoTokens.section,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      trip == null
                          ? tr(context, 'travel.tools')
                          : _todayLabel(trip),
                      key: const ValueKey('travel-mode-subtitle'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SkyColors.inkSoft,
                        fontSize: SocoTokens.caption,
                        height: 1.15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: SocoTokens.space2),
              GlassPill(
                tr(context, place.isEmpty ? 'travel.open' : 'travel.mode'),
                icon: LucideIcons.plane,
              ),
              const SizedBox(width: SocoTokens.space2),
              if (trip == null)
                const AppIcon(
                  LucideIcons.chevronRight,
                  size: SocoTokens.iconMd,
                  color: SkyColors.ink,
                )
              else
                IconButton(
                  key: const ValueKey('travel-mode-tools'),
                  tooltip: tr(context, 'travel.hub'),
                  onPressed: _travelMode,
                  icon: const AppIcon(
                    LucideIcons.ellipsisVertical,
                    size: SocoTokens.iconMd,
                    color: SkyColors.ink,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Like the web app, the interpreter opens as a modal over the current
  /// page, so closing it returns the user to where they were.
  Future<void> _openInterpretation() async {
    if (_liveInterpretationOpen) return;
    final preferred = ref
        .read(preferencesProvider)
        .value
        ?.targetLanguage
        .trim()
        .toLowerCase();
    setState(() => _liveInterpretationOpen = true);
    try {
      await showLiveInterpretation(
        context,
        widget.api,
        initialTarget: preferred == null || preferred.isEmpty
            ? 'vi'
            : preferred,
      );
    } finally {
      if (mounted) setState(() => _liveInterpretationOpen = false);
    }
  }

  void _openChat(Json room) {
    if (!mounted) return;
    ref.read(mobileShellProvider.notifier).openConversation();
    setState(() {
      requestedConversation = room;
      openConversationRequest++;
      _mobileSearchOpen = false;
      _headerSearchFocus.unfocus();
      searchController.clear();
    });
  }

  void openFeedPost(int postId) {
    ref.read(mobileShellProvider.notifier).select(SocoTab.feed);
    setState(() {
      requestedPostId = postId;
      feedCommunitiesOpen = false;
      openPostRequest++;
      _mobileSearchOpen = false;
      _headerSearchFocus.unfocus();
      searchController.clear();
    });
  }

  void _openInvitations() {
    ref.read(mobileShellProvider.notifier).select(SocoTab.contacts);
    _resetSearchScope();
    setState(() => newFriendRequest++);
  }

  void _showNotifications() {
    showNotificationSheet(
      context,
      widget.api,
      store: notificationStore,
      onOpenConversation: _openChat,
      onOpenPost: openFeedPost,
      onOpenInvitations: _openInvitations,
    );
  }

  void _createChat() {
    ref.read(mobileShellProvider.notifier).select(SocoTab.chat);
    _resetSearchScope();
    setState(() => createChatRequest++);
  }

  String get hint => switch (tab) {
    SocoTab.chat => '',
    SocoTab.contacts => tr(context, 'ui.nameUsernameOrEmail'),
    SocoTab.feed => tr(context, 'ui.searchAuthorsOrPosts'),
    SocoTab.market => tr(context, 'ui.searchProducts'),
    SocoTab.discover => tr(context, 'ui.searchNearbyPlaces'),
    SocoTab.profile => '',
  };

  // Screens that are neither shown nor just hidden keep their last built
  // widget, so switching tabs rebuilds two screens instead of every visited one.
  final Map<SocoTab, Widget> _screenCache = {};
  bool? _cacheCompact;
  SocoTab? _shownTab;
  SocoTab? _settlingTab;

  Widget _cachedScreen(SocoTab screen, bool compact, Widget Function() build) {
    if (!_visitedTabs.contains(screen)) return const SizedBox.shrink();
    final cached = _screenCache[screen];
    // The screen just left only needs one more build when it reads `visible`
    // or a search query that must reset; Feed, Market and Profile do not.
    final settles =
        screen == _settlingTab &&
        (search.isNotEmpty ||
            screen == SocoTab.chat ||
            screen == SocoTab.contacts ||
            screen == SocoTab.discover);
    if (cached != null && screen != tab && !settles) return cached;
    return _screenCache[screen] = build();
  }

  Widget _screens(bool compact) {
    _visitedTabs.add(tab);
    if (_cacheCompact != compact) {
      _screenCache.clear();
      _cacheCompact = compact;
    }
    if (_shownTab != tab) {
      _settlingTab = _shownTab;
      _shownTab = tab;
    } else {
      _settlingTab = null;
    }
    return IndexedStack(
      index: tab.index,
      children: [
        _cachedScreen(
          SocoTab.chat,
          compact,
          () => ChatScreen(
            key: const ValueKey('chat'),
            onScanQr: () => _showQr(initialScan: true),
            api: widget.api,
            query: tab == SocoTab.chat ? search : '',
            visible: tab == SocoTab.chat,
            requestedConversation: requestedConversation,
            openConversationRequest: openConversationRequest,
            createRequest: createChatRequest,
            folderMenuRequest: folderMenuRequest,
            createFolderRequest: createFolderRequest,
            mobileChromeHidden: _chromeHidden && !_mobileSearchOpen,
            mobileInboxHeaderBuilder: compact
                ? (restorePicker) =>
                      _inboxHeader(onRestorePicker: restorePicker)
                : null,
            mobileInboxHeaderHeight: _inboxHeaderHeight,
            resetRequest: chatHomeRequest,
            onUnreadChanged: (count) {
              if (mounted) {
                final changed = unreadTotal != count;
                ref.read(mobileShellProvider.notifier).setUnreadTotal(count);
                if (changed) _scheduleNotificationRefresh();
              }
            },
            onTopicPickerChanged: (value) {
              if (!mounted || _topicPickerOpen == value) return;
              setState(() {
                _topicPickerOpen = value;
                _scrollChrome.reset();
                if (tab == SocoTab.chat) {
                  _mobileSearchOpen = false;
                  _headerSearchFocus.unfocus();
                  searchController.clear();
                }
              });
            },
            onConversationChanged: (value) {
              if (mounted) {
                ref
                    .read(mobileShellProvider.notifier)
                    .setConversationOpen(value);
                if (tab == SocoTab.chat && value && _mobileSearchOpen) {
                  _closeMobileSearch();
                }
              }
            },
            // The avatar and channel lists have independent scrollports.
            // Do not read every nested Chat scroll notification from IndexedStack.
            onMobileScroll: (notification, source) {
              if (tab == SocoTab.chat &&
                  !conversationOpen &&
                  !_topicPickerOpen) {
                _onMobileScroll(notification, source: source);
              }
            },
            onMobileReverseScroll: _revealMobileChrome,
            onSearchRequested: _openMobileSearch,
            onSearchScopeChanged: _resetSearchScope,
          ),
        ),
        _cachedScreen(
          SocoTab.contacts,
          compact,
          () => ContactsScreen(
            key: const ValueKey('contacts'),
            api: widget.api,
            query: tab == SocoTab.contacts ? search : '',
            visible: tab == SocoTab.contacts,
            mobileChromeHidden: _chromeHidden && !_mobileSearchOpen,
            headerSearch:
                compact && tab == SocoTab.contacts && _mobileSearchOpen
                ? _expandedHeaderSearch()
                : null,
            onMobileReverseScroll: _revealMobileChrome,
            onOpenConversation: _openChat,
            onAddFriend: _createChat,
            onCreateGroup: _createChat,
            newFriendRequest: newFriendRequest,
            connectionSearchRequest: connectionSearchRequest,
            onSearchScopeChanged: _resetSearchScope,
            onSearchRequested: compact ? _openMobileSearch : null,
            onScanQr: () => _showQr(initialScan: true),
            onShowQr: () => _showQr(),
            onOpenSettings: () {
              _select(SocoTab.profile.index);
              _resetSearchScope();
              setState(() => profileSettingsRequest++);
            },
          ),
        ),
        _cachedScreen(
          SocoTab.feed,
          compact,
          () => FeedScreen(
            key: const ValueKey('feed'),
            api: widget.api,
            query: tab == SocoTab.feed ? search : '',
            createRequest: createPostRequest,
            showCommunities: feedCommunitiesOpen,
            onToggleCommunities: _toggleCommunities,
            openPostId: requestedPostId,
            openPostRequest: openPostRequest,
            onOpenOwnProfile: () => _select(SocoTab.profile.index),
            onOpenConversation: _openChat,
            headerBuilder: compact ? _feedHeader : null,
          ),
        ),
        _cachedScreen(
          SocoTab.market,
          compact,
          () => MarketScreen(
            key: const ValueKey('market'),
            api: widget.api,
            query: tab == SocoTab.market ? search : '',
            onOpenConversation: _openChat,
            sectionRequest: _marketSection,
            sectionRequestId: _marketRequest,
          ),
        ),
        _cachedScreen(
          SocoTab.profile,
          compact,
          () => ProfileScreen(
            key: const ValueKey('profile'),
            api: widget.api,
            refreshRequest: profileVisitRequest,
            settingsRequest: profileSettingsRequest,
            query: tab == SocoTab.profile ? search : '',
            onSearchScopeChanged: _resetSearchScope,
            onSearchRequested: compact ? _openMobileSearch : null,
            headerSearch: compact && tab == SocoTab.profile && _mobileSearchOpen
                ? _expandedHeaderSearch()
                : null,
            onFullscreenChanged: (open) {
              if (mounted && _profileFullscreen != open) {
                setState(() {
                  _profileFullscreen = open;
                  _scrollChrome.reset();
                });
              }
            },
            onLogout: widget.onLogout,
            onConnect: _connectProfile,
            onLocaleChanged: widget.onLocaleChanged,
            onNotifications: _showNotifications,
            onOpenPost: openFeedPost,
            onOpenContacts: () => _select(SocoTab.contacts.index),
            onOpenConversation: _openChat,
            onCreatePost: () {
              ref.read(mobileShellProvider.notifier).select(SocoTab.feed);
              _resetSearchScope();
              setState(() {
                feedCommunitiesOpen = false;
                createPostRequest++;
              });
            },
          ),
        ),
        _cachedScreen(
          SocoTab.discover,
          compact,
          () => ExploreScreen(
            key: const ValueKey('discover'),
            api: widget.api,
            query: tab == SocoTab.discover ? search : '',
            visible: tab == SocoTab.discover,
            hideHeader: _chromeHidden && !_mobileSearchOpen,
            headerSearch:
                compact && tab == SocoTab.discover && _mobileSearchOpen
                ? _expandedHeaderSearch()
                : null,
            interpretationRequest: _interpretationRequest,
            interpretationBottomInset: compact
                ? SocoBottomNavigationBar.height
                : 0,
            onCategoryChanged: (category) {
              if (mounted) {
                setState(
                  () => _exploreInterpretationSelected =
                      category == ExploreCategory.interpretation,
                );
              }
            },
            onOpenConversation: _openChat,
            onViewPosts: () => _select(SocoTab.feed.index),
            onOpenMarket: () => _select(SocoTab.market.index),
            destination: _destination,
            onSearchRequested: _openMobileSearch,
            onSearchScopeChanged: _resetSearchScope,
            onOpenPost: openFeedPost,
          ),
        ),
      ],
    );
  }

  MarketSection _marketSection = MarketSection.products;
  int _marketRequest = 0;

  void _openMarketSection(MarketSection value) => setState(() {
    _marketSection = value;
    _marketRequest++;
  });

  // PWA: one shared toolbar on all five primary tabs.
  bool get _showsHeader => true;

  // Keep existing values for both the light UI and legacy filtered routes.
  Color _shellColor(Color light, Color dark) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  Widget _header(bool compact) {
    if (compact) {
      return MobilePageHeader(
        title: tr(context, 'explore.marketTitle'),
        expandedSearch: _mobileSearchOpen ? _expandedHeaderSearch() : null,
        actions: _marketHeaderActions(),
      );
    }
    return Container(
      key: const ValueKey('web-appbar'),
      height: 76,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        color: _shellColor(Colors.white, SocoDarkColors.surface),
        border: Border(
          bottom: BorderSide(
            color: _shellColor(const Color(0xFFE9EDF5), SocoDarkColors.line),
          ),
        ),
      ),
      child: Row(
        children: [
          const SocoLogo(size: 40),
          const SizedBox(width: 10),
          const GradientText(
            'Sovo',
            style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700),
          ),
          if (hint.isNotEmpty) ...[
            const SizedBox(width: 26),
            Expanded(child: _searchField()),
          ],
          const Spacer(),
          ..._headerActions(),
        ],
      ),
    );
  }

  /// The feed scene. The feed owns the stories, so it passes them in.
  Widget _feedHeader(Widget? stories) => _headerSlot(
    height: _mobileSearchOpen
        ? MobilePageHeader.height
        : stories == null
        ? MobilePageHeader.shortScene
        : 224,
    child: MobilePageHeader(
      title: tr(context, 'nav.feed'),
      scene: SkyScene.feed,
      sceneHeight: stories == null ? MobilePageHeader.shortScene : 224,
      waveHeight: 36,
      expandedSearch: tab == SocoTab.feed && _mobileSearchOpen
          ? _expandedHeaderSearch()
          : null,
      actions: _feedSceneActions(),
      body: stories,
    ),
  );

  List<Widget> _feedSceneActions() => [
    IconButton(
      key: const ValueKey('header-search-open'),
      tooltip: tr(context, 'common.search'),
      onPressed: _openMobileSearch,
      icon: const AppIcon(LucideIcons.search, size: 22),
    ),
    IconButton(
      key: const ValueKey('feed-communities-toggle'),
      tooltip: tr(context, 'feed.communities'),
      isSelected: feedCommunitiesOpen,
      onPressed: _toggleCommunities,
      icon: const AppIcon(LucideIcons.users, size: 22),
    ),
    if (FeedRecoveryAccess.available(widget.api))
      FeedRecoveryAction(api: widget.api),
    IconButton(
      key: const ValueKey('feed-header-compose'),
      tooltip: tr(context, 'feed.publishShort'),
      style: skyButtonStyle(solid: true),
      onPressed: () => setState(() {
        feedCommunitiesOpen = false;
        createPostRequest++;
      }),
      icon: const AppIcon(LucideIcons.squarePen, size: 22),
    ),
  ];

  bool get _tallScreen => MediaQuery.sizeOf(context).height >= 680;

  /// Very short screens keep the room for the conversation list.
  bool get _showsInboxStories => MediaQuery.sizeOf(context).height >= 560;
  double get _inboxSceneHeight => _tallScreen
      ? 238
      : _showsInboxStories
      ? 190
      : MobilePageHeader.shortScene;
  double get _inboxHeaderHeight => tab == SocoTab.chat && _mobileSearchOpen
      ? MobilePageHeader.height
      : _inboxSceneHeight + MobilePageHeader.searchRow;

  /// Slides a page header away with the shared scroll chrome.
  Widget _headerSlot({
    required double height,
    required Widget child,
    bool compact = true,
  }) {
    final hidden = compact && _chromeHidden && !_mobileSearchOpen;
    final duration = compact && !MediaQuery.disableAnimationsOf(context)
        ? const Duration(milliseconds: 540)
        : Duration.zero;
    return AnimatedContainer(
      key: const ValueKey('mobile-header-slot'),
      duration: duration,
      curve: Curves.easeInOutCubic,
      height: hidden ? 0 : height,
      child: ClipRect(
        clipper: SkySlotClipper(compact ? skyTopInset(context) : 0),
        child: OverflowBox(
          alignment: Alignment.bottomCenter,
          minHeight: height,
          maxHeight: height,
          child: IgnorePointer(
            ignoring: hidden,
            child: AnimatedOpacity(
              duration: duration,
              curve: Curves.easeInOutCubic,
              opacity: hidden ? 0 : 1,
              child: ExcludeSemantics(excluding: hidden, child: child),
            ),
          ),
        ),
      ),
    );
  }

  Widget _inboxHeader({VoidCallback? onRestorePicker}) => MobilePageHeader(
    title: tr(context, 'nav.chat'),
    scene: SkyScene.chat,
    sceneHeight: _inboxSceneHeight,
    expandedSearch: tab == SocoTab.chat && _mobileSearchOpen
        ? _expandedHeaderSearch()
        : null,
    actions: [
      IconButton(
        key: const ValueKey('header-interpretation'),
        tooltip: tr(context, 'calls.ambientTab'),
        onPressed: _openInterpretation,
        icon: const AppIcon(LucideIcons.languages, size: 22),
      ),
      _notificationButton(key: const ValueKey('header-notifications')),
      MobileHeaderMenu(
        key: ValueKey('mobile-chat-menu'),
        tooltip: tr(context, 'chat.menu'),
        title: tr(context, 'chat.options.title'),
        onSelected: (action) {
          switch (action) {
            case 'create':
              _createChat();
            case 'folder-create':
              setState(() => createFolderRequest++);
            case 'folders':
              setState(() => folderMenuRequest++);
            case 'restore-picker':
              onRestorePicker?.call();
            case 'qr':
              _showQr(initialScan: true);
            case 'notifications':
              _showNotifications();
            case 'settings':
              _select(SocoTab.profile.index);
              _resetSearchScope();
              setState(() => profileSettingsRequest++);
          }
        },
        items: [
          MobileHeaderMenuItem(
            'create',
            tr(context, 'folderMove.create'),
            LucideIcons.messageSquarePlus,
            key: ValueKey('quick-create'),
          ),
          MobileHeaderMenuItem(
            'folder-create',
            tr(context, 'ui.createFolder'),
            LucideIcons.folderPlus,
          ),
          MobileHeaderMenuItem(
            'folders',
            tr(context, 'ui.manageFolders'),
            LucideIcons.folder,
          ),
          if (onRestorePicker != null)
            MobileHeaderMenuItem(
              'restore-picker',
              tr(context, 'ui.collapseTheAvatarColumn'),
              LucideIcons.arrowLeftRight,
            ),
        ],
        child: Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: SkyColors.ink,
            shape: BoxShape.circle,
          ),
          child: const AppIcon(
            LucideIcons.squarePen,
            size: 22,
            color: socoBlue,
          ),
        ),
      ),
    ],
    body: !_showsInboxStories
        ? null
        : Column(
            children: [
              if (_tallScreen) SizedBox(height: 48, child: _travelRow()),
              Expanded(
                child: InboxStoriesStrip(
                  onOpen: () => _select(SocoTab.feed.index),
                ),
              ),
            ],
          ),
    search: MobileHeaderSearchPrompt(
      key: const ValueKey('header-search-open'),
      label: tr(context, 'home.searchChats'),
      onTap: _openMobileSearch,
    ),
  );

  Widget _notificationButton({Key? key, ButtonStyle? style}) => IconButton(
    key: key,
    tooltip: tr(context, 'home.notifications'),
    style: style,
    onPressed: _showNotifications,
    icon: ListenableBuilder(
      listenable: notificationStore,
      builder: (context, _) => Badge(
        key: const ValueKey('header-notification-badge'),
        isLabelVisible: notificationStore.unread > 0,
        label: Text(
          notificationStore.unread > 99 ? '99+' : '${notificationStore.unread}',
        ),
        backgroundColor: socoRed,
        child: const SocoIcon(SocoIconType.bell, size: 22),
      ),
    ),
  );

  Widget _expandedHeaderSearch() => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 240),
    curve: Curves.easeOut,
    builder: (context, progress, child) => Opacity(
      opacity: .45 + .55 * progress,
      child: Transform.translate(
        offset: Offset(14 * (1 - progress), 0),
        child: child,
      ),
    ),
    child: Row(
      children: [
        MobileSearchAction(
          key: const ValueKey('header-search-close'),
          back: true,
          onPressed: _closeMobileSearch,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: MobileHeaderSearchField(
            inputKey: const ValueKey('shell-global-search'),
            controller: searchController,
            focusNode: _headerSearchFocus,
            onChanged: (_) {},
            onSubmitted: _submitMobileSearch,
          ),
        ),
      ],
    ),
  );

  List<Widget> _marketHeaderActions() => [
    IconButton(
      key: const ValueKey('market-header-cart'),
      tooltip: tr(context, 'market.cart'),
      onPressed: () => _openMarketSection(MarketSection.cart),
      icon: const AppIcon(LucideIcons.shoppingCart),
    ),
    IconButton(
      key: const ValueKey('market-header-sell'),
      tooltip: tr(context, 'market.sell'),
      style: MobilePageHeader.actionStyle(context, primary: true),
      onPressed: () => _openMarketSection(MarketSection.sell),
      icon: const AppIcon(LucideIcons.plus),
    ),
  ];

  List<Widget> _headerActions() {
    final style = IconButton.styleFrom(
      foregroundColor: socoBlue,
      backgroundColor: Colors.transparent,
      hoverColor: socoSoftBlue,
      minimumSize: const Size.square(44),
      maximumSize: const Size.square(44),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
    final bell = _notificationButton(style: style);
    if (tab == SocoTab.feed) {
      return [
        IconButton(
          key: const ValueKey('feed-communities-toggle'),
          tooltip: tr(context, 'explore.communities'),
          style: style,
          onPressed: _toggleCommunities,
          icon: AppIcon(
            feedCommunitiesOpen ? LucideIcons.users : LucideIcons.users,
            size: 21,
          ),
        ),
        FeedRecoveryAction(api: widget.api, style: style),
        bell,
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: InkWell(
            key: const ValueKey('header-my-avatar'),
            onTap: () => _select(SocoTab.profile.index),
            borderRadius: BorderRadius.circular(50),
            child: UserAvatar(
              name: widget.api.user['displayName']?.toString() ?? '',
              username: widget.api.user['username']?.toString(),
              size: 32,
              fetchProfileImage: !widget.api.isDemo,
            ),
          ),
        ),
      ];
    }
    if (tab == SocoTab.contacts) {
      return [
        IconButton(
          tooltip: tr(context, 'contacts.addFriend'),
          style: style,
          onPressed: _openInvitations,
          icon: const SocoIcon(SocoIconType.plus, size: 21),
        ),
        bell,
      ];
    }
    if (tab == SocoTab.discover) return [bell];
    if (tab == SocoTab.profile) {
      return [
        IconButton(
          key: const ValueKey('profile-create-post'),
          tooltip: tr(context, 'ui.newPost'),
          style: style,
          onPressed: () {
            ref.read(mobileShellProvider.notifier).select(SocoTab.feed);
            _resetSearchScope();
            setState(() {
              feedCommunitiesOpen = false;
              createPostRequest++;
            });
          },
          icon: const AppIcon(LucideIcons.pencil, size: 20),
        ),
        bell,
        Padding(
          padding: const EdgeInsets.only(left: 2),
          child: InkWell(
            key: const ValueKey('header-my-avatar'),
            onTap: () {
              _resetSearchScope();
              setState(() => profileSettingsRequest++);
            },
            borderRadius: BorderRadius.circular(50),
            child: UserAvatar(
              name: widget.api.user['displayName']?.toString() ?? '',
              username: widget.api.user['username']?.toString(),
              size: 32,
              fetchProfileImage: !widget.api.isDemo,
            ),
          ),
        ),
      ];
    }
    return [
      IconButton(
        tooltip: tr(context, 'ui.scanQr'),
        style: style,
        onPressed: () => _showQr(initialScan: true),
        icon: const SocoIcon(SocoIconType.qr, size: 21),
      ),
      IconButton(
        key: const ValueKey('quick-create'),
        tooltip: tr(context, 'folderMove.create'),
        style: style,
        onPressed: _createChat,
        icon: const SocoIcon(SocoIconType.plus, size: 21),
      ),
      bell,
    ];
  }

  Widget _searchField({bool compact = false, bool autofocus = false}) {
    return SizedBox(
      height: compact ? 44 : 46,
      child: TextField(
        controller: searchController,
        autofocus: autofocus,
        onChanged: (_) {},
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: Padding(
            padding: const EdgeInsets.all(10),
            child: SocoIcon(SocoIconType.search, size: compact ? 21 : 22),
          ),
          suffixIcon: search.isEmpty
              ? null
              : IconButton(
                  tooltip: tr(context, 'common.clearSearch'),
                  onPressed: () {
                    searchController.clear();
                  },
                  icon: const AppIcon(LucideIcons.x, size: 18),
                ),
          contentPadding: EdgeInsets.zero,
          filled: true,
          fillColor: context.sovo.surface2,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(compact ? 22 : 16),
            borderSide: BorderSide(color: context.sovo.line),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(compact ? 22 : 16),
            borderSide: BorderSide(color: context.sovo.line),
          ),
        ),
      ),
    );
  }

  void _connectProfile(String username) {
    ref.read(mobileShellProvider.notifier).select(SocoTab.contacts);
    setState(() {
      connectionSearchRequest++;
      searchController.text = username;
      _mobileSearchOpen = true;
    });
  }

  void _showQr({bool initialScan = false}) {
    final user = widget.api.user;
    showProfileQr(
      context,
      username: user['username']?.toString() ?? '',
      displayName:
          user['displayName']?.toString() ?? user['username']?.toString() ?? '',
      initialScan: initialScan,
      onConnect: _connectProfile,
    );
  }

  @override
  void dispose() {
    outgoingPoll?.cancel();
    notificationPoll?.cancel();
    notificationRefresh?.cancel();
    notificationStore.dispose();
    _headerSearchFocus.dispose();
    searchController.removeListener(_searchTextChanged);
    searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(mobileShellProvider);
    ref.listen(realtimeRevisionProvider, (previous, next) {
      if (next.hasValue && next.value != previous?.value) {
        _scheduleNotificationRefresh();
        final type =
            ref.read(realtimeEventProvider).value?['type']?.toString() ?? '';
        if (type.contains('story')) ref.invalidate(storiesProvider);
      }
    });
    if (_lastChromeTab != tab || _lastConversationOpen != conversationOpen) {
      if (_lastChromeTab != null &&
          _lastChromeTab != tab &&
          _mobileSearchOpen &&
          search.isEmpty) {
        _mobileSearchOpen = false;
        _headerSearchFocus.unfocus();
      }
      _lastChromeTab = tab;
      _lastConversationOpen = conversationOpen;
      _scrollChrome.reset();
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth <= 760;
        final framed = !compact;
        final headerHeight = compact ? MobilePageHeader.height : 76.0;
        final chromeDuration =
            compact && !MediaQuery.disableAnimationsOf(context)
            ? const Duration(milliseconds: 540)
            : Duration.zero;
        const chromeCurve = Curves.easeInOutCubic;
        final handoffFeedDock =
            compact &&
            _usesCollapsibleFeedNavigation &&
            !_mobileSearchOpen &&
            chromeDuration != Duration.zero;
        final safeInsets = MediaQuery.viewPaddingOf(context);
        final navBottom = socoDockMargin(context);
        final navLeft = (16 - safeInsets.left).clamp(0.0, 16.0).toDouble();
        final navRight = (16 - safeInsets.right).clamp(0.0, 16.0).toDouble();
        final hideBottomNav =
            compact &&
            ((conversationOpen && tab == SocoTab.chat) ||
                (_profileFullscreen && tab == SocoTab.profile));
        return PopScope(
          // IA-007: Android back steps out of search, the open conversation
          // and secondary tabs before the system may close the app.
          canPop: _shellCanPop(compact),
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _handleShellBack(compact);
          },
          child: Scaffold(
            backgroundColor: compact ? context.sovo.bg : null,
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1440),
                  child: Container(
                    margin: framed ? const EdgeInsets.all(16) : EdgeInsets.zero,
                    // The phone nav paints its surface into the display insets.
                    clipBehavior: framed ? Clip.antiAlias : Clip.none,
                    decoration: BoxDecoration(
                      color: compact
                          ? context.sovo.bg
                          : _shellColor(Colors.white, SocoDarkColors.surface),
                      border: framed
                          ? Border.all(
                              color: _shellColor(socoLine, SocoDarkColors.line),
                            )
                          : null,
                      borderRadius: framed
                          ? BorderRadius.circular(22)
                          : BorderRadius.zero,
                      boxShadow: framed
                          ? const [
                              BoxShadow(
                                color: Color(0x12213882),
                                blurRadius: 34,
                                offset: Offset(0, 12),
                              ),
                            ]
                          : null,
                    ),
                    child: Stack(
                      children: [
                        Column(
                          children: [
                            if (_showsHeader &&
                                (!compact || tab == SocoTab.market))
                              _headerSlot(
                                height: headerHeight,
                                compact: compact,
                                child: _header(compact),
                              ),
                            Expanded(
                              child: NotificationListener<ScrollNotification>(
                                onNotification: (notification) {
                                  if (compact &&
                                      tab != SocoTab.chat &&
                                      !(tab == SocoTab.profile &&
                                          _profileFullscreen) &&
                                      notification.depth == 0) {
                                    _onMobileScroll(notification);
                                  }
                                  return false;
                                },
                                child: Listener(
                                  onPointerSignal:
                                      compact && _usesCollapsibleFeedNavigation
                                      ? _onFeedPointerSignal
                                      : null,
                                  child: KeyedSubtree(
                                    key: contentKey,
                                    child: SocoNavClearance(
                                      bottom: compact && !hideBottomNav
                                          ? SocoBottomNavigationBar.height
                                          : 0,
                                      child: _screens(compact),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (!compact && !hideBottomNav) _bottomNavigation(),
                          ],
                        ),
                        if (!compact &&
                            !_liveInterpretationOpen &&
                            tab != SocoTab.profile &&
                            !(tab == SocoTab.discover &&
                                _exploreInterpretationSelected))
                          Positioned(
                            right: 16,
                            bottom: 88,
                            child: FloatingActionButton.small(
                              key: const ValueKey(
                                'global-interpretation-shortcut',
                              ),
                              heroTag: null,
                              shape: const CircleBorder(),
                              tooltip: tr(context, 'calls.ambientTab'),
                              onPressed: _openInterpretation,
                              child: const AppIcon(LucideIcons.languages),
                            ),
                          ),
                        // Draggable live-interpretation button on phones. It
                        // settles on a side edge, slides away while the user
                        // scrolls down to read, and stays off Profile and open
                        // chats so it never covers a conversation.
                        if (compact &&
                            !_liveInterpretationOpen &&
                            tab != SocoTab.profile &&
                            !(tab == SocoTab.chat && conversationOpen) &&
                            !(tab == SocoTab.discover &&
                                _exploreInterpretationSelected))
                          Positioned.fill(
                            child: InterpretationShortcut(
                              topInset: headerHeight,
                              bottomInset: SocoBottomNavigationBar.height + 4,
                              position: _shortcutPosition,
                              onMoved: (point) =>
                                  setState(() => _shortcutPosition = point),
                              onPressed: _openInterpretation,
                              tooltip: tr(context, 'calls.ambientTab'),
                              tucked: _chromeHidden && !_mobileSearchOpen,
                            ),
                          ),
                        if (compact &&
                            _usesCollapsibleFeedNavigation &&
                            !handoffFeedDock &&
                            _chromeHidden &&
                            !_mobileSearchOpen)
                          Positioned(
                            key: const ValueKey('collapsed-navigation-slot'),
                            bottom: navBottom,
                            left: navLeft,
                            right: navRight,
                            child: Center(
                              child: SocoCollapsedFeedNavigation(
                                key: const ValueKey(
                                  'feed-collapsed-navigation',
                                ),
                                onExpand: () {
                                  if (_scrollChrome.reveal()) setState(() {});
                                },
                              ),
                            ),
                          ),
                        // Fades the page out under the dock so rows passing
                        // beneath it read as scrolling content, not as a bar
                        // stuck below the navigation.
                        if (compact && !hideBottomNav)
                          Positioned(
                            key: const ValueKey('floating-navigation-scrim'),
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: SocoBottomNavigationBar.height / 2,
                            child: IgnorePointer(
                              child: AnimatedOpacity(
                                duration: chromeDuration,
                                curve: chromeCurve,
                                opacity: _chromeHidden ? 0 : 1,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      stops: const [0, 0.55],
                                      colors: [
                                        _shellColor(
                                          Colors.white,
                                          SocoDarkColors.surface,
                                        ).withValues(alpha: 0),
                                        _shellColor(
                                          Colors.white,
                                          SocoDarkColors.surface,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        // Share scroll visibility with the header without resizing content.
                        if (compact && !hideBottomNav)
                          Positioned(
                            // Keyed so toggling the shortcut button above never
                            // re-pairs this slot and resets the nav animation.
                            key: const ValueKey('floating-navigation'),
                            bottom: 0,
                            left: 0,
                            right: 0,
                            height: SocoBottomNavigationBar.height,
                            child: handoffFeedDock
                                ? SocoFeedDockHandoff(
                                    collapsed: _chromeHidden,
                                    travel: SocoBottomNavigationBar.height + 24,
                                    pillBottom: navBottom,
                                    dock: _bottomNavigation(bleed: safeInsets),
                                    onExpand: () {
                                      if (_scrollChrome.reveal()) {
                                        setState(() {});
                                      }
                                    },
                                  )
                                : IgnorePointer(
                                    ignoring: _chromeHidden,
                                    child: AnimatedSlide(
                                      duration: chromeDuration,
                                      curve: chromeCurve,
                                      offset: _chromeHidden
                                          ? const Offset(
                                              0,
                                              1 +
                                                  24 /
                                                      SocoBottomNavigationBar
                                                          .height,
                                            )
                                          : Offset.zero,
                                      child: AnimatedOpacity(
                                        duration: chromeDuration,
                                        curve: chromeCurve,
                                        opacity: _chromeHidden ? 0 : 1,
                                        child: ExcludeSemantics(
                                          excluding: _chromeHidden,
                                          child: _bottomNavigation(
                                            bleed: safeInsets,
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
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _bottomNavigation({EdgeInsets bleed = EdgeInsets.zero}) {
    final user = widget.api.user;
    final username = user['username']?.toString() ?? '';
    final displayName = user['displayName']?.toString() ?? username;
    return SocoBottomNavigationBar(
      key: _compactDockContentKey,
      bleed: bleed,
      selected: tab,
      unreadTotal: unreadTotal,
      username: username,
      displayName: displayName,
      avatarUrl: user['avatarUrl']?.toString(),
      onSelected: (destination) => _select(destination.index),
    );
  }
}
