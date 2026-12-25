part of '../../../home_shell.dart';

/// Tab screens and their headers.
extension _ShellScreens on HomeShellState {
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
              _rebuild(() {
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
              _rebuild(() => profileSettingsRequest++);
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
            scrollTopRequest: feedTopRequest,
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
                _rebuild(() {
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
              _rebuild(() {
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
            onOpenInterpretation: _openInterpretation,
            interpretationBottomInset: compact
                ? SocoBottomNavigationBar.height
                : 0,
            onCategoryChanged: (category) {
              if (mounted) {
                _rebuild(
                  () => _exploreInterpretationSelected =
                      category == ExploreCategory.interpretation,
                );
              }
            },
            onOpenConversation: _openChat,
            onViewPosts: () => _select(SocoTab.feed.index),
            onOpenMarket: () => _select(SocoTab.market.index),
            onSearchScopeChanged: _resetSearchScope,
            onOpenPost: openFeedPost,
          ),
        ),
      ],
    );
  }

  void _openMarketSection(MarketSection value) => _rebuild(() {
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
        : (stories == null
                  ? MobilePageHeader.shortScene
                  : MobilePageHeader.tabScene) +
              MobilePageHeader.searchRow,
    child: MobilePageHeader(
      title: tr(context, 'nav.feed'),
      scene: SkyScene.feed,
      sceneHeight: stories == null
          ? MobilePageHeader.shortScene
          : MobilePageHeader.tabScene,
      expandedSearch: tab == SocoTab.feed && _mobileSearchOpen
          ? _expandedHeaderSearch()
          : null,
      actions: _feedSceneActions(),
      body: stories,
      search: MobileHeaderSearchPrompt(
        key: const ValueKey('header-search-open'),
        label: tr(context, 'ui.searchAuthorsOrPosts'),
        onTap: _openMobileSearch,
      ),
    ),
  );

  List<Widget> _feedSceneActions() => [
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
      onPressed: () => _rebuild(() {
        feedCommunitiesOpen = false;
        createPostRequest++;
      }),
      icon: const AppIcon(LucideIcons.squarePen, size: 22),
    ),
  ];

  /// Very short screens keep the room for the conversation list.
  bool get _showsInboxStories => MobilePageHeader.fitsTabScene(context);

  double get _inboxSceneHeight => _showsInboxStories
      ? MobilePageHeader.tabScene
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
              _rebuild(() => createFolderRequest++);
            case 'folders':
              _rebuild(() => folderMenuRequest++);
            case 'restore-picker':
              onRestorePicker?.call();
            case 'qr':
              _showQr(initialScan: true);
            case 'notifications':
              _showNotifications();
            case 'settings':
              _select(SocoTab.profile.index);
              _resetSearchScope();
              _rebuild(() => profileSettingsRequest++);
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
        : Center(
            child: InboxStoriesStrip(onOpen: () => _select(SocoTab.feed.index)),
          ),
    search: MobileHeaderSearchPrompt(
      key: const ValueKey('header-search-open'),
      label: tr(context, 'home.searchChats'),
      onTap: _openMobileSearch,
    ),
  );
}
