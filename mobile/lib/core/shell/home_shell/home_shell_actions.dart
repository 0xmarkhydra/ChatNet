part of '../../../home_shell.dart';

/// Header actions, search field and bottom navigation.
extension _ShellActions on HomeShellState {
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
        child: const SocoIcon(SocoIconType.bell, size: SocoTokens.iconMd),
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
            hintText: _headerSearchHint,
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
      icon: const AppIcon(LucideIcons.shoppingCart, size: SocoTokens.iconMd),
    ),
    IconButton(
      key: const ValueKey('market-header-sell'),
      tooltip: tr(context, 'market.sell'),
      style: MobilePageHeader.actionStyle(context, primary: true),
      onPressed: () => _openMarketSection(MarketSection.sell),
      icon: const AppIcon(LucideIcons.plus, size: SocoTokens.iconMd),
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
            _rebuild(() {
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
              _rebuild(() => profileSettingsRequest++);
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
    _rebuild(() {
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
