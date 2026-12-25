part of '../../../../explore_screen.dart';

/// Map entry, compact header and result rows.
extension _ExploreCompact on _ExploreScreenState {
  void _openMap() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => Scaffold(
          body: SocoMapView(
            api: widget.api,
            onBack: () => Navigator.of(routeContext).pop(),
            onOpenList: () {
              Navigator.of(routeContext).pop();
              _select(ExploreCategory.recent);
            },
          ),
        ),
      ),
    );
  }

  /// The place lines give way while the user searches or opens a section.
  bool get _showsPlace =>
      category == ExploreCategory.all &&
      _query.isEmpty &&
      MobilePageHeader.fitsTabScene(context);

  Widget _compactHeader(bool showSearch) => MobilePageHeader(
    title: tr(context, 'nav.exploreTab'),
    scene: SkyScene.explore,
    sceneHeight: _sceneHeight,
    expandedSearch:
        widget.headerSearch ??
        (showSearch && _searchOnTop ? _topSearch() : null),
    leading: widget.onBack == null
        ? null
        : IconButton(
            key: const ValueKey('explore-back'),
            tooltip: tr(context, 'ui.back'),
            onPressed: widget.onBack,
            icon: const AppIcon(LucideIcons.arrowLeft),
          ),
    actions: [_mapButton()],
    body: Padding(
      padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_showsPlace)
            SizedBox(
              height: 102,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.destination.isEmpty
                        ? tr(context, 'travel.explore')
                        : widget.destination,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: SkyColors.ink,
                      fontSize: SocoTokens.titleLg,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (widget.destination.isNotEmpty) ...[
                    const SizedBox(height: SocoTokens.space1),
                    GlassPill(
                      tr(context, 'travel.modeOn'),
                      icon: LucideIcons.plane,
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    ),
    search: showSearch && !_searchOnTop
        ? KeyedSubtree(
            key: const ValueKey('explore-search-slot'),
            child: _searchField(),
          )
        : null,
  );

  /// The search box on the header's top row, with a back action, as on the
  /// Chat, Contacts and Feed tabs.
  Widget _topSearch() => Row(
    children: [
      MobileSearchAction(
        key: const ValueKey('explore-search-close'),
        back: true,
        onPressed: _closeSearch,
      ),
      const SizedBox(width: 6),
      Expanded(child: _searchField()),
    ],
  );

  /// Scene height without the search row.
  double get _sceneHeight =>
      _showsPlace ? MobilePageHeader.tabScene : MobilePageHeader.shortScene;

  Widget _mapButton() {
    final label = tr(context, 'map.openMap');
    const ink = SovoHues.blue700;
    // Narrow phones keep the icon only, so the title stays readable.
    if (MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(10) > 12) {
      return IconButton(
        key: const ValueKey('explore-map'),
        tooltip: label,
        style: skyButtonStyle(solid: true),
        onPressed: _openMap,
        icon: const AppIcon(LucideIcons.map, size: 22),
      );
    }
    return FilledButton.icon(
      key: const ValueKey('explore-map'),
      onPressed: _openMap,
      style: FilledButton.styleFrom(
        backgroundColor: SkyColors.ink,
        foregroundColor: ink,
        minimumSize: const Size(0, SocoTokens.touch),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontFamily: 'Be Vietnam Pro',
          fontSize: SocoTokens.body,
          fontWeight: FontWeight.w600,
        ),
      ),
      icon: const AppIcon(LucideIcons.map, color: ink),
      label: Text(label),
    );
  }

  BoxDecoration get _card => BoxDecoration(
    color: context.sovo.surface,
    borderRadius: BorderRadius.circular(20),
    border: Border.all(color: context.sovo.line),
  );

  String _personSubtitle(String name, Json user) {
    final sharedGroups = user['mutualGroups'];
    final mutualFriends = user['mutualFriends'];
    if (sharedGroups is int && sharedGroups > 0) {
      final count = tr(
        context,
        'explore.sharedGroupsCount',
      ).replaceAll('{count}', '$sharedGroups');
      return name.isEmpty ? count : '$name · $count';
    }
    if (mutualFriends is int && mutualFriends > 0) {
      final count = tr(
        context,
        'explore.mutualFriendsCount',
      ).replaceAll('{count}', '$mutualFriends');
      return name.isEmpty ? count : '$name · $count';
    }
    return name;
  }

  Widget _personRow(Json user) {
    final relation = _relationship(user);
    final busy = friendBusyId == user['id'];
    final filled = relation == 'none' || relation == 'incoming';
    final actionFill = filled ? context.sovo.primary : context.sovo.surface2;
    final actionInk = filled ? Colors.white : context.sovo.accent;
    final name = user['displayName']?.toString() ?? '';
    final username = user['username']?.toString() ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          UserAvatar(
            name: name.isEmpty ? username : name,
            username: username,
            size: 46,
            online: user['online'] == true && relation == 'accepted',
            fetchProfileImage: !widget.api.isDemo,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  username,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: context.sovo.text,
                  ),
                ),
                Text(
                  _personSubtitle(name, user),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: context.sovo.text2),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 38),
                child: Material(
                  color: actionFill,
                  shape: StadiumBorder(
                    side: BorderSide(
                      color: filled ? actionFill : context.sovo.line,
                    ),
                  ),
                  child: InkWell(
                    key: ValueKey('explore-person-${user['id']}'),
                    customBorder: const StadiumBorder(),
                    onTap: friendBusyId != null ? null : () => _friend(user),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      child: Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: busy
                            ? SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: actionInk,
                                ),
                              )
                            : Text(
                                _friendLabel(user),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: actionInk,
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _topicRow(int index, Json topic) {
    final posts = (topic['postCount'] as num?) ?? 0;
    final name = topic['name']?.toString() ?? '';
    return InkWell(
      key: ValueKey('explore-topic-$index'),
      onTap: () => _select(ExploreCategory.communities),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "${index + 1} · ${tr(context, 'explore.hot')}",
                    style: TextStyle(
                      fontSize: SocoTokens.caption,
                      color: context.sovo.text2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    name.startsWith('#') ? name : '#$name',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: context.sovo.text,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr(
                      context,
                      'explore.postCount',
                    ).replaceAll('{n}', _count(posts)),
                    style: TextStyle(fontSize: 13, color: context.sovo.text2),
                  ),
                ],
              ),
            ),
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                color: context.sovo.primarySoft,
              ),
              child: AppIcon(LucideIcons.hash, color: context.sovo.accent),
            ),
          ],
        ),
      ),
    );
  }

  void _openSavedPosts() {
    final user = widget.api.user;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: SkyAppBar(
            scene: SkyScene.explore,
            title: tr(context, 'common.saved'),
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              child: ProfileTimeline(
                api: widget.api,
                savedOnly: true,
                username: user['username']?.toString() ?? '',
                displayName: user['displayName']?.toString() ?? '',
                bio: '',
                city: '',
                email: '',
                onOpenPost: widget.onOpenPost == null
                    ? null
                    : (id) {
                        Navigator.pop(context);
                        widget.onOpenPost!(id);
                      },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _compactShortcuts() {
    final actions = [
      (
        'explore-map-shortcut',
        'map.openMap',
        LucideIcons.mapPin,
        socoBlue,
        _openMap,
      ),
      (
        'explore-communities',
        'feed.communities',
        LucideIcons.users,
        socoViolet,
        () => _select(ExploreCategory.communities),
      ),
      if (widget.onOpenMarket case final open?)
        (
          'explore-market',
          'explore.marketTitle',
          LucideIcons.shoppingBag,
          socoTeal,
          open,
        ),
      (
        'explore-saved',
        'common.saved',
        LucideIcons.bookmark,
        socoOrange,
        _openSavedPosts,
      ),
    ];
    return Padding(
      key: const ValueKey('explore-quick-tiles'),
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          for (final item in actions)
            Expanded(
              child: Material(
                type: MaterialType.transparency,
                borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey(item.$1),
                  onTap: item.$5,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: item.$4,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: AppIcon(
                            item.$3,
                            size: 24,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          tr(context, item.$2),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: SocoTokens.caption,
                            fontWeight: FontWeight.w600,
                            color: context.sovo.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Looks like the search box of Chat and Contacts: same height, fill,
  /// border, icon and type. Explore types in place and keeps its clear and
  /// scope buttons, sized to the shorter box.
  Widget _searchField() {
    final hint = MobilePageHeader.searchHint(context);
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: MobilePageHeader.searchRadius,
      borderSide: BorderSide(color: color),
    );
    const trailing = BoxConstraints.tightFor(
      width: 36,
      height: MobilePageHeader.searchHeight,
    );
    return SizedBox(
      key: _compactSearchBox,
      height: MobilePageHeader.searchHeight,
      child: TextField(
        key: const ValueKey('explore-compact-search'),
        controller: _compactSearch,
        focusNode: _compactSearchFocus,
        onChanged: (_) => _rebuild(() {}),
        textInputAction: TextInputAction.search,
        textAlignVertical: TextAlignVertical.center,
        style: TextStyle(fontSize: SocoTokens.body, color: context.sovo.text),
        decoration: InputDecoration(
          hintText: tr(context, 'explore.searchHint'),
          hintStyle: TextStyle(color: hint, fontSize: SocoTokens.body),
          isDense: true,
          // Same glass, colour and place as the other tabs' search box.
          prefixIcon: const Padding(
            padding: EdgeInsets.only(left: 14, right: 10),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: SocoIcon(SocoIconType.search, size: 19),
            ),
          ),
          prefixIconColor: IconTheme.of(context).color,
          prefixIconConstraints: const BoxConstraints(
            minHeight: MobilePageHeader.searchHeight,
            maxHeight: MobilePageHeader.searchHeight,
          ),
          suffixIcon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_query.isNotEmpty)
                IconButton(
                  key: const ValueKey('explore-clear'),
                  tooltip: tr(context, 'explore.clear'),
                  constraints: trailing,
                  padding: EdgeInsets.zero,
                  onPressed: _clearQuery,
                  icon: AppIcon(LucideIcons.x, size: 18, color: hint),
                ),
              PopupMenuButton<ExploreCategory>(
                key: const ValueKey('explore-filter'),
                tooltip: tr(context, 'explore.scope'),
                constraints: const BoxConstraints(minWidth: 160),
                padding: EdgeInsets.zero,
                iconSize: 18,
                icon: SizedBox.fromSize(
                  size: trailing.biggest,
                  child: Center(
                    child: AppIcon(
                      LucideIcons.slidersHorizontal,
                      size: 18,
                      color: hint,
                    ),
                  ),
                ),
                initialValue: category,
                onSelected: _select,
                itemBuilder: (context) => [
                  for (final view in ExploreCategory.values)
                    if (view != ExploreCategory.interpretation)
                      PopupMenuItem(
                        value: view,
                        child: Text(titles[view.index]),
                      ),
                ],
              ),
              const SizedBox(width: 4),
            ],
          ),
          suffixIconConstraints: const BoxConstraints(
            minHeight: MobilePageHeader.searchHeight,
          ),
          contentPadding: EdgeInsets.zero,
          filled: true,
          fillColor: MobilePageHeader.searchFill(context),
          border: border(MobilePageHeader.searchLine(context)),
          enabledBorder: border(MobilePageHeader.searchLine(context)),
          focusedBorder: border(context.sovo.accent),
        ),
      ),
    );
  }

  Widget _postPreview(String needle) {
    if (!widget.visible || category != ExploreCategory.all) {
      return const SizedBox.shrink();
    }
    return FutureBuilder<List<Json>>(
      future: _publicPosts ??= widget.api
          .request('GET', '/api/posts?scope=public&comments=preview&limit=6')
          .then((value) => objects(value)),
      builder: (context, snapshot) {
        final posts = (snapshot.data ?? const <Json>[])
            .where(
              (post) =>
                  post['id'] is int &&
                  '${post['authorDisplayName'] ?? post['author']} ${post['content']}'
                      .toLowerCase()
                      .contains(needle),
            )
            .take(3);
        if (posts.isEmpty) return const SizedBox.shrink();
        return _section(
          heading: tr(context, 'explore.recommended'),
          child: Column(
            children: [
              for (final post in posts)
                ListTile(
                  title: Text(
                    (post['authorDisplayName'] ?? post['author'] ?? '')
                        .toString(),
                  ),
                  subtitle: Text(
                    postPreviewText(post['content']),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: widget.onOpenPost == null
                      ? null
                      : () => widget.onOpenPost!(post['id'] as int),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _featuredGroups(String needle) {
    final groups = communities
        .where(
          (group) => '${group['name']} ${group['topic'] ?? ''}'
              .toLowerCase()
              .contains(needle),
        )
        .take(3);
    if (groups.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        exploreCompactSectionTitle(
          context,
          tr(context, 'explore.featured'),
          tr(context, 'explore.viewAll'),
          () => _select(ExploreCategory.communities),
        ),
        Material(
          color: _card.color,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final group in groups)
                ListTile(
                  title: Text(group['name'] as String),
                  subtitle: Text(
                    tr(context, 'explore.communityMemberCount').replaceAll(
                      '{count}',
                      (group['memberCount'] ?? 0).toString(),
                    ),
                  ),
                  onTap: () {
                    _compactSearch.text = group['name'] as String;
                    topic = null;
                    _select(ExploreCategory.communities);
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}
