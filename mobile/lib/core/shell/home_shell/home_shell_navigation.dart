part of '../../../home_shell.dart';

/// Search, scrolling chrome and moving between tabs.
extension _ShellNavigation on HomeShellState {
  bool get _foreground =>
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void _startForegroundPolling() {
    if (!_foreground || outgoingPoll != null) return;
    outgoingPoll = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _drainOutgoing(),
    );
    notificationPoll = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _scheduleNotificationRefresh(),
    );
    _drainOutgoing();
  }

  void _stopForegroundPolling() {
    outgoingPoll?.cancel();
    notificationPoll?.cancel();
    notificationRefresh?.cancel();
    outgoingPoll = null;
    notificationPoll = null;
    notificationRefresh = null;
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
    if (!mounted || !_foreground) return;
    notificationRefresh?.cancel();
    notificationRefresh = Timer(const Duration(milliseconds: 150), () {
      if (mounted && _foreground) unawaited(notificationStore.refresh());
    });
  }

  void _searchTextChanged() {
    if (search == _lastSearchText) return;
    _lastSearchText = search;
    if (mounted) _rebuild(() {});
  }

  void _openMobileSearch() {
    if (!mounted) return;
    _scrollChrome.reveal();
    _rebuild(() => _mobileSearchOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _mobileSearchOpen) _headerSearchFocus.requestFocus();
    });
  }

  void _closeMobileSearch({bool clear = true}) {
    _headerSearchFocus.unfocus();
    _rebuild(() {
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
        // The search page closes itself before calling these handlers.
        builder: (_) => GlobalSearchScreen(
          api: widget.api,
          initialQuery: query,
          onOpenConversation: _openChat,
          onOpenFeedPost: openFeedPost,
        ),
      ),
    );
  }

  void _resetSearchScope() {
    if (search.isNotEmpty || _mobileSearchOpen) _closeMobileSearch();
  }

  void _toggleCommunities() {
    _resetSearchScope();
    _rebuild(() => feedCommunitiesOpen = !feedCommunitiesOpen);
  }

  // Controls scroll-driven visibility of both navigation bars.
  bool get _hideChromeOnScroll => true;

  bool get _chromeHidden =>
      _hideChromeOnScroll &&
      _scrollChrome.hidden &&
      !(tab == SocoTab.chat && _topicPickerOpen);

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
      // A scroll that comes to rest at the top brings the header back.
      ScrollEndNotification() => 0.0,
      _ => null,
    };
    if (delta == null) return;
    final isUserDrag = switch (notification) {
      ScrollUpdateNotification update => update.dragDetails != null,
      OverscrollNotification overscroll => overscroll.dragDetails != null,
      _ => false,
    };
    final metrics = notification.metrics;
    // Remember the list that scrolled, so the back-to-top arrow and the
    // reverse-gesture check use the page the user is actually reading.
    final scrolled = notification.context;
    final position = scrolled == null
        ? null
        : Scrollable.maybeOf(scrolled)?.position;
    if (position != null) _scrollTargets[tab] = position;
    // Every tab, the feed included, hides and reveals the header the same way.
    if (_scrollChrome.update(
      offset: metrics.pixels - metrics.minScrollExtent,
      scrollRange: metrics.maxScrollExtent - metrics.minScrollExtent,
      delta: delta,
      isUserDrag: isUserDrag,
      isChat: tab == SocoTab.chat || tab == SocoTab.contacts,
      // The feed's tall story header waits a little longer before hiding.
      hideOffset: tab == SocoTab.feed ? 48 : null,
      source: source,
    )) {
      // Scroll notifications arrive during layout; rebuild after this frame.
      if (_chromeFramePending) return;
      _chromeFramePending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _chromeFramePending = false;
        if (mounted) _rebuild(() {});
      });
    }
  }

  // A genuine reverse finger drag or upward wheel/trackpad event can occur
  // while the inbox is clamped at its top, producing no scroll notification.
  // Reveal the header there, but never in the middle of the list.
  void _revealMobileChrome() {
    if (!_hideChromeOnScroll ||
        !mounted ||
        (tab != SocoTab.contacts &&
            (tab != SocoTab.chat || conversationOpen)) ||
        !_atTop(tab)) {
      return;
    }
    if (_scrollChrome.reveal()) _rebuild(() {});
  }

  bool _atTop(SocoTab page) {
    final position = _scrollTargets[page];
    if (position == null || !position.hasPixels) return true;
    return position.pixels <= position.minScrollExtent + 1;
  }

  void _backToTop() {
    _scrollChrome.reveal();
    if (tab == SocoTab.feed) {
      _rebuild(() => feedTopRequest++);
      return;
    }
    _rebuild(() {});
    final position = _scrollTargets[tab];
    if (position == null || !position.hasPixels) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      position.jumpTo(position.minScrollExtent);
    } else {
      position.animateTo(
        position.minScrollExtent,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _select(int index) {
    final destination = SocoTab.values[index];
    // IA-006: only a second tap on Chat returns to the inbox. Switching from
    // another tab keeps the open conversation and its scroll position.
    final reselectedChat = destination == SocoTab.chat && tab == SocoTab.chat;
    // IA-007: light selection feedback when the destination changes.
    if (destination != tab) unawaited(HapticFeedback.selectionClick());
    // People may have been blocked or renamed on another tab.
    if (destination == SocoTab.chat && tab != SocoTab.chat) {
      ref.invalidate(frequentContactsProvider);
    }
    ref.read(mobileShellProvider.notifier).select(destination);
    _rebuild(() {
      _mobileSearchOpen = false;
      _headerSearchFocus.unfocus();
      searchController.clear();
      if (reselectedChat) chatHomeRequest++;
      if (destination == SocoTab.profile) profileVisitRequest++;
    });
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
      if (compact && conversationOpen) _rebuild(() => chatHomeRequest++);
      return;
    }
    // The market opens from Khám phá, so back returns there first.
    _select(
      tab == SocoTab.market ? SocoTab.discover.index : SocoTab.chat.index,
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
    _rebuild(() => _liveInterpretationOpen = true);
    try {
      await showLiveInterpretation(
        context,
        widget.api,
        initialTarget: preferred == null || preferred.isEmpty
            ? 'vi'
            : preferred,
      );
    } finally {
      if (mounted) _rebuild(() => _liveInterpretationOpen = false);
    }
  }

  void _openChat(Json room) {
    if (!mounted) return;
    ref.read(mobileShellProvider.notifier).openConversation();
    _rebuild(() {
      requestedConversation = room;
      openConversationRequest++;
      _mobileSearchOpen = false;
      _headerSearchFocus.unfocus();
      searchController.clear();
    });
  }

  void _openInvitations() {
    ref.read(mobileShellProvider.notifier).select(SocoTab.contacts);
    _resetSearchScope();
    _rebuild(() => newFriendRequest++);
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
    _rebuild(() => createChatRequest++);
  }

  /// The opened search box keeps the label of the box that was tapped.
  String get _headerSearchHint => switch (tab) {
    SocoTab.chat => tr(context, 'home.searchChats'),
    SocoTab.contacts => tr(context, 'contacts.searchFriends'),
    SocoTab.feed => tr(context, 'ui.searchAuthorsOrPosts'),
    SocoTab.market => tr(context, 'ui.searchProducts'),
    SocoTab.discover => tr(context, 'explore.searchHint'),
    SocoTab.profile => tr(context, 'common.search'),
  };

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
}
