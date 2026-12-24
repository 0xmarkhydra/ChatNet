import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/widgets/app_icon.dart';
import 'core/widgets/mobile_page_header.dart';
import 'presentation/mobile_shell_state.dart';
import 'presentation/mobile_header_search.dart';
import 'presentation/mobile_header_menu.dart';
import 'presentation/mobile_scroll_chrome.dart';
import 'features/interpretation/presentation/interpretation_screen.dart';
import 'features/interpretation/presentation/interpretation_shortcut.dart';
import 'features/feed/presentation/widgets/soco_collapsed_feed_navigation.dart';
import 'presentation/soco_bottom_navigation.dart';
import 'presentation/soco_nav_clearance.dart';

import 'api.dart';
import 'features/profile/presentation/travel_passport_summary_screen.dart';
import 'core/theme/soco_dark_theme.dart';
import 'data/chat_local_state.dart';
import 'chat_screen.dart';
import 'localization.dart';
import 'contacts_screen.dart';
import 'explore_screen.dart';
import 'feed_screen.dart';

import 'package:soco/features/market/market.dart';

import 'features/profile/profile.dart'
    show TravelScreen, ActiveTrip, loadActiveTrip, openTravelTrip;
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
  int get unreadTotal => ref.read(mobileShellProvider).unreadTotal;
  late NotificationStore notificationStore;
  Timer? notificationPoll;
  Timer? outgoingPoll;
  Timer? notificationRefresh;
  @override
  void initState() {
    super.initState();
    searchController.addListener(_searchTextChanged);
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
    // Trips are edited from Hành trình and Hồ sơ; refresh the banner after.
    if (destination == SocoTab.travel || destination == SocoTab.profile) {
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

  /// Trip in progress; the Travel Mode banner shows only while there is one.
  ActiveTrip? _activeTrip;
  int _activeTripLoad = 0;

  Future<void> _loadActiveTrip() async {
    final load = ++_activeTripLoad;
    final generation = widget.api.generation;
    ActiveTrip? trip;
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

  /// Travel tools. The destination comes from the trip in progress, so there
  /// is nothing to type here any more.
  Future<void> _travelMode() async {
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(tr(context, 'travel.hub')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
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
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr(context, 'common.close')),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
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
    }
  }

  /// Shown only while a trip is in progress. Tapping opens the trip on today's
  /// plan; the trailing button keeps the travel tools (interpreter, explore,
  /// passport) one tap away.
  Widget _travelBanner(ActiveTrip trip) {
    // Text and icons sit on the brand gradient in both themes.
    const onBanner = Colors.white;
    final day = trip.day;
    final total = trip.total;
    final subtitle = day != null && total != null
        ? tr(
            context,
            'travel.today',
          ).replaceAll('{day}', '$day').replaceAll('{total}', '$total')
        : tr(context, 'travel.todayPlan');
    return Material(
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(16),
      child: Ink(
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [socoBlue, socoViolet]),
        ),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                key: const ValueKey('travel-mode'),
                onTap: () => _openActiveTrip(trip),
                child: SizedBox(
                  height: 50,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Row(
                      children: [
                        const AppIcon(
                          LucideIcons.plane,
                          color: onBanner,
                          size: 16,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                [
                                  tr(context, 'travel.mode'),
                                  if (trip.title.isNotEmpty) trip.title,
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: onBanner,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (MediaQuery.textScalerOf(context).scale(11) <
                                  15)
                                Text(
                                  subtitle,
                                  key: const ValueKey('travel-mode-today'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: onBanner,
                                    fontSize: 11,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: onBanner.withValues(alpha: .18),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            child: Text(
                              tr(context, 'travel.open'),
                              style: const TextStyle(
                                color: onBanner,
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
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
            IconButton(
              key: const ValueKey('travel-mode-tools'),
              tooltip: tr(context, 'travel.hub'),
              onPressed: _travelMode,
              icon: const AppIcon(
                LucideIcons.ellipsisVertical,
                color: onBanner,
                size: 18,
              ),
            ),
          ],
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
    SocoTab.contacts => 'Tên, @username hoặc email',
    SocoTab.feed => 'Tìm tác giả hoặc nội dung bài viết',
    SocoTab.market => 'Tìm sản phẩm',
    SocoTab.discover => 'Tìm địa điểm quanh đây',
    SocoTab.profile => '',
    SocoTab.travel => '',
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
            api: widget.api,
            query: tab == SocoTab.chat ? search : '',
            visible: tab == SocoTab.chat,
            requestedConversation: requestedConversation,
            openConversationRequest: openConversationRequest,
            createRequest: createChatRequest,
            folderMenuRequest: folderMenuRequest,
            createFolderRequest: createFolderRequest,
            mobileChromeHidden: _chromeHidden && !_mobileSearchOpen,
            onOpenStories: compact ? () => _select(SocoTab.feed.index) : null,
            mobileInboxHeaderBuilder: compact
                ? (restorePicker) =>
                      _inboxHeader(onRestorePicker: restorePicker)
                : null,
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
                ? kSocoDockHeight + socoDockMargin(context)
                : 0,
            onOpenConversation: _openChat,
            onViewPosts: () => _select(SocoTab.feed.index),
            onOpenMarket: () => _select(SocoTab.market.index),
            onSearchRequested: _openMobileSearch,
            onSearchScopeChanged: _resetSearchScope,
            onOpenPost: openFeedPost,
          ),
        ),
        _cachedScreen(
          SocoTab.travel,
          compact,
          () => Builder(
            // Keeps the page clear of the floating dock.
            builder: (context) => Padding(
              padding: EdgeInsets.only(
                bottom: SocoNavClearance.dockOf(context),
              ),
              child: TravelScreen(
                key: const ValueKey('travel'),
                api: widget.api,
                onOpenPost: openFeedPost,
              ),
            ),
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
      final market = tab == SocoTab.market;
      return MobilePageHeader(
        title: tr(context, market ? 'explore.marketTitle' : 'nav.feed'),
        expandedSearch: _mobileSearchOpen ? _expandedHeaderSearch() : null,
        actions: market
            ? _marketHeaderActions()
            : _headerActions(compact: true),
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
            style: TextStyle(fontSize: 23, fontWeight: FontWeight.w900),
          ),
          if (hint.isNotEmpty) ...[
            const SizedBox(width: 26),
            Expanded(child: _searchField()),
          ],
          const Spacer(),
          if (!_floatingInterpretationTab)
            _interpretationHeaderButton(
              style: IconButton.styleFrom(
                foregroundColor: socoBlue,
                hoverColor: socoSoftBlue,
                minimumSize: const Size.square(44),
                maximumSize: const Size.square(44),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ..._headerActions(),
        ],
      ),
    );
  }

  Widget _inboxHeader({VoidCallback? onRestorePicker}) => MobilePageHeader(
    title: tr(context, 'nav.chat'),
    expandedSearch: tab == SocoTab.chat && _mobileSearchOpen
        ? _expandedHeaderSearch()
        : null,
    actions: [
      _headerSearchButton(),
      _contactsButton(),
      _notificationButton(key: const ValueKey('header-notifications')),
      MobileHeaderMenu(
        key: ValueKey('mobile-chat-menu'),
        tooltip: tr(context, 'chat.menu'),
        title: 'Tùy chọn hội thoại',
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
          const MobileHeaderMenuItem(
            'create',
            'Tạo mới',
            LucideIcons.messageSquarePlus,
            key: ValueKey('quick-create'),
          ),
          const MobileHeaderMenuItem(
            'folder-create',
            'Tạo thư mục',
            Icons.create_new_folder_outlined,
          ),
          const MobileHeaderMenuItem(
            'folders',
            'Quản lý thư mục',
            Icons.folder_outlined,
          ),
          if (onRestorePicker != null)
            const MobileHeaderMenuItem(
              'restore-picker',
              'Thu gọn cột avatar',
              Icons.swap_horiz_rounded,
            ),
        ],
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: socoBlue,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const AppIcon(
            LucideIcons.squarePen,
            size: 19,
            color: Colors.white,
          ),
        ),
      ),
    ],
    banner: _activeTrip != null && MediaQuery.sizeOf(context).height >= 680
        ? _travelBanner(_activeTrip!)
        : null,
  );

  Widget _contactsButton({ButtonStyle? style}) => IconButton(
    key: const ValueKey('header-contacts'),
    tooltip: tr(context, 'nav.contactsTab'),
    style: style,
    onPressed: () => _select(SocoTab.contacts.index),
    icon: const SocoIcon(SocoIconType.contacts, size: 20),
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
        // Role pair, so the count keeps AA contrast in light and dark.
        backgroundColor: context.sovo.primary,
        textColor: context.sovo.onPrimary,
        child: const SocoIcon(SocoIconType.bell, size: 20),
      ),
    ),
  );

  Widget _expandedHeaderSearch() => MobileExpandedHeaderSearch(
    inputKey: const ValueKey('shell-global-search'),
    controller: searchController,
    focusNode: _headerSearchFocus,
    onClose: _closeMobileSearch,
    onSubmitted: _submitMobileSearch,
  );

  Widget _headerSearchButton() => MobileHeaderSearchButton(
    key: const ValueKey('header-search-open'),
    onPressed: _openMobileSearch,
  );

  /// The floating interpreter button covers content, so it only floats over
  /// the inbox and the feed, where conversations happen.
  bool get _floatingInterpretationTab =>
      tab == SocoTab.chat || tab == SocoTab.feed;

  /// Header entry to the interpreter for pages without the floating button.
  Widget _interpretationHeaderButton({ButtonStyle? style}) => IconButton(
    key: const ValueKey('header-interpretation'),
    tooltip: tr(context, 'calls.ambientTab'),
    style: style,
    onPressed: _openInterpretation,
    icon: const AppIcon(LucideIcons.languages),
  );

  List<Widget> _marketHeaderActions() => [
    MobileHeaderSearchButton(
      key: const ValueKey('market-header-search'),
      onPressed: _openMobileSearch,
    ),
    _interpretationHeaderButton(style: MobilePageHeader.actionStyle(context)),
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

  List<Widget> _headerActions({bool compact = false}) {
    final style = compact
        ? MobilePageHeader.actionStyle(context)
        : IconButton.styleFrom(
            foregroundColor: socoBlue,
            backgroundColor: Colors.transparent,
            hoverColor: socoSoftBlue,
            minimumSize: const Size.square(44),
            maximumSize: const Size.square(44),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          );
    final bell = _notificationButton(style: style);
    if (compact && tab == SocoTab.feed) {
      return [
        _headerSearchButton(),
        IconButton(
          key: const ValueKey('feed-communities-toggle'),
          style: style,
          onPressed: _toggleCommunities,
          icon: Icon(
            feedCommunitiesOpen ? Icons.groups_rounded : Icons.groups_outlined,
            size: 21,
          ),
          tooltip: tr(context, 'feed.communities'),
        ),
        if (FeedRecoveryAccess.available(widget.api))
          FeedRecoveryAction(api: widget.api, style: style),
        bell,
      ];
    }
    if (tab == SocoTab.feed) {
      return [
        IconButton(
          key: const ValueKey('feed-communities-toggle'),
          tooltip: 'Cộng đồng',
          style: style,
          onPressed: _toggleCommunities,
          icon: Icon(
            feedCommunitiesOpen ? Icons.groups_rounded : Icons.groups_outlined,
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
          tooltip: 'Thêm bạn',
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
          tooltip: 'Đăng bài',
          style: style,
          onPressed: () {
            ref.read(mobileShellProvider.notifier).select(SocoTab.feed);
            _resetSearchScope();
            setState(() {
              feedCommunitiesOpen = false;
              createPostRequest++;
            });
          },
          icon: const Icon(Icons.edit_outlined, size: 20),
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
        tooltip: 'Quét QR',
        style: style,
        onPressed: () => _showQr(initialScan: true),
        icon: const SocoIcon(SocoIconType.qr, size: 21),
      ),
      IconButton(
        key: const ValueKey('quick-create'),
        tooltip: 'Tạo mới',
        style: style,
        onPressed: _createChat,
        icon: const SocoIcon(SocoIconType.plus, size: 21),
      ),
      if (tab == SocoTab.chat) _contactsButton(style: style),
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
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
          contentPadding: EdgeInsets.zero,
          filled: true,
          fillColor: const Color(0xFFF4F6FC),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(compact ? 22 : 16),
            borderSide: const BorderSide(color: Color(0xFFE7ECF7)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(compact ? 22 : 16),
            borderSide: const BorderSide(color: Color(0xFFE7ECF7)),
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
        final headerHeight = !compact ? 76.0 : MobilePageHeader.height;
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
            compact && conversationOpen && tab == SocoTab.chat;
        return PopScope(
          // IA-007: Android back steps out of search, the open conversation
          // and secondary tabs before the system may close the app.
          canPop: _shellCanPop(compact),
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _handleShellBack(compact);
          },
          child: Scaffold(
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1440),
                  child: Container(
                    margin: framed ? const EdgeInsets.all(16) : EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: _shellColor(Colors.white, SocoDarkColors.surface),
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
                                tab != SocoTab.travel &&
                                (!compact ||
                                    tab == SocoTab.feed ||
                                    tab == SocoTab.market))
                              AnimatedContainer(
                                key: const ValueKey('mobile-header-slot'),
                                duration: chromeDuration,
                                curve: chromeCurve,
                                height: compact
                                    ? (_chromeHidden && !_mobileSearchOpen
                                          ? 0
                                          : headerHeight)
                                    : headerHeight,
                                child: ClipRect(
                                  child: OverflowBox(
                                    alignment: Alignment.bottomCenter,
                                    minHeight: headerHeight,
                                    maxHeight: headerHeight,
                                    child: IgnorePointer(
                                      ignoring:
                                          compact &&
                                          _chromeHidden &&
                                          !_mobileSearchOpen,
                                      child: AnimatedOpacity(
                                        duration: chromeDuration,
                                        curve: chromeCurve,
                                        opacity:
                                            compact &&
                                                _chromeHidden &&
                                                !_mobileSearchOpen
                                            ? 0
                                            : 1,
                                        child: ExcludeSemantics(
                                          excluding:
                                              compact &&
                                              _chromeHidden &&
                                              !_mobileSearchOpen,
                                          child: _header(compact),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            Expanded(
                              child: NotificationListener<ScrollNotification>(
                                onNotification: (notification) {
                                  if (compact &&
                                      tab != SocoTab.chat &&
                                      tab != SocoTab.travel &&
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
                                          ? kSocoDockHeight + navBottom
                                          : 0,
                                      child: _screens(compact),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (!compact && !hideBottomNav)
                              _bottomNavigation(compact),
                          ],
                        ),
                        if (!compact &&
                            !_liveInterpretationOpen &&
                            _floatingInterpretationTab)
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
                        // settles on a side edge and slides away while the
                        // user scrolls down to read. It floats only over the
                        // inbox and the feed, never over an open conversation;
                        // other pages reach the interpreter from their header.
                        if (compact &&
                            !_liveInterpretationOpen &&
                            _floatingInterpretationTab &&
                            !(tab == SocoTab.chat && conversationOpen))
                          Positioned.fill(
                            child: InterpretationShortcut(
                              topInset: headerHeight,
                              bottomInset: navBottom + kSocoDockHeight + 4,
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
                            height: navBottom + kSocoDockHeight / 2,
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
                        // Keep the dock clear of physical display insets.
                        if (compact && !hideBottomNav)
                          Positioned(
                            // Keyed so toggling the shortcut button above never
                            // re-pairs this slot and resets the nav animation.
                            key: const ValueKey('floating-navigation'),
                            bottom: navBottom,
                            left: navLeft,
                            right: navRight,
                            height: kSocoDockHeight,
                            child: handoffFeedDock
                                ? SocoFeedDockHandoff(
                                    collapsed: _chromeHidden,
                                    travel: kSocoDockHeight + navBottom + 24,
                                    dock: _bottomNavigation(true),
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
                                          ? Offset(
                                              0,
                                              1 +
                                                  (navBottom + 24) /
                                                      kSocoDockHeight,
                                            )
                                          : Offset.zero,
                                      child: AnimatedOpacity(
                                        duration: chromeDuration,
                                        curve: chromeCurve,
                                        opacity: _chromeHidden ? 0 : 1,
                                        child: ExcludeSemantics(
                                          excluding: _chromeHidden,
                                          child: _bottomNavigation(true),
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

  Widget _bottomNavigation(bool compact) {
    final user = widget.api.user;
    final username = user['username']?.toString() ?? '';
    final displayName = user['displayName']?.toString() ?? username;
    return SocoBottomNavigationBar(
      key: compact ? _compactDockContentKey : null,
      compact: compact,
      selected: tab,
      unreadTotal: unreadTotal,
      username: username,
      displayName: displayName,
      avatarUrl: user['avatarUrl']?.toString(),
      onSelected: (destination) => _select(destination.index),
    );
  }
}
