part of '../../../../explore_screen.dart';

/// The compact layout for all categories.
extension _ExploreCompactAll on _ExploreScreenState {
  Widget _compactAll() {
    final needle = _query.trim().toLowerCase();
    final mutedInk = context.sovo.text2;
    final line = context.sovo.line;
    final people = peopleItems
        .where(
          (user) =>
              needle.isEmpty ||
              '${user['displayName']} ${user['username']}'
                  .toLowerCase()
                  .contains(needle),
        )
        .take(4)
        .toList();
    final topics = trendingTopics
        .where(
          (topic) =>
              needle.isEmpty ||
              '${topic['name']}'.toLowerCase().contains(needle),
        )
        .toList();
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (event) {
        if (!_groupsStarted &&
            event.depth == 0 &&
            event.metrics.axis == Axis.vertical &&
            (event.scrollDelta ?? 0) > 0 &&
            event.metrics.extentAfter < 240) {
          _groupsStarted = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _loadCommunities();
          });
        }
        return false;
      },
      child: RefreshIndicator(
        onRefresh: () async {
          _rebuild(() => _publicPosts = null);
          await Future.wait([
            _loadRelationships(),
            _loadSuggestions(),
            _loadTrending(),
            if (_groupsStarted && !loading) _loadCommunities(),
          ]);
        },
        child: ListView(
          key: const ValueKey('explore-compact-all'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16, 4, 16, SocoNavClearance.of(context)),
          children: [
            if (needle.isEmpty) ...[
              _compactShortcuts(),
              explorePlaceEntry(context, widget.api, widget.onOpenPost),
              exploreTravelCommunityEntry(
                context,
                widget.api,
                widget.onOpenConversation,
                widget.onOpenPost,
              ),
              _link(tr(context, 'explore.scan'), _scanNearby),
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 6),
                child: Material(
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: Ink.image(
                    image: const AssetImage('assets/travel/coast.jpg'),
                    height: 146,
                    fit: BoxFit.cover,
                    child: InkWell(
                      key: const ValueKey('travel-map-banner'),
                      onTap: _openMap,
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.transparent, Colors.black87],
                          ),
                        ),
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Text(
                              tr(context, 'travel.explore'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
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
            exploreCompactSectionTitle(
              context,
              tr(context, 'explore.familiar'),
              tr(context, 'explore.viewAll'),
              () => _select(ExploreCategory.people),
            ),
            if (suggestionsLoading && people.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (suggestionsLoadFailed && peopleItems.isEmpty)
              Container(
                key: const ValueKey('explore-compact-suggestions-error'),
                padding: const EdgeInsets.all(18),
                decoration: _card,
                child: _suggestionsUnavailable(),
              )
            else if (people.isEmpty)
              Container(
                padding: const EdgeInsets.all(18),
                decoration: _card,
                child: Text(
                  tr(
                    context,
                    needle.isEmpty
                        ? 'explore.noSuggestions'
                        : 'explore.noMatches',
                  ),
                  style: TextStyle(color: mutedInk),
                ),
              )
            else
              Container(
                key: const ValueKey('explore-compact-people-card'),
                decoration: _card,
                child: Column(
                  children: [
                    for (var i = 0; i < people.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: line),
                      _personRow(people[i]),
                    ],
                  ],
                ),
              ),
            if (topics.isNotEmpty) ...[
              exploreCompactSectionTitle(
                context,
                tr(context, 'explore.trending'),
                tr(context, 'explore.more'),
                () => _select(ExploreCategory.communities),
              ),
              Container(
                decoration: _card,
                child: Column(
                  children: [
                    for (var i = 0; i < topics.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: line),
                      _topicRow(i, topics[i]),
                    ],
                  ],
                ),
              ),
            ],
            if (_groupsStarted && loading && communities.isEmpty)
              const LinearProgressIndicator(),
            if (communities.isNotEmpty) _featuredGroups(needle),
            Builder(builder: (_) => _postPreview(needle)),
          ],
        ),
      ),
    );
  }
}
