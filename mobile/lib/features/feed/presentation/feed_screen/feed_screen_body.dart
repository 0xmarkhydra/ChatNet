part of '../../../../feed_screen.dart';

/// Compact composer and the feed body.
extension _FeedBody on _FeedScreenState {
  Widget _compactComposer() {
    final enabled = !posting && !uploading;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      key: const ValueKey('feed-composer-launcher-surface'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      color: context.sovo.bg,
      child: Row(
        children: [
          UserAvatar(
            name: widget.api.user['displayName']?.toString() ?? '',
            username: widget.api.user['username']?.toString(),
            size: 36,
            circular: true,
            showShadow: false,
            fetchProfileImage: !widget.api.isDemo,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: InkWell(
              key: const ValueKey('feed-composer-open'),
              onTap: enabled ? _openComposer : null,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    tr(
                      context,
                      postController.text.trim().isEmpty
                          ? 'feed.threadPrompt'
                          : 'feed.continuePost',
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.sovo.text2,
                      fontSize: SocoTokens.body,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            key: const ValueKey('feed-open-events'),
            tooltip: tr(context, 'events.title'),
            style: IconButton.styleFrom(
              minimumSize: const Size.square(SocoTokens.touch),
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (context) => SocialEventsScreen(
                  api: widget.api,
                  onOpenConversation: (room) {
                    Navigator.of(context).popUntil((route) => route.isFirst);
                    widget.onOpenConversation?.call(room);
                  },
                ),
              ),
            ),
            icon: const AppIcon(LucideIcons.calendar, size: 18),
          ),
          IconButton(
            key: const ValueKey('feed-thread-composer-open'),
            tooltip: tr(context, 'feed.thread.open'),
            onPressed: enabled ? _openThreadComposer : null,
            style: IconButton.styleFrom(
              minimumSize: const Size.square(SocoTokens.touch),
            ),
            icon: AppIcon(
              LucideIcons.listPlus,
              size: SocoTokens.iconSm,
              color: context.sovo.text2,
            ),
          ),
          const SizedBox(width: 4),
          FilledButton(
            key: const ValueKey('feed-composer-publish'),
            onPressed: enabled ? _openComposer : null,
            style: FilledButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              textStyle: const TextStyle(
                fontFamily: kSovoFontFamily,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Text(tr(context, 'feed.publishShort')),
          ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, {Widget? leading}) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error.isNotEmpty && posts.isEmpty) {
      return EmptyState(
        icon: LucideIcons.cloudOff,
        title: tr(context, 'feedx.loadFailed'),
        description: error,
        action: FilledButton(
          onPressed: _retryLoad,
          child: Text(tr(context, 'ui.retry')),
        ),
      );
    }
    final visible = collapseQuickReposts(
      _searchActive
          ? _searchResults
          : (showingSaved ? savedPosts : _filterTimeline(posts)),
    );
    final rowIndex = visible.length >= FeedRowIndex.minimumRows
        ? FeedRowIndex(visible)
        : null;
    final theme = Theme.of(context);
    final canvas = theme.scaffoldBackgroundColor;
    final compact = MediaQuery.sizeOf(context).width <= 760;
    final showFilters = !_searchActive && !showingSaved;
    return ColoredBox(
      key: const ValueKey('feed-timeline-canvas'),
      color: canvas,
      child: SovoRefresh(
        onRefresh: () => widget.showCommunities
            ? (activeCommunity == null
                  ? _loadCommunities()
                  : _openCommunityFeed(activeCommunity!))
            : _searchActive
            ? _searchPosts(++_searchRevision)
            : showingSaved
            ? _loadSaved()
            : _load(),
        child: NotificationListener<ScrollNotification>(
          onNotification: _onFeedScroll,
          child: ClipRect(
            clipper: leading == null
                ? null
                : _StatusBarSkyClip(_timeline, skyTopInset(context)),
            child: CustomScrollView(
              controller: _timeline,
              physics: const AlwaysScrollableScrollPhysics(),
              clipBehavior: leading == null ? Clip.hardEdge : Clip.none,
              slivers: [
                if (leading != null)
                  SliverToBoxAdapter(
                    key: const ValueKey('feed-scrolling-header'),
                    child: leading,
                  ),
                if (widget.showCommunities) ...[
                  if (activeCommunity == null)
                    SliverToBoxAdapter(child: _feedWidth(_communitiesPanel()))
                  else ...[
                    SliverToBoxAdapter(
                      child: _feedWidth(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ListTile(
                              leading: IconButton(
                                tooltip: tr(context, 'common.back'),
                                icon: const AppIcon(LucideIcons.arrowLeft),
                                onPressed: _closeCommunityFeed,
                              ),
                              title: Text(
                                activeCommunity?['name']?.toString() ?? '',
                              ),
                              trailing: IconButton(
                                tooltip: tr(context, 'feedx.chat'),
                                icon: const AppIcon(LucideIcons.messageCircle),
                                onPressed: () => widget.onOpenConversation
                                    ?.call(activeCommunity!),
                              ),
                            ),
                            if (communityPostsBusy)
                              const LinearProgressIndicator(),
                            if (communityPostsFailed)
                              TextButton(
                                key: const ValueKey('community-posts-retry'),
                                onPressed: () => _openCommunityFeed(
                                  activeCommunity!,
                                  append: _retryCommunityPostsAppend,
                                ),
                                child: Text(
                                  tr(context, 'feed.communityPostsRetry'),
                                ),
                              ),
                            if (!communityPostsBusy &&
                                !communityPostsFailed &&
                                communityPosts.isEmpty)
                              Padding(
                                padding: EdgeInsets.all(16),
                                child: Text(tr(context, 'feed.communityEmpty')),
                              ),
                          ],
                        ),
                      ),
                    ),
                    SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) =>
                            _feedWidth(_post(communityPosts[index])),
                        childCount: communityPosts.length,
                      ),
                    ),
                    if (communityPostsMore && !communityPostsFailed)
                      SliverToBoxAdapter(
                        child: TextButton(
                          onPressed: communityPostsBusy
                              ? null
                              : () => _openCommunityFeed(
                                  activeCommunity!,
                                  append: true,
                                ),
                          child: Text(tr(context, 'feed.communityLoadMore')),
                        ),
                      ),
                  ],
                ] else ...[
                  if (compact && showFilters)
                    PinnedHeaderSliver(
                      child: Material(color: canvas, child: _filters()),
                    ),
                  SliverToBoxAdapter(
                    child: _feedWidth(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!compact && showFilters) _filters(),
                          if (widget.headerBuilder == null)
                            ColoredBox(
                              color: SovoHues.skyRidgeNear,
                              child: _storyTray(),
                            ),
                          _compactComposer(),
                          if (showingSaved)
                            TextButton(
                              onPressed: () =>
                                  _rebuild(() => showingSaved = false),
                              child: Text(tr(context, 'feedx.backToFeed')),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (_searchActive && _searchError.isNotEmpty)
                    SliverToBoxAdapter(
                      child: _feedWidth(
                        TextButton(
                          onPressed: _retrySearch,
                          child: Text(_searchError),
                        ),
                      ),
                    ),
                  if (_searchActive && _searching && visible.isEmpty)
                    const SliverToBoxAdapter(
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (visible.isEmpty &&
                      (!_searchActive || _searchError.isEmpty))
                    SliverToBoxAdapter(
                      child: EmptyState(
                        icon: LucideIcons.newspaper,
                        title: tr(context, 'feed.empty'),
                        description: tr(context, 'feed.emptyHint'),
                      ),
                    )
                  else if (visible.isNotEmpty)
                    SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) => KeyedSubtree(
                          key: ValueKey(feedRowKey(visible[index])),
                          child: _feedWidth(_post(visible[index])),
                        ),
                        childCount: visible.length,
                        findChildIndexCallback: (key) {
                          if (rowIndex == null) {
                            final index = visible.indexWhere(
                              (row) => key == ValueKey('feed-row-${row['id']}'),
                            );
                            return index < 0 ? null : index;
                          }
                          if (key is! ValueKey<String> ||
                              key.runtimeType != ValueKey<String>) {
                            return null;
                          }
                          return rowIndex.indexOf(key.value);
                        },
                      ),
                    ),
                  if (_hasNextPage && (!_searchActive || _searchError.isEmpty))
                    SliverToBoxAdapter(
                      child: _feedWidth(
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 6, 24, 18),
                          child: OutlinedButton(
                            onPressed: loadingMore || _searching
                                ? null
                                : _loadMore,
                            child: Text(
                              loadingMore || _searching
                                  ? tr(context, 'common.loading')
                                  : tr(context, 'nearPosts.more'),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
                SliverToBoxAdapter(
                  child: SizedBox(height: SocoNavClearance.of(context)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A count button with a visible tooltip and a spoken name ("Bình luận, 3").
  Widget _namedEngagement(String name, Widget button) => Tooltip(
    message: name,
    excludeFromSemantics: true,
    child: MergeSemantics(
      child: Semantics(label: name, child: button),
    ),
  );
}
