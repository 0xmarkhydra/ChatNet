import 'package:soco/core/theme/sovo_colors.dart';

import 'dart:async';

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
import 'presentation/soco_bottom_navigation.dart';
import 'core/widgets/soco_nav_clearance.dart';

import 'api.dart';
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

part 'core/shell/home_shell/home_shell_navigation.dart';
part 'core/shell/home_shell/home_shell_screens.dart';
part 'core/shell/home_shell/home_shell_actions.dart';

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
  /// Part files extend this state; they rebuild through here because
  /// setState is protected.
  void _rebuild(VoidCallback fn) => setState(fn);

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

  String get search => searchController.text;
  String _lastSearchText = '';

  bool _mobileSearchOpen = false;
  bool _profileFullscreen = false;
  final _headerSearchFocus = FocusNode();

  Json? requestedConversation;
  int openConversationRequest = 0;
  int createChatRequest = 0;
  int folderMenuRequest = 0;
  int createFolderRequest = 0;
  int chatHomeRequest = 0;
  int createPostRequest = 0;
  int feedTopRequest = 0;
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

  SocoTab? _lastChromeTab;
  bool _lastConversationOpen = false;
  bool _chromeFramePending = false;
  // The compact dock moves between wrappers when changing tabs. Keep the
  // same navigation element so its active-tab animation can continue.
  final _compactDockContentKey = GlobalKey(debugLabel: 'compact-dock-content');
  late final TextEditingController searchController = TextEditingController();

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

  MarketSection _marketSection = MarketSection.products;
  int _marketRequest = 0;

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
        final safeInsets = MediaQuery.viewPaddingOf(context);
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
                        // While the feed is read with the bars away, a small
                        // arrow takes the reader back to the top and brings
                        // the navigation back with it.
                        if (compact && tab == SocoTab.feed && !hideBottomNav)
                          Positioned(
                            key: const ValueKey('feed-back-to-top-slot'),
                            // A corner, so it never covers centred content
                            // such as "Tải thêm" at the end of the list.
                            right: 16 + MediaQuery.viewPaddingOf(context).right,
                            bottom: socoDockMargin(context) + 8,
                            child: _FeedBackToTop(
                              visible: _chromeHidden && !_mobileSearchOpen,
                              duration: chromeDuration,
                              onPressed: () {
                                _scrollChrome.reveal();
                                setState(() => feedTopRequest++);
                              },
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
                            child: IgnorePointer(
                              ignoring: _chromeHidden,
                              child: AnimatedSlide(
                                duration: chromeDuration,
                                curve: chromeCurve,
                                offset: _chromeHidden
                                    ? const Offset(
                                        0,
                                        1 + 24 / SocoBottomNavigationBar.height,
                                      )
                                    : Offset.zero,
                                child: AnimatedOpacity(
                                  duration: chromeDuration,
                                  curve: chromeCurve,
                                  opacity: _chromeHidden ? 0 : 1,
                                  child: ExcludeSemantics(
                                    excluding: _chromeHidden,
                                    child: _bottomNavigation(bleed: safeInsets),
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
}

/// A small round arrow that appears while the feed is read with the bars
/// away. Tapping it goes back to the top of the feed and returns the bars.
class _FeedBackToTop extends StatelessWidget {
  const _FeedBackToTop({
    required this.visible,
    required this.duration,
    required this.onPressed,
  });

  final bool visible;
  final Duration duration;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.sovo;
    return IgnorePointer(
      ignoring: !visible,
      child: ExcludeSemantics(
        excluding: !visible,
        child: AnimatedSlide(
          duration: duration,
          curve: Curves.easeOutCubic,
          offset: visible ? Offset.zero : const Offset(0, .6),
          child: AnimatedOpacity(
            duration: duration,
            curve: Curves.easeOutCubic,
            opacity: visible ? 1 : 0,
            child: Material(
              key: const ValueKey('feed-back-to-top'),
              color: c.surface,
              elevation: 3,
              shadowColor: c.elevatedShadow,
              shape: CircleBorder(side: BorderSide(color: c.line)),
              clipBehavior: Clip.antiAlias,
              child: IconButton(
                tooltip: tr(context, 'nav.backToTop'),
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                onPressed: onPressed,
                icon: AppIcon(LucideIcons.arrowUp, size: 22, color: c.primary),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
