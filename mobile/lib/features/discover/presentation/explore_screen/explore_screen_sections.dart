part of '../../../../explore_screen.dart';

/// Hero, people, communities, shortcuts and category bodies.
extension _ExploreSections on _ExploreScreenState {
  Widget _hero() => Container(
    key: const ValueKey('explore-feature'),
    decoration: BoxDecoration(
      color: const Color(0xFF3730A3),
      borderRadius: BorderRadius.circular(20),
    ),
    padding: const EdgeInsets.all(24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr(context, 'explore.discoverToday'),
          style: TextStyle(
            color: Colors.white,
            fontSize: 24,
            height: 1.2,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          tr(context, 'explore.intro'),
          style: TextStyle(color: Color(0xFFEAE9FF), fontSize: 14),
        ),
        const SizedBox(height: 20),
        _link(tr(context, 'explore.find'), _scanNearby, primary: true),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth < 320
                ? constraints.maxWidth
                : (constraints.maxWidth - 8) / 2;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                SizedBox(
                  width: width,
                  child: _link(
                    tr(context, 'explore.joinNow'),
                    () => _select(ExploreCategory.communities),
                  ),
                ),
                SizedBox(
                  width: width,
                  child: _link(
                    tr(context, 'explore.newPosts'),
                    () => _select(ExploreCategory.posts),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    ),
  );

  Widget _suggestionsUnavailable() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(tr(context, 'explore.suggestionsLoadFailed')),
      const SizedBox(height: 8),
      _link(tr(context, 'explore.suggestionsRetry'), _loadSuggestions),
    ],
  );

  Widget _people({bool preview = false}) {
    if (suggestionsLoading && peopleItems.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (suggestionsLoadFailed && peopleItems.isEmpty) {
      return _section(
        heading: tr(context, 'explore.connect'),
        child: _suggestionsUnavailable(),
      );
    }
    if (peopleItems.isEmpty) {
      return _section(
        heading: tr(context, 'explore.connect'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(context, 'explore.empty'),
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              tr(context, 'explore.tryNearby'),
              style: TextStyle(color: context.sovo.text2),
            ),
            const SizedBox(height: 12),
            _link(
              tr(context, 'explore.openNearby'),
              () => _select(ExploreCategory.recent),
            ),
          ],
        ),
      );
    }
    final query = _query.trim().toLowerCase();
    final users = peopleItems
        .where(
          (user) =>
              query.isEmpty ||
              '${user['displayName']} ${user['username']}'
                  .toLowerCase()
                  .contains(query),
        )
        .toList();
    return _section(
      heading: tr(context, 'explore.connect'),
      child: Column(
        children: [
          if (users.isEmpty) Text(tr(context, 'explore.noMatches')),
          for (final user in (preview ? users.take(3) : users))
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: UserAvatar(
                name:
                    user['displayName']?.toString() ??
                    user['username']?.toString() ??
                    '',
                username: user['username']?.toString(),
                online:
                    user['online'] == true && _relationship(user) == 'accepted',
                fetchProfileImage: !widget.api.isDemo,
              ),
              title: Text(
                user['displayName']?.toString() ??
                    user['username']?.toString() ??
                    '',
              ),
              subtitle: Text(_personSubtitle('@${user['username']}', user)),
              trailing: TextButton(
                onPressed: friendBusyId != null ? null : () => _friend(user),
                child: friendBusyId == user['id']
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(_friendLabel(user)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _communityList() {
    if (loading && communities.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: CircularProgressIndicator(),
        ),
      );
    }
    if (communitiesLoadFailed && communities.isEmpty) {
      return Column(
        children: [
          Text(
            tr(context, 'explore.communityDirectoryUnavailable'),
            style: TextStyle(color: context.sovo.text2),
          ),
          const SizedBox(height: 10),
          _link(tr(context, 'common.retry'), _loadCommunities),
        ],
      );
    }
    final topics = communities
        .map((g) => (g['topic']?.toString() ?? '').trim())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
    final groups = communities
        .where(
          (g) =>
              (topic == null || g['topic']?.toString().trim() == topic) &&
              "${g['name'] ?? ''} ${g['topic'] ?? ''} ${g['description'] ?? ''}"
                  .toLowerCase()
                  .contains(_query.trim().toLowerCase()),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (notice.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(notice, style: TextStyle(color: context.sovo.accent)),
            ),
          ),
        // A failed refresh keeps the last loaded directory and offers Retry.
        if (communitiesLoadFailed) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              tr(context, 'explore.communityDirectoryUnavailable'),
              key: const ValueKey('explore-community-stale-error'),
              style: TextStyle(color: context.sovo.text2),
            ),
          ),
          const SizedBox(height: 8),
          _link(tr(context, 'common.retry'), _loadCommunities),
          const SizedBox(height: 12),
        ],
        if (communities.isEmpty)
          Text(
            tr(context, 'explore.communityDirectoryEmpty'),
            style: TextStyle(color: context.sovo.text2),
          )
        else if (groups.isEmpty)
          Text(
            tr(context, 'explore.noMatchingChatGroups'),
            style: TextStyle(color: context.sovo.text2),
          ),
        if (topics.isNotEmpty) ...[
          SizedBox(
            height: 42,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                ChoiceChip(
                  label: Text(tr(context, 'explore.communityAllTopics')),
                  selected: topic == null,
                  onSelected: (_) {
                    if (topic == null) return;
                    _clearQuery();
                    _rebuild(() => topic = null);
                  },
                ),
                const SizedBox(width: 8),
                for (final option in topics) ...[
                  ChoiceChip(
                    label: Text(option),
                    selected: topic == option,
                    onSelected: (_) {
                      _clearQuery();
                      _rebuild(() => topic = topic == option ? null : option);
                    },
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        for (final group in groups)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _communityCard(group),
          ),
      ],
    );
  }

  /// Photo card of a public community. The photo is decorative and picked by
  /// id, because communities have no cover yet.
  Widget _communityCard(Json group) {
    final id = (group['id'] as num).toInt();
    final description = group['description']?.toString() ?? '';
    const photos = ['tokyo', 'hanoi', 'saigon', 'danang'];
    return Container(
      key: ValueKey('explore-community-card-$id'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: SovoHues.skyEvening,
        borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
        image: DecorationImage(
          image: AssetImage(
            'assets/travel/scenes/${photos[id.abs() % photos.length]}.jpg',
          ),
          fit: BoxFit.cover,
          colorFilter: const ColorFilter.mode(
            SovoHues.skyDuskDeepAB3,
            BlendMode.srcOver,
          ),
        ),
      ),
      padding: const EdgeInsets.all(SocoTokens.space4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  group['name'].toString(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: SkyColors.ink,
                    fontSize: SocoTokens.subtitle,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (description.isNotEmpty)
                  Text(
                    description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: SkyColors.ink, fontSize: 13),
                  ),
                const SizedBox(height: 2),
                Text(
                  tr(context, 'explore.communityMemberCount').replaceAll(
                    '{count}',
                    (group['memberCount'] ?? 0).toString(),
                  ),
                  style: const TextStyle(
                    color: SkyColors.inkSoft,
                    fontSize: SocoTokens.caption,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: SocoTokens.space3),
          Flexible(
            child: OutlinedButton(
              onPressed: joiningId == null ? () => _join(group) : null,
              style: OutlinedButton.styleFrom(
                side: BorderSide.none,
                padding: const EdgeInsets.symmetric(
                  horizontal: SocoTokens.space4,
                ),
                backgroundColor: SkyColors.ink,
                foregroundColor: const Color(0xFF1D4ED8),
                disabledBackgroundColor: SkyColors.glassStrong,
                disabledForegroundColor: SkyColors.ink,
                minimumSize: const Size(SocoTokens.touch, SocoTokens.touch),
                shape: const StadiumBorder(),
              ),
              child: Text(
                textAlign: TextAlign.center,
                tr(
                  context,
                  joiningId == id
                      ? 'explore.communityJoining'
                      : 'explore.communityJoin',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _nearYou() => _section(
    heading: tr(context, 'explore.nearYou'),
    child: Column(
      children: [
        Text(
          tr(context, 'explore.scanHint'),
          style: TextStyle(color: context.sovo.text2),
        ),
        const SizedBox(height: 12),
        AppIcon(LucideIcons.radar, color: context.sovo.accent, size: 68),
        const SizedBox(height: 12),
        _link(tr(context, 'explore.scan'), _scanNearby),
      ],
    ),
  );

  Widget _shortcuts() => _section(
    heading: tr(context, 'explore.quick'),
    child: Column(
      children: [
        for (final item in [
          (
            ExploreCategory.people,
            tr(context, 'explore.people'),
            tr(context, 'explore.newConnections'),
            LucideIcons.userPlus,
          ),
          (
            ExploreCategory.posts,
            tr(context, 'explore.posts'),
            tr(context, 'explore.publicNearby'),
            LucideIcons.newspaper,
          ),
          (
            ExploreCategory.communities,
            tr(context, 'explore.communities'),
            tr(context, 'explore.interest'),
            LucideIcons.users,
          ),
          (
            ExploreCategory.recent,
            tr(context, 'explore.recent'),
            tr(context, 'explore.around'),
            LucideIcons.mapPin,
          ),
          (
            ExploreCategory.interpretation,
            tr(context, 'calls.ambientTab'),
            tr(context, 'calls.ambientTitle'),
            LucideIcons.languages,
          ),
        ])
          ListTile(
            key: ValueKey('explore-shortcut-${item.$1.name}'),
            contentPadding: EdgeInsets.zero,
            leading: AppIcon(item.$4, color: context.sovo.accent),
            title: Text(item.$2),
            subtitle: Text(item.$3),
            trailing: AppIcon(LucideIcons.arrowRight, size: 16),
            onTap: () => _select(item.$1),
          ),
        if (widget.onOpenMarket case final openMarket?)
          ListTile(
            key: const ValueKey('explore-shortcut-market'),
            contentPadding: EdgeInsets.zero,
            leading: AppIcon(
              LucideIcons.shoppingBag,
              color: context.sovo.accent,
            ),
            title: Text(tr(context, 'explore.marketTitle')),
            subtitle: Text(tr(context, 'explore.marketHint')),
            trailing: AppIcon(LucideIcons.arrowRight, size: 16),
            onTap: openMarket,
          ),
        ListTile(
          key: const ValueKey('explore-shortcut-saved-places'),
          contentPadding: EdgeInsets.zero,
          leading: AppIcon(LucideIcons.bookmark, color: context.sovo.accent),
          title: Text(tr(context, 'places.title')),
          trailing: const AppIcon(LucideIcons.arrowRight, size: 16),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SavedPlacesScreen(api: widget.api),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _bodyFor(ExploreCategory view) => switch (view) {
    ExploreCategory.all =>
      MediaQuery.sizeOf(context).width <= 760
          ? _compactAll()
          : _scroll('all', [
              _hero(),
              _shortcuts(),
              explorePlaceEntry(context, widget.api, widget.onOpenPost),
              exploreTravelCommunityEntry(
                context,
                widget.api,
                widget.onOpenConversation,
                widget.onOpenPost,
              ),
              if (!loading &&
                  communities.isEmpty &&
                  peopleItems.isEmpty &&
                  !suggestionsLoading &&
                  !suggestionsLoadFailed)
                _section(
                  heading: tr(context, 'explore.begin'),
                  child: Column(
                    children: [
                      _link(tr(context, 'explore.scan'), _scanNearby),
                      const SizedBox(height: 8),
                      _link(
                        tr(context, 'explore.viewCommunities'),
                        () => _select(ExploreCategory.communities),
                      ),
                    ],
                  ),
                ),
              _section(
                heading: tr(context, 'explore.topics'),
                child: ExploreTopicCommunities(
                  key: topicPreviewKey,
                  api: widget.api,
                  query: _query,
                  enabled: widget.visible && category == ExploreCategory.all,
                  preview: true,
                  onOpenPost: widget.onOpenPost,
                ),
              ),
              if (communities.isNotEmpty || loading || communitiesLoadFailed)
                _section(
                  heading: tr(context, 'explore.groups'),
                  child: _communityList(),
                ),
              ExploreNearbyPosts(
                key: const ValueKey('explore-posts-preview'),
                api: widget.api,
                query: _query,
                preview: true,
                onViewAll: () => _select(ExploreCategory.posts),
                onOpenPost: widget.onOpenPost,
              ),
              if (peopleItems.isNotEmpty ||
                  suggestionsLoading ||
                  suggestionsLoadFailed)
                _people(preview: true),
              _nearYou(),
              _section(
                heading: tr(context, 'explore.tips'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr(context, 'explore.tipProfile')),
                    Text(tr(context, 'explore.tipScan')),
                    Text(tr(context, 'explore.tipGroup')),
                  ],
                ),
              ),
            ]),
    ExploreCategory.people => _scroll('people', [_people()]),
    ExploreCategory.posts => _scroll('posts', [
      ExploreNearbyPosts(
        key: const ValueKey('explore-posts-full'),
        api: widget.api,
        query: _query,
        preview: false,
        onViewAll: () {},
        onOpenPost: widget.onOpenPost,
      ),
    ]),
    ExploreCategory.communities => _scroll('communities', [
      _section(
        heading: tr(context, 'explore.topics'),
        child: ExploreTopicCommunities(
          key: topicListKey,
          api: widget.api,
          query: _query,
          enabled: widget.visible && category == ExploreCategory.communities,
          onOpenPost: widget.onOpenPost,
        ),
      ),
      _section(heading: tr(context, 'explore.groups'), child: _communityList()),
    ]),
    ExploreCategory.interpretation =>
      category == ExploreCategory.interpretation
          ? Padding(
              padding: EdgeInsets.only(
                bottom: widget.interpretationBottomInset,
              ),
              child: InterpretationScreen(
                api: widget.api,
                visible: widget.visible,
              ),
            )
          : const SizedBox.shrink(),
    ExploreCategory.recent => DiscoverScreen(
      key: const ValueKey('explore-nearby-scanner'),
      api: widget.api,
      query: _query,
      onSearchScopeChanged: _clearQuery,
      onOpenConversation: widget.onOpenConversation,
      scanRequest: scanRequest,
      relationshipOf: _relationship,
      refreshRelationships: _loadRelationships,
      onPeopleScanned: (users) {
        if (mounted) _rebuild(() => nearbyUsers = users);
      },
    ),
  };
}
