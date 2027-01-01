part of '../../../../feed_screen.dart';

/// Filters, loading, communities, search and paging.
extension _FeedLoad on _FeedScreenState {
  bool get _searchActive =>
      !widget.showCommunities && widget.query.trim().isNotEmpty;

  bool get _friendsOnly => _filter == 'feed.postCompose.friends';

  bool get _connections => _friendsOnly || _filter == 'feed.followingTab';

  // Following is a descending-ID legacy list. For You has its own ranking.
  bool _validTimelineId(Object? id) =>
      id is int && id > 0 && id <= 9007199254740991;

  int? _followingCursor(List<Json> items, [int? previous]) {
    final next = items.lastOrNull?['id'];
    return items.length == 15 &&
            next is int &&
            _validTimelineId(next) &&
            (previous == null || next < previous)
        ? next
        : null;
  }

  // The older all-scope endpoint may rank rows within a descending-ID page.
  int? _legacyHomeCursor(List<Json> items, [int? previous]) {
    if (items.length != 15) return null;
    int? next;
    for (final item in items) {
      final id = item['id'];
      if (id is int &&
          _validTimelineId(id) &&
          (previous == null || id < previous) &&
          (next == null || id < next)) {
        next = id;
      }
    }
    return next;
  }

  List<Json> _filterTimeline(List<Json> items) {
    if (_friendsOnly) {
      return items
          .where((item) => _friendAuthors.contains(item['author']))
          .toList();
    }
    if (_filter == 'travel.filter') {
      final travel = RegExp(
        r'(#travel\b|#trip\b|du lịch|#dulich\b|旅行|旅遊|旅游|여행)',
        caseSensitive: false,
      );
      return items
          .where(
            (item) =>
                item['tripId'] != null ||
                travel.hasMatch(item['content']?.toString() ?? ''),
          )
          .toList();
    }
    return items;
  }

  Widget _filters() {
    const filters = [
      'feed.forYouTab',
      'feed.followingTab',
      'feed.postCompose.friends',
      'travel.filter',
    ];
    void select(String key) {
      if (_filter == key) return;
      final previous = _connections;
      final wasFriends = _friendsOnly;
      _rebuild(() => _filter = key);
      if (previous != _connections || wasFriends != _friendsOnly) {
        _rebuild(() {
          posts = [];
          _followingBefore = null;
          _legacyHomeBefore = null;
          _rankedHome = false;
          _rankedHomeCursor = null;
          morePosts = false;
          loading = true;
        });
        _load();
      }
    }

    if (MediaQuery.sizeOf(context).width <= 760) {
      return MobileSubtabBar(
        key: const ValueKey('feed-tabs'),
        labels: [for (final key in filters) tr(context, key)],
        tabKeys: [for (final key in filters) ValueKey('filter-$key')],
        selectedIndex: filters.indexOf(_filter),
        onSelected: (i) => select(filters[i]),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    Widget buildTab(String key, {required bool stretched}) => Semantics(
      selected: _filter == key,
      button: true,
      child: InkWell(
        key: ValueKey('filter-$key'),
        onTap: () => select(key),
        child: Container(
          height: 44,
          padding: EdgeInsets.symmetric(horizontal: stretched ? 6 : 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: _filter == key
                    ? context.sovo.accent
                    : Colors.transparent,
                width: _filter == key ? 2 : 0,
              ),
            ),
          ),
          child: Text(
            tr(context, key),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: _filter == key ? FontWeight.w700 : FontWeight.w500,
              color: _filter == key
                  ? scheme.onSurface
                  : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: SizedBox(
        height: 44,
        width: double.infinity,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final spread =
                constraints.maxWidth >= 340 &&
                MediaQuery.textScalerOf(context).scale(14) <= 17;
            if (spread) {
              return Row(
                children: [
                  for (final key in filters)
                    Expanded(child: buildTab(key, stretched: true)),
                ],
              );
            }
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final key in filters) buildTab(key, stretched: false),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _load() async {
    if (!mounted) return;
    final visit = _captureFeedVisit();
    final revision = ++_feedRevision;
    bool current() => visit.isCurrent() && revision == _feedRevision;
    final friendsOnly = _friendsOnly;
    final following = _connections;
    _autoPageBlocked = false;
    // A fresh timeline owns the pagination state. In-flight pages from the
    // previous revision are ignored and cannot keep the new cursor busy.
    _rebuild(() {
      _timelineRefreshing = true;
      _timelinePageLoading = false;
    });
    final read = _feedReadReconciliation.begin();
    try {
      // Translation controls also need preferences after a failed load.
      if (ref.read(preferencesProvider).hasError) {
        ref.invalidate(preferencesProvider);
      }
      final friendAuthors = <String>{};
      final List<Json> timeline;
      List<Story> loadedStories = const [];
      var ranked = false;
      String? nextCursor;
      if (friendsOnly) {
        // Following can include followed topics as well as accepted friends.
        final friends = objects(
          await visit.api.request('GET', '/api/friends'),
        );
        if (!current()) return;
        for (final friend in friends) {
          final username = friend['username'];
          if (username is String && username.isNotEmpty) {
            friendAuthors.add(username);
          }
          if (visit.api.isDemo) {
            final name = friend['displayName'];
            if (name is String && name.isNotEmpty) friendAuthors.add(name);
          }
        }
      }
      if (following) {
        // Only fetch the active timeline; the home head is not used here.
        timeline = friendsOnly && friendAuthors.isEmpty
            ? <Json>[]
            : objects(
                await visit.api.request(
                  'GET',
                  '/api/posts?scope=following&limit=15',
                ),
              );
        if (!current()) return;
        try {
          loadedStories = await ref.read(feedRepositoryProvider).stories();
        } catch (_) {
          // Stories are optional and must not hide accepted posts.
        }
      } else {
        // FeedNotifier isolates optional Story failures from the home list.
        ref.invalidate(feedProvider);
        final snapshot = await ref.read(feedProvider.future);
        timeline = snapshot.posts.map((post) => post.toJson()).toList();
        loadedStories = snapshot.stories;
        ranked = snapshot.ranked;
        nextCursor = snapshot.nextCursor;
      }
      if (!current()) return;
      _rebuild(() {
        _friendAuthors = friendAuthors;
        posts = uniqueFeedPageRows(
          timeline,
          acceptsId: read.hasRemovals
              ? (id) => _validTimelineId(id) && read.accepts(id)
              : _validTimelineId,
        );
        _rankedHome = ranked;
        _rankedHomeCursor = _rankedHome ? nextCursor : null;
        _followingBefore = following ? _followingCursor(timeline) : null;
        _legacyHomeBefore = !following && !_rankedHome
            ? _legacyHomeCursor(timeline)
            : null;
        morePosts = following
            ? _followingBefore != null
            : _rankedHome
            ? _rankedHomeCursor != null
            : _legacyHomeBefore != null;
        stories = loadedStories
            .where(
              (story) =>
                  DateTime.tryParse(story.expiresAt)?.isAfter(DateTime.now()) ??
                  true,
            )
            .map((story) => story.toJson())
            .toList();
        loading = false;
        error = '';
      });
    } catch (value) {
      if (mounted && current()) {
        final keptPosts = posts.isNotEmpty;
        _rebuild(() {
          loading = false;
          error = value.toString();
        });
        // Posts already on screen stay visible; say the refresh failed.
        if (keptPosts) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(content: Text(tr(context, 'feed.refreshFailed'))),
          );
        }
      }
    } finally {
      _feedReadReconciliation.end(read);
      if (current()) {
        _rebuild(() => _timelineRefreshing = false);
      }
    }
  }

  void _retryLoad() {
    _rebuild(() {
      loading = true;
      error = '';
    });
    _load();
  }

  Future<void> _loadCommunities({bool append = false}) async {
    if (!mounted || loadingCommunities || (append && !moreCommunities)) return;
    final visit = _captureFeedVisit();
    final revision = ++_communitiesRevision;
    final offset = append ? _communitiesOffset : 0;
    bool current() => visit.isCurrent() && revision == _communitiesRevision;
    _rebuild(() {
      loadingCommunities = true;
      communityError = '';
      _retryCommunitiesAppend = false;
    });
    try {
      final result = objects(
        await visit.api.request(
          'GET',
          '/api/conversations?type=group&limit=100&offset=$offset',
        ),
      );
      if (!current()) return;
      // The server offset counts its returned rows, not unique visible groups.
      final additions = uniqueFeedPageRows(
        result,
        existing: append ? communities : const [],
      );
      _rebuild(() {
        communities = append ? [...communities, ...additions] : additions;
        _communityDirectory.clear();
        _communitiesOffset = offset + result.length;
        moreCommunities =
            result.length == 100 && _communitiesOffset <= 1000000;
      });
    } catch (cause) {
      if (current()) {
        _rebuild(() {
          communityError = cause.toString();
          _retryCommunitiesAppend = append;
        });
      }
    } finally {
      if (mounted && revision == _communitiesRevision) {
        _rebuild(() {
          loadingCommunities = false;
          if (!visit.isCurrent()) moreCommunities = false;
        });
      }
    }
  }

  void _openCommunities() {
    widget.onToggleCommunities?.call();
  }

  Future<void> _openCommunityFeed(Json room, {bool append = false}) async {
    if (!mounted) return;
    final visit = _captureFeedVisit();
    final id = room['id'];
    final switching = activeCommunity?['id'] != id;
    final previousCursor = append ? _communityPostsBefore : null;
    if (append &&
        (switching ||
            communityPostsBusy ||
            !communityPostsMore ||
            previousCursor == null)) {
      return;
    }
    final revision = ++communityRevision;
    bool current() => visit.isCurrent() && revision == communityRevision;
    final before = previousCursor == null ? '' : '&before=$previousCursor';
    _rebuild(() {
      activeCommunity = room;
      communityPostsBusy = true;
      communityPostsFailed = false;
      _retryCommunityPostsAppend = false;
      if (switching) {
        communityPosts = [];
        communityPostsMore = false;
        _communityPostsBefore = null;
      }
    });
    final read = _feedReadReconciliation.begin();
    try {
      final result = objects(
        await visit.api.request(
          'GET',
          '/api/posts?communityId=$id&limit=15&comments=preview$before',
        ),
      );
      if (!current()) return;
      _rebuild(() {
        final fresh = uniqueFeedPageRows(
          result,
          existing: append ? communityPosts : const [],
          acceptsId: read.hasRemovals ? read.accepts : null,
        );
        // Page by the raw server cursor, even when every row was already seen.
        final next = result.lastOrNull?['id'];
        final advances =
            next is int && next > 0 &&
            (previousCursor == null || next < previousCursor);
        communityPosts = append ? [...communityPosts, ...fresh] : fresh;
        _communityPostsBefore = advances ? next : null;
        communityPostsMore = result.length == 15 && advances;
      });
    } catch (_) {
      if (current()) {
        _rebuild(() {
          communityPostsFailed = true;
          _retryCommunityPostsAppend = append;
        });
      }
    } finally {
      _feedReadReconciliation.end(read);
      if (mounted && revision == communityRevision) {
        _rebuild(() {
          communityPostsBusy = false;
          if (!visit.isCurrent()) {
            communityPostsMore = false;
            _communityPostsBefore = null;
          }
        });
      }
    }
  }

  void _closeCommunityFeed() {
    communityRevision++;
    _rebuild(() {
      activeCommunity = null;
      communityPosts = [];
      communityPostsMore = false;
      _communityPostsBefore = null;
      communityPostsBusy = false;
    });
  }

  Widget _communitiesPanel() {
    final query = widget.query.trim().toLowerCase();
    final visible = _communityDirectory.select(communities, query);
    final cardColor = context.sovo.surface;
    final borderColor = context.sovo.line;
    final ink = context.sovo.text;
    final muted = context.sovo.text2;
    return Container(
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                key: const ValueKey('feed-communities-back'),
                tooltip: tr(context, 'feedx.backToFeed'),
                icon: AppIcon(LucideIcons.arrowLeft, color: ink),
                onPressed: _openCommunities,
              ),
              Expanded(
                child: Text(
                  tr(context, 'feed.communities'),
                  style: TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                  ),
                ),
              ),
              Text(
                tr(
                  context,
                  'feedx.communityCount',
                ).replaceFirst('{n}', '${visible.length}'),
                style: TextStyle(color: muted),
              ),
            ],
          ),
          Text(
            tr(context, 'feedx.communityPick'),
            style: TextStyle(fontSize: 13, color: muted),
          ),
          const SizedBox(height: 10),
          if (loadingCommunities) const LinearProgressIndicator(),
          if (communityError.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                communityError,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (!loadingCommunities && communityError.isEmpty && visible.isEmpty)
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                query.isEmpty
                    ? tr(context, 'feedx.communityNone')
                    : tr(context, 'feedx.communityNoMatch'),
                style: TextStyle(color: muted),
              ),
            ),
          for (final room in visible)
            Material(
              type: MaterialType.transparency,
              child: ListTile(
                key: ValueKey('feed-community-${room['id']}'),
                leading: UserAvatar(
                  name:
                      room['name']?.toString() ??
                      tr(context, 'feed.communities'),
                  group: true,
                  size: 43,
                  imageUrl: room['avatarUrl']?.toString(),
                  fetchProfileImage: false,
                ),
                title: Text(
                  room['name']?.toString() ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: ink, fontWeight: FontWeight.w700),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        tr(
                          context,
                          'feedx.members',
                        ).replaceFirst('{n}', '${room['memberCount'] ?? 0}'),
                        if (((room['unreadCount'] as num?)?.toInt() ?? 0) > 0)
                          tr(
                            context,
                            'feedx.unread',
                          ).replaceFirst('{n}', '${room['unreadCount']}'),
                      ].join(' · '),
                      style: TextStyle(color: muted),
                    ),
                    Text(
                      room['lastMessage']?.toString().isNotEmpty == true
                          ? room['lastMessage'].toString()
                          : tr(context, 'feedx.communityPreview'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: muted),
                    ),
                  ],
                ),
                trailing: IconButton(
                  tooltip: tr(context, 'feedx.chat'),
                  icon: AppIcon(LucideIcons.messageCircle, color: muted),
                  onPressed: () => widget.onOpenConversation?.call(room),
                ),
                onTap: () => _openCommunityFeed(room),
              ),
            ),
          if (moreCommunities && communityError.isEmpty)
            TextButton(
              key: const ValueKey('feed-communities-load-more'),
              onPressed: loadingCommunities
                  ? null
                  : () => _loadCommunities(append: true),
              child: Text(tr(context, 'feedx.moreCommunities')),
            ),
          if (communityError.isNotEmpty)
            TextButton(
              onPressed: loadingCommunities
                  ? null
                  : () => _loadCommunities(append: _retryCommunitiesAppend),
              child: Text(tr(context, 'ui.retry')),
            ),
        ],
      ),
    );
  }

  Future<void> _loadSaved({bool append = false}) async {
    if (!mounted || _savedPageLoading) return;
    final visit = _captureFeedVisit();
    if (!append) _autoPageBlocked = false;
    _rebuild(() => _savedPageLoading = true);
    final read = _feedReadReconciliation.begin();
    try {
      final before = append && savedPosts.isNotEmpty
          ? '&before=${savedPosts.last['id']}'
          : '';
      final response = await visit.api.request(
        'GET',
        '/api/posts?scope=saved&limit=15$before',
      );
      final result = objects(response);
      if (!visit.isCurrent()) return;
      final fresh = uniqueFeedPageRows(
        result,
        existing: append ? savedPosts : const [],
        acceptsId: read.hasRemovals ? read.accepts : null,
      );
      _rebuild(() {
        savedPosts = append ? [...savedPosts, ...fresh] : fresh;
        moreSaved = result.length == 15 && fresh.isNotEmpty;
      });
    } catch (err) {
      if (visit.isCurrent()) {
        _autoPageBlocked = true;
        _show(err.toString());
      }
    } finally {
      _feedReadReconciliation.end(read);
      if (mounted) {
        _rebuild(() {
          _savedPageLoading = false;
          if (!visit.isCurrent()) moreSaved = false;
        });
      }
    }
  }

  void _schedulePostSearch() {
    _searchDebounce?.cancel();
    final revision = ++_searchRevision;
    _searchResults = [];
    _searchBefore = null;
    _searchMore = false;
    _searchError = '';
    _searchRetryAppend = false;
    _searching = _searchActive;
    if (!_searchActive) return;
    final visit = _captureFeedVisit();
    _searchDebounce = Timer(const Duration(milliseconds: 500), () {
      if (!mounted || revision != _searchRevision) return;
      if (visit.isCurrent()) {
        _searchPosts(revision);
      } else {
        _rebuild(() => _searching = false);
      }
    });
  }

  Future<void> _searchPosts(int revision, {bool append = false}) async {
    if (!mounted || revision != _searchRevision || !_searchActive) return;
    final visit = _captureFeedVisit();
    bool current() => visit.isCurrent() && revision == _searchRevision;
    final query = Uri.encodeQueryComponent(widget.query.trim().toLowerCase());
    final scope = showingSaved ? '&scope=saved' : '';
    final previousCursor = append ? _searchBefore : null;
    if (append && previousCursor == null) return;
    final before = previousCursor == null ? '' : '&before=$previousCursor';
    _rebuild(() {
      _searching = true;
      _searchError = '';
      _searchRetryAppend = false;
    });
    final read = _feedReadReconciliation.begin();
    try {
      final items = objects(
        await visit.api.request(
          'GET',
          '/api/posts?limit=5$scope&q=$query$before',
        ),
      );
      if (!current()) return;
      final fresh = uniqueFeedPageRows(
        items,
        existing: append ? _searchResults : const [],
        acceptsId: read.hasRemovals ? read.accepts : null,
      );
      // The legacy search endpoint pages by descending server IDs, not visible rows.
      final next = items.lastOrNull?['id'];
      final advances = next is int && next > 0 &&
          (previousCursor == null || next < previousCursor);
      _rebuild(() {
        _searchResults = append ? [..._searchResults, ...fresh] : fresh;
        _searchBefore = advances ? next : null;
        _searchMore = items.length == 5 && advances;
      });
    } catch (_) {
      if (mounted && current()) {
        _rebuild(() {
          _searchError = tr(context, 'feedx.searchFailed');
          _searchRetryAppend = append;
        });
      }
    } finally {
      _feedReadReconciliation.end(read);
      if (mounted && revision == _searchRevision) {
        _rebuild(() {
          _searching = false;
          if (!visit.isCurrent()) {
            _searchMore = false;
            _searchBefore = null;
          }
        });
      }
    }
  }

  void _retrySearch() {
    if (_searching) return;
    _searchPosts(++_searchRevision, append: _searchRetryAppend);
  }

  Future<void> _loadMore() async {
    if (!mounted) return;
    final visit = _captureFeedVisit();
    _autoPageBlocked = false;
    if (_searchActive) {
      if (!_searching && _searchMore) {
        await _searchPosts(_searchRevision, append: true);
      }
      return;
    }
    if (loadingMore) return;
    if (showingSaved) {
      await _loadSaved(append: true);
      return;
    }
    final following = _connections;
    final ranked = !following && _rankedHome;
    final previousBefore = following ? _followingBefore : _legacyHomeBefore;
    final previousCursor = ranked ? _rankedHomeCursor : null;
    if (!morePosts ||
        (ranked ? previousCursor == null : previousBefore == null)) {
      return;
    }
    final revision = _feedRevision;
    bool current() => visit.isCurrent() && revision == _feedRevision;
    final scope = following ? '&scope=following' : '';
    _rebuild(() => _timelinePageLoading = true);
    final read = _feedReadReconciliation.begin();
    try {
      final List<Json> items;
      String? nextRanked;
      if (ranked) {
        final page = await ref.read(feedRepositoryProvider).rankedPosts(
          cursor: previousCursor,
        );
        items = page.posts.map((post) => post.toJson()).toList();
        nextRanked = page.nextCursor;
      } else {
        items = objects(
          await visit.api.request(
            'GET',
            '/api/posts?limit=15&before=$previousBefore$scope',
          ),
        );
      }
      if (!current()) return;
      final fresh = uniqueFeedPageRows(
        items,
        existing: posts,
        acceptsId: read.hasRemovals
            ? (id) => _validTimelineId(id) && read.accepts(id)
            : _validTimelineId,
      );
      _rebuild(() {
        posts = [...posts, ...fresh];
        if (following) {
          // The raw tail survives local removals and duplicate-only pages.
          _followingBefore = _followingCursor(items, previousBefore);
          morePosts = _followingBefore != null;
        } else if (ranked) {
          // An opaque cursor is only comparable for equality.
          _rankedHomeCursor = nextRanked == previousCursor ? null : nextRanked;
          morePosts = _rankedHomeCursor != null;
        } else {
          _legacyHomeBefore = _legacyHomeCursor(items, previousBefore);
          morePosts = _legacyHomeBefore != null;
        }
      });
    } catch (err) {
      if (!current()) return;
      _autoPageBlocked = true;
      _show(err.toString());
    } finally {
      _feedReadReconciliation.end(read);
      if (current()) {
        _rebuild(() => _timelinePageLoading = false);
      }
    }
  }

  bool get _hasNextPage => _searchActive
      ? _searchMore
      : showingSaved
      ? moreSaved
      : morePosts;

  bool _onFeedScroll(ScrollNotification notification) {
    if (notification.depth == 0 &&
        notification is ScrollUpdateNotification &&
        notification.metrics.axis == Axis.vertical &&
        notification.metrics.extentAfter < 480 &&
        !widget.showCommunities &&
        !_autoPageBlocked &&
        !_pageScheduled &&
        !loadingMore &&
        !_searching &&
        _searchError.isEmpty &&
        _hasNextPage) {
      _pageScheduled = true;
      final visit = _captureFeedVisit();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _pageScheduled = false;
        if (visit.isCurrent() &&
            !widget.showCommunities &&
            !_autoPageBlocked &&
            !loadingMore &&
            !_searching &&
            _searchError.isEmpty &&
            _hasNextPage) {
          unawaited(_loadMore());
        }
      });
    }
    // Keep the shell's scroll-driven navigation notifications working.
    return false;
  }

  Widget _feedWidth(Widget child) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}
