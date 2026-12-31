part of '../../../../explore_screen.dart';

/// Loading, relationships, communities and the tabs.
extension _ExploreData on _ExploreScreenState {
  String get _query =>
      widget.query.isNotEmpty ? widget.query : _compactSearch.text;

  void _activate(ExploreCategory view) {
    _visited.add(view);
    if (!widget.visible || view == ExploreCategory.interpretation) return;
    final all = view == ExploreCategory.all;
    if (all && !_overviewStarted) {
      _overviewStarted = true;
      _loadTrending();
    }
    if ((all || view == ExploreCategory.people) && !_directoryStarted) {
      _directoryStarted = true;
      _loadRelationships();
      _loadSuggestions();
    }
    if ((view == ExploreCategory.communities ||
            (all && MediaQuery.sizeOf(context).width > 760)) &&
        !_groupsStarted) {
      _groupsStarted = true;
      _loadCommunities();
    }
  }

  void _clearQuery() {
    _compactSearch.clear();
    widget.onSearchScopeChanged?.call();
    _rebuild(() {});
    _searchFocusChanged();
  }

  List<Json> get peopleItems =>
      <int, Json>{
            for (final user in suggestedUsers)
              if (user['id'] is int) user['id'] as int: user,
            for (final user in nearbyUsers)
              if (user['id'] is int) user['id'] as int: user,
          }.values
          .where(
            (user) =>
                user['id'] != widget.api.user['id'] &&
                _relationship(user) != 'accepted',
          )
          .toList();

  List<String> get titles => <String>[
    tr(context, 'explore.all'),
    tr(context, 'explore.people'),
    tr(context, 'explore.posts'),
    tr(context, 'explore.communities'),
    tr(context, 'explore.recent'),
    tr(context, 'calls.ambientTab'),
  ];

  void _searchFocusChanged() {
    if (!mounted) return;
    // A query keeps the box on top after the keyboard closes.
    final onTop = _compactSearchFocus.hasFocus || _query.isNotEmpty;
    if (onTop != _searchOnTop) _rebuild(() => _searchOnTop = onTop);
  }

  void _closeSearch() {
    _compactSearchFocus.unfocus();
    if (_query.isNotEmpty) _clearQuery();
    _rebuild(() => _searchOnTop = false);
  }

  Future<void> _loadTrending() async {
    try {
      final page = object(
        await widget.api.request('GET', '/api/feed/topics?limit=3&paged=1'),
      );
      if (mounted) _rebuild(() => trendingTopics = objects(page['items']));
    } catch (_) {
      // Trending is optional; the section stays hidden when unavailable.
    }
  }

  Future<void> _loadSuggestions() async {
    if (suggestionsLoading) return;
    _rebuild(() {
      suggestionsLoading = true;
      suggestionsLoadFailed = false;
    });
    try {
      final response = objects(
        await widget.api.request('GET', '/api/users/suggestions'),
      );
      if (!mounted) return;
      _rebuild(
        () => suggestedUsers = response
            .where((user) => user['id'] is int && user['username'] is String)
            .toList(),
      );
    } catch (_) {
      if (mounted) {
        _rebuild(() => suggestionsLoadFailed = true);
      }
    } finally {
      if (mounted) _rebuild(() => suggestionsLoading = false);
    }
  }

  Future<void> _loadRelationships({bool afterMutation = false}) {
    final pending = _pendingRelationships;
    if (!afterMutation && pending != null) return pending;
    // A read started before a write acknowledgment cannot reconcile it.
    final revision = ++_relationshipReadRevision;
    final read = _fetchRelationships(revision);
    _pendingRelationships = read;
    return read.whenComplete(() {
      if (identical(_pendingRelationships, read)) {
        _pendingRelationships = null;
      }
    });
  }

  Future<void> _fetchRelationships(int revision) async {
    final api = widget.api;
    final generation = api.generation;
    try {
      final responses = await Future.wait([
        api.request('GET', '/api/friends'),
        api.request('GET', '/api/friends/requests'),
      ]);
      if (!mounted ||
          revision != _relationshipReadRevision ||
          !identical(widget.api, api) ||
          generation != api.generation) {
        return;
      }
      _rebuild(() {
        friends = objects(responses[0]);
        friendRequests = objects(responses[1]);
      });
    } catch (_) {
      // Suggestions still work when relationship data cannot be refreshed.
    }
  }

  String _relationship(Json user) {
    final id = user['id'];
    if (friends.any((friend) => friend['id'] == id)) return 'accepted';
    for (final request in friendRequests) {
      if (request['id'] == id) {
        return request['direction'] == 'incoming' ? 'incoming' : 'outgoing';
      }
    }
    return 'none';
  }

  String _friendLabel(Json user) => switch (_relationship(user)) {
    'accepted' => tr(context, 'explore.chat'),
    'incoming' => tr(context, 'explore.friendAccept'),
    'outgoing' => tr(context, 'explore.friendCancel'),
    _ => tr(context, 'explore.friendInvite'),
  };

  Future<void> _friend(Json user) async {
    final id = (user['id'] as num?)?.toInt();
    if (id == null || friendBusyId != null) return;
    final relation = _relationship(user);
    _rebuild(() => friendBusyId = id);
    try {
      if (relation == 'accepted') {
        final result = object(
          await widget.api.request('POST', '/api/conversations/direct', {
            'username': user['username'],
          }),
        );
        if (mounted) widget.onOpenConversation?.call(result);
      } else {
        if (relation == 'incoming') {
          await widget.api.request('POST', '/api/friends/$id/accept');
        } else if (relation == 'outgoing') {
          await widget.api.request(
            'DELETE',
            '/api/friends/$id?direction=outgoing',
          );
        } else {
          await widget.api.request('POST', '/api/friends/$id');
        }
        await _loadRelationships(afterMutation: true);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'explore.friendActionFailed'))),
        );
      }
    } finally {
      if (mounted) _rebuild(() => friendBusyId = null);
    }
  }

  Future<void> _loadCommunities() async {
    if (!mounted) return;
    // The latest directory read owns its own set of joins acknowledged while
    // it was pending. Older reads cannot overwrite its result or error state.
    final exclusions = <int>{};
    _communityReadExclusions = exclusions;
    bool current() =>
        mounted && identical(_communityReadExclusions, exclusions);
    _rebuild(() {
      loading = true;
      communitiesLoadFailed = false;
    });
    try {
      final response = objects(
        await widget.api.request('GET', '/api/groups/public?limit=30&q='),
      );
      if (!current()) return;
      _rebuild(() {
        communities = response
            .where(
              (e) =>
                  e['id'] is num &&
                  e['name'] is String &&
                  e['visibility'] == 'public' &&
                  !exclusions.contains((e['id'] as num).toInt()),
            )
            .toList();
        loading = false;
      });
    } catch (_) {
      if (current()) {
        _rebuild(() {
          communitiesLoadFailed = true;
          loading = false;
        });
      }
    } finally {
      if (current()) _communityReadExclusions = null;
    }
  }

  Future<void> _join(Json group) async {
    final id = (group['id'] as num?)?.toInt();
    if (id == null || joiningId != null) return;
    _rebuild(() {
      joiningId = id;
      notice = '';
    });
    try {
      final result = object(
        await widget.api.request('POST', '/api/groups/$id/join'),
      );
      if (!mounted) return;
      // Do not let an earlier directory response restore a confirmed join.
      // A new read started after this acknowledgment remains authoritative.
      _communityReadExclusions?.add(id);
      _rebuild(() {
        communities.removeWhere((entry) => entry['id'] == id);
        final selectedTopic = topic;
        if (selectedTopic != null &&
            !communities.any(
              (entry) => entry['topic']?.toString().trim() == selectedTopic,
            )) {
          topic = null;
        }
        notice = tr(
          context,
          result['status'] == 'member'
              ? 'explore.communityJoined'
              : 'explore.communityJoinRequested',
        );
      });
    } catch (_) {
      if (mounted) {
        _rebuild(() => notice = tr(context, 'explore.communityJoinFailed'));
      }
    } finally {
      if (mounted) _rebuild(() => joiningId = null);
    }
  }

  void _select(ExploreCategory next) {
    if (next == ExploreCategory.interpretation &&
        widget.onOpenInterpretation != null) {
      FocusScope.of(context).unfocus();
      widget.onOpenInterpretation!();
      return;
    }
    if (category == next) return;
    FocusScope.of(context).unfocus();
    _activate(next);
    _rebuild(() => category = next);
    widget.onCategoryChanged?.call(next);
  }

  void _scanNearby() {
    _clearQuery();
    _activate(ExploreCategory.recent);
    _rebuild(() {
      category = ExploreCategory.recent;
      scanRequest++;
    });
    widget.onCategoryChanged?.call(ExploreCategory.recent);
  }

  Widget _tabs() {
    if (MediaQuery.sizeOf(context).width <= 760) {
      return ColoredBox(
        color: context.sovo.bg,
        child: MobileSubtabBar(
          key: const ValueKey('explore-fixed-tabs'),
          scrollKey: const ValueKey('explore-horizontal-tabs'),
          labels: titles,
          tabKeys: [
            for (final view in ExploreCategory.values)
              ValueKey('explore-tab-${view.name}'),
          ],
          selectedIndex: category.index,
          onSelected: (index) => _select(ExploreCategory.values[index]),
        ),
      );
    }
    final surface = context.sovo.surface;
    final border = context.sovo.line;
    final selectedFill = context.sovo.primary;
    final neutralInk = context.sovo.text;
    return Container(
      key: const ValueKey('explore-fixed-tabs'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 0, 10),
      decoration: BoxDecoration(
        color: surface,
        border: Border(bottom: BorderSide(color: border)),
      ),
      child: SizedBox(
        height: 44,
        child: ListView.separated(
          key: const ValueKey('explore-horizontal-tabs'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(right: 16),
          itemCount: titles.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (context, index) {
            final selected = category.index == index;
            return Semantics(
              button: true,
              selected: selected,
              child: InkWell(
                key: ValueKey(
                  'explore-tab-${ExploreCategory.values[index].name}',
                ),
                onTap: () => _select(ExploreCategory.values[index]),
                borderRadius: BorderRadius.circular(24),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  decoration: BoxDecoration(
                    color: selected ? selectedFill : surface,
                    border: Border.all(color: selected ? selectedFill : border),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Text(
                    titles[index],
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: selected ? Colors.white : neutralInk,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _scroll(String view, List<Widget> sections) {
    final list = ListView(
      key: ValueKey('explore-scroll-$view'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 16, 16, SocoNavClearance.of(context)),
      children: [
        for (var i = 0; i < sections.length; i++) ...[
          if (i > 0) const SizedBox(height: 20),
          sections[i],
        ],
      ],
    );
    if (view != 'all' && view != 'communities') return list;
    return RefreshIndicator(
      onRefresh: () async {
        await Future.wait([
          (view == 'all' ? topicPreviewKey : topicListKey).currentState
                  ?.refresh() ??
              Future<void>.value(),
          if (view == 'all') _loadSuggestions(),
          _loadCommunities(),
        ]);
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (view == 'communities' &&
              notification.depth == 0 &&
              notification is ScrollUpdateNotification &&
              (notification.scrollDelta ?? 0) > 0 &&
              notification.metrics.extentAfter < 180) {
            topicListKey.currentState?.loadNext();
          }
          return false;
        },
        child: list,
      ),
    );
  }

  Widget _section({required String heading, required Widget child}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SovoSectionTitle(heading),
      SovoCard(padding: const EdgeInsets.all(SocoTokens.space4), child: child),
    ],
  );

  Widget _link(String label, VoidCallback? onTap, {bool primary = false}) =>
      SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, SocoTokens.touch),
            foregroundColor: primary ? Colors.white : context.sovo.accent,
            backgroundColor: primary
                ? context.sovo.primary
                : context.sovo.surface,
            side: BorderSide(
              color: primary ? context.sovo.primary : context.sovo.line,
            ),
          ),
          child: Text(label, textAlign: TextAlign.center),
        ),
      );
}
