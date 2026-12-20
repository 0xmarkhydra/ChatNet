part of '../../../../feed_screen.dart';

/// Feed, community, following, saved and search loading, paging and post refresh.
mixin _FeedLoading on _FeedScreenBase {
  void _preferencesChanged() {
    setState(() {
      posts = [];
      morePosts = false;
      loading = true;
      followingRevision++;
      followingPosts = [];
      moreFollowing = false;
      followingBusy = false;
    });
    unawaited(_load());
    if (showingFollowing) unawaited(_loadFollowing());
  }

  @override
  Future<void> _load() async {
    final revision = ++_feedRevision;
    if (!showingSaved) loadingMore = false;
    _autoPageBlocked = false;
    try {
      // FeedNotifier isolates optional Story failures from the post list.
      ref.invalidate(feedProvider);
      final snapshot = await ref.read(feedProvider.future);
      if (!mounted || revision != _feedRevision) return;
      setState(() {
        posts = snapshot.posts.map((post) => post.toJson()).toList();
        morePosts = posts.length == 15;
        stories = snapshot.stories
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
      if (mounted && revision == _feedRevision) {
        final keptPosts = posts.isNotEmpty;
        setState(() {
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
    }
  }

  void _retryLoad() {
    setState(() {
      loading = true;
      error = '';
    });
    _load();
  }

  Future<void> _loadCommunities({bool append = false}) async {
    if (loadingCommunities) return;
    setState(() {
      loadingCommunities = true;
      communityError = '';
    });
    try {
      final offset = append ? communities.length : 0;
      final result = objects(
        await widget.api.request(
          'GET',
          '/api/conversations?type=group&limit=100&offset=$offset',
        ),
      );
      if (!mounted) return;
      // Linear-time deduplication for accounts with many groups.
      final knownIds = communities.map((room) => room['id']).toSet();
      final additions = append
          ? result.where((room) => knownIds.add(room['id'])).toList()
          : result;
      setState(() {
        communities = append ? [...communities, ...additions] : additions;
        moreCommunities = result.length == 100;
      });
    } catch (cause) {
      if (mounted) setState(() => communityError = cause.toString());
    } finally {
      if (mounted) setState(() => loadingCommunities = false);
    }
  }

  void _openCommunities() {
    widget.onToggleCommunities?.call();
  }

  Future<void> _openCommunityFeed(Json room, {bool append = false}) async {
    if (append && (communityPostsBusy || communityPosts.isEmpty)) return;
    final revision = ++communityRevision;
    final id = room['id'];
    final before = append ? '&before=${communityPosts.last['id']}' : '';
    setState(() {
      activeCommunity = room;
      communityPostsBusy = true;
      communityPostsError = '';
      if (!append) {
        communityPosts = [];
        communityPostsMore = false;
      }
    });
    try {
      final result = objects(
        await widget.api.request(
          'GET',
          '/api/posts?communityId=$id&limit=15&comments=preview$before',
        ),
      );
      if (!mounted || revision != communityRevision) return;
      setState(() {
        final known = communityPosts.map((p) => p['id']).toSet();
        communityPosts = append
            ? [...communityPosts, ...result.where((p) => known.add(p['id']))]
            : result;
        communityPostsMore = result.length == 15;
      });
    } catch (err) {
      if (mounted && revision == communityRevision) {
        setState(() => communityPostsError = err.toString());
      }
    } finally {
      if (mounted && revision == communityRevision) {
        setState(() => communityPostsBusy = false);
      }
    }
  }

  void _closeCommunityFeed() {
    communityRevision++;
    setState(() {
      activeCommunity = null;
      communityPosts = [];
      communityPostsBusy = false;
    });
  }

  Future<void> _loadFollowing({bool append = false}) async {
    if (append && (followingBusy || !moreFollowing || followingPosts.isEmpty)) {
      return;
    }
    final revision = ++followingRevision;
    final before = append ? '&before=${followingPosts.last['id']}' : '';
    setState(() {
      followingBusy = true;
      followingError = '';
      if (!append) moreFollowing = false;
    });
    try {
      final result = objects(
        await widget.api.request(
          'GET',
          '/api/posts?scope=following&limit=15&comments=preview$before',
        ),
      );
      if (!mounted || revision != followingRevision) return;
      setState(() {
        final seen = append
            ? followingPosts.map((post) => post['id']).toSet()
            : <Object?>{};
        final fresh = result.where((post) => seen.add(post['id'])).toList();
        followingPosts = append ? [...followingPosts, ...fresh] : fresh;
        moreFollowing = result.length == 15 && fresh.isNotEmpty;
      });
    } catch (_) {
      if (mounted && revision == followingRevision) {
        setState(
          () => followingError = 'Không tải được bài viết đang theo dõi.',
        );
      }
    } finally {
      if (mounted && revision == followingRevision) {
        setState(() => followingBusy = false);
      }
    }
  }

  void _chooseFeedMode({required bool latest, required bool following}) {
    setState(() {
      showingLatest = latest;
      showingFollowing = following;
      _autoPageBlocked = false;
    });
    if (_searchActive) _schedulePostSearch();
    if (following && !_searchActive) unawaited(_loadFollowing());
  }

  Future<void> _loadSaved({bool append = false}) async {
    if (loadingMore) return;
    if (!append) _autoPageBlocked = false;
    setState(() {
      loadingMore = true;
      _savedFailed = false;
    });
    try {
      final before = append && savedPosts.isNotEmpty
          ? '&before=${savedPosts.last['id']}'
          : '';
      final response = await widget.api.request(
        'GET',
        '/api/posts?scope=saved&limit=15$before',
      );
      final result = objects(response);
      if (!mounted) return;
      final seen = append
          ? savedPosts.map((p) => p['id']).toSet()
          : <Object?>{};
      final fresh = result.where((p) => seen.add(p['id'])).toList();
      setState(() {
        savedPosts = append ? [...savedPosts, ...fresh] : fresh;
        moreSaved = result.length == 15 && fresh.isNotEmpty;
      });
    } catch (err) {
      _autoPageBlocked = true;
      if (!mounted) return;
      if (savedPosts.isEmpty) {
        setState(() => _savedFailed = true);
      } else {
        _show(err.toString());
      }
    } finally {
      if (mounted) setState(() => loadingMore = false);
    }
  }

  void _schedulePostSearch() {
    _searchDebounce?.cancel();
    final revision = ++_searchRevision;
    _searchResults = [];
    _searchMore = false;
    _searchError = '';
    _searching = _searchActive;
    if (!_searchActive) return;
    _searchDebounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted && revision == _searchRevision) _searchPosts(revision);
    });
  }

  Future<void> _searchPosts(int revision, {bool append = false}) async {
    if (!mounted || revision != _searchRevision || !_searchActive) return;
    final query = Uri.encodeQueryComponent(widget.query.trim().toLowerCase());
    final scope = showingSaved
        ? '&scope=saved'
        : showingFollowing
        ? '&scope=following'
        : '';
    final before = append && _searchResults.isNotEmpty
        ? '&before=${_searchResults.last['id']}'
        : '';
    setState(() {
      _searching = true;
      _searchError = '';
    });
    try {
      final items = objects(
        await widget.api.request(
          'GET',
          '/api/posts?limit=5$scope&q=$query$before',
        ),
      );
      if (!mounted || revision != _searchRevision) return;
      final seen = append
          ? _searchResults.map((p) => p['id']).toSet()
          : <Object?>{};
      final fresh = items.where((p) => seen.add(p['id'])).toList();
      setState(() {
        _searchResults = append ? [..._searchResults, ...fresh] : fresh;
        _searchMore = items.length == 5 && fresh.isNotEmpty;
      });
    } catch (_) {
      if (mounted && revision == _searchRevision) {
        setState(
          () => _searchError = 'Không thể tìm kiếm bài viết. Hãy thử lại.',
        );
      }
    } finally {
      if (mounted && revision == _searchRevision) {
        setState(() => _searching = false);
      }
    }
  }

  Future<void> _loadMore() async {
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
    if (showingFollowing) {
      await _loadFollowing(append: true);
      return;
    }
    if (loading || posts.isEmpty || !morePosts) return;
    final revision = _feedRevision;
    setState(() => loadingMore = true);
    try {
      final before = posts.last['id'];
      final items = objects(
        await widget.api.request('GET', '/api/posts?limit=15&before=$before'),
      );
      if (!mounted || revision != _feedRevision) return;
      final seen = posts.map((p) => p['id']).toSet();
      final fresh = items.where((p) => seen.add(p['id'])).toList();
      setState(() {
        posts = [...posts, ...fresh];
        morePosts = items.length == 15 && fresh.isNotEmpty;
      });
    } catch (err) {
      if (!mounted || revision != _feedRevision) return;
      _autoPageBlocked = true;
      _show(err.toString());
    } finally {
      if (mounted && revision == _feedRevision)
        setState(() => loadingMore = false);
    }
  }

  bool get _hasNextPage => _searchActive
      ? _searchMore
      : showingSaved
      ? moreSaved
      : showingFollowing
      ? moreFollowing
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
        !followingBusy &&
        _searchError.isEmpty &&
        _hasNextPage) {
      _pageScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _pageScheduled = false;
        if (mounted &&
            !widget.showCommunities &&
            !_autoPageBlocked &&
            !loadingMore &&
            !_searching &&
            _hasNextPage) {
          unawaited(_loadMore());
        }
      });
    }
    // Keep the shell's scroll-driven navigation notifications working.
    return false;
  }

  @override
  void _applyUpdatedPost(Json updated) {
    if (!mounted) return;
    final id = updated['id'];
    setState(() {
      posts = [
        for (final p in posts)
          if (p['id'] == id) updated else p,
      ];
      followingPosts = [
        for (final p in followingPosts)
          if (p['id'] == id) {...p, ...updated} else p,
      ];
      communityPosts = [
        for (final p in communityPosts)
          if (p['id'] == id) updated else p,
      ];
      _searchResults = [
        for (final p in _searchResults)
          if (p['id'] == id) updated else p,
      ];
      if (updated['saved'] == true) {
        savedPosts = savedPosts.any((p) => p['id'] == id)
            ? [
                for (final p in savedPosts)
                  if (p['id'] == id) updated else p,
              ]
            : [updated, ...savedPosts];
      } else {
        savedPosts.removeWhere((p) => p['id'] == id);
      }
    });
  }
}
