import 'core/utils/post_extras.dart';
import 'package:flutter/material.dart';
import 'package:soco/presentation/soco_nav_clearance.dart';

import 'core/widgets/sky_app_bar.dart';
import 'core/widgets/mobile_page_header.dart';
import 'core/widgets/sky_scene.dart';

import 'package:soco/core/theme/soco_dark_theme.dart';

import 'core/theme/soco_tokens.dart';
import 'core/widgets/app_icon.dart';
import 'features/places/presentation/saved_places_screen.dart';
import 'core/widgets/mobile_subtab_bar.dart';

import 'api.dart';
import 'discover_screen.dart';
import 'features/interpretation/presentation/interpretation_screen.dart';
import 'localization.dart';

import 'package:soco/features/map/presentation/soco_map_view.dart';

import 'theme.dart';
import 'widgets.dart';
import 'presentation/explore_nearby_posts.dart';
import 'presentation/profile_timeline.dart';
import 'presentation/explore_topic_communities.dart';

/// Mirrors the PWA Explore shell. The category strip is a sibling of the
/// vertically scrollable content, never a sticky child that can be covered by
/// a collapsing header or floating footer.
enum ExploreCategory { all, people, posts, communities, recent, interpretation }

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({
    super.key,
    required this.api,
    required this.query,
    this.visible = true,
    this.hideHeader = false,
    this.onOpenConversation,
    this.onViewPosts,
    this.onOpenPost,
    this.onSearchScopeChanged,
    this.interpretationRequest = 0,
    this.interpretationBottomInset = 0,
    this.onCategoryChanged,
    this.onBack,
    this.onSearchRequested,
    this.headerSearch,
    this.destination = '',
    this.onOpenMarket,
  });

  final Api api;
  final String query;
  final bool visible;
  final bool hideHeader;
  final ValueChanged<Json>? onOpenConversation;
  final VoidCallback? onViewPosts;
  final ValueChanged<int>? onOpenPost;
  final VoidCallback? onSearchScopeChanged;
  final int interpretationRequest;
  final double interpretationBottomInset;
  final ValueChanged<ExploreCategory>? onCategoryChanged;

  /// Shown only when Khám phá is opened as a secondary screen. As a bottom
  /// tab (IA-001) it has no back button.
  final VoidCallback? onBack;

  /// IA-001: the market lives inside Khám phá instead of the bottom bar.
  final VoidCallback? onOpenMarket;

  /// Opens the shared header search on compact layouts, where the shell
  /// hides its toolbar on this tab.
  final VoidCallback? onSearchRequested;
  final Widget? headerSearch;

  /// Travel Mode destination, empty while Travel Mode is off.
  final String destination;

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  ExploreCategory category = ExploreCategory.all;
  int scanRequest = 0;
  final _visited = <ExploreCategory>{};
  Future<void>? _pendingRelationships;
  bool _directoryStarted = false;
  bool _overviewStarted = false;
  bool _groupsStarted = false;

  String get _query =>
      widget.query.isNotEmpty ? widget.query : _compactSearch.text;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _activate(category);
  }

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
    setState(() {});
  }

  final topicListKey = GlobalKey<ExploreTopicCommunitiesState>();
  final topicPreviewKey = GlobalKey<ExploreTopicCommunitiesState>();
  List<Json> communities = [];
  List<Json> nearbyUsers = [];
  List<Json> suggestedUsers = [];
  bool suggestionsLoading = false;
  List<Json> trendingTopics = [];
  final _compactSearch = TextEditingController();
  bool suggestionsLoadFailed = false;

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
  List<Json> friends = [];
  List<Json> friendRequests = [];
  int? friendBusyId;
  bool loading = true;
  bool communitiesLoadFailed = false;
  String notice = '';
  String? topic;
  int? joiningId;

  List<String> get titles => <String>[
    tr(context, 'explore.all'),
    tr(context, 'explore.people'),
    tr(context, 'explore.posts'),
    tr(context, 'explore.communities'),
    tr(context, 'explore.recent'),
    tr(context, 'calls.ambientTab'),
  ];
  static const purple = Color(0xFF4F46E5);
  static const canvas = Color(0xFFF6F6FB);
  static const muted = Color(0xFF5B5B7B);

  @override
  void initState() {
    super.initState();
    _compactSearch.text = widget.query;
    if (widget.interpretationRequest > 0) {
      category = ExploreCategory.interpretation;
    }
  }

  @override
  void dispose() {
    _compactSearch.dispose();
    super.dispose();
  }

  Future<void> _loadTrending() async {
    try {
      final page = object(
        await widget.api.request('GET', '/api/feed/topics?limit=3&paged=1'),
      );
      if (mounted) setState(() => trendingTopics = objects(page['items']));
    } catch (_) {
      // Trending is optional; the section stays hidden when unavailable.
    }
  }

  @override
  void didUpdateWidget(covariant ExploreScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.interpretationRequest != widget.interpretationRequest) {
      category = ExploreCategory.interpretation;
    }
    if (widget.query != oldWidget.query) {
      _compactSearch.text = widget.query;
    }
    if (oldWidget.visible != widget.visible ||
        oldWidget.interpretationRequest != widget.interpretationRequest) {
      _activate(category);
    }
  }

  Future<void> _loadSuggestions() async {
    if (suggestionsLoading) return;
    setState(() {
      suggestionsLoading = true;
      suggestionsLoadFailed = false;
    });
    try {
      final response = objects(
        await widget.api.request('GET', '/api/users/suggestions'),
      );
      if (!mounted) return;
      setState(
        () => suggestedUsers = response
            .where((user) => user['id'] is int && user['username'] is String)
            .toList(),
      );
    } catch (_) {
      if (mounted) {
        setState(() => suggestionsLoadFailed = true);
      }
    } finally {
      if (mounted) setState(() => suggestionsLoading = false);
    }
  }

  Future<void> _loadRelationships() => _pendingRelationships ??=
      _fetchRelationships().whenComplete(() => _pendingRelationships = null);

  Future<void> _fetchRelationships() async {
    try {
      final responses = await Future.wait([
        widget.api.request('GET', '/api/friends'),
        widget.api.request('GET', '/api/friends/requests'),
      ]);
      if (!mounted) return;
      setState(() {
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
    setState(() => friendBusyId = id);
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
        await _loadRelationships();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'explore.friendActionFailed'))),
        );
      }
    } finally {
      if (mounted) setState(() => friendBusyId = null);
    }
  }

  Future<void> _loadCommunities() async {
    if (mounted) {
      setState(() {
        loading = true;
        communitiesLoadFailed = false;
      });
    }
    try {
      final response = objects(
        await widget.api.request('GET', '/api/groups/public?limit=30&q='),
      );
      if (!mounted) return;
      setState(() {
        communities = response
            .where(
              (e) =>
                  e['id'] is num &&
                  e['name'] is String &&
                  e['visibility'] == 'public',
            )
            .toList();
        loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          communitiesLoadFailed = true;
          loading = false;
        });
      }
    }
  }

  Future<void> _join(Json group) async {
    final id = (group['id'] as num?)?.toInt();
    if (id == null || joiningId != null) return;
    setState(() {
      joiningId = id;
      notice = '';
    });
    try {
      final result = object(
        await widget.api.request('POST', '/api/groups/$id/join'),
      );
      if (!mounted) return;
      setState(() {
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
        setState(() => notice = tr(context, 'explore.communityJoinFailed'));
      }
    } finally {
      if (mounted) setState(() => joiningId = null);
    }
  }

  void _select(ExploreCategory next) {
    if (category == next) return;
    FocusScope.of(context).unfocus();
    _activate(next);
    setState(() => category = next);
    widget.onCategoryChanged?.call(next);
  }

  void _scanNearby() {
    _clearQuery();
    _activate(ExploreCategory.recent);
    setState(() {
      category = ExploreCategory.recent;
      scanRequest++;
    });
    widget.onCategoryChanged?.call(ExploreCategory.recent);
  }

  Widget _tabs() {
    if (MediaQuery.sizeOf(context).width <= 760) {
      return ColoredBox(
        color: _exploreTone(socoCanvas, SocoDarkColors.canvas),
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
    final surface = _exploreTone(Colors.white, SocoDarkColors.surface);
    final border = _exploreTone(const Color(0xFFE3E3F0), SocoDarkColors.line);
    final selectedFill = _exploreTone(purple, SocoDarkColors.primary);
    final neutralInk = _exploreTone(
      const Color(0xFF19233C),
      SocoDarkColors.ink,
    );
    return Container(
      key: const ValueKey('explore-fixed-tabs'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 0, 10),
      decoration: BoxDecoration(
        color: surface,
        border: Border(bottom: BorderSide(color: border)),
        boxShadow: _exploreOled
            ? null
            : const [
                BoxShadow(
                  color: Color(0x0A18274B),
                  blurRadius: 8,
                  offset: Offset(0, 3),
                ),
              ],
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

  bool get _exploreOled => Theme.of(context).brightness == Brightness.dark;

  Color _exploreTone(Color light, Color oled) => _exploreOled ? oled : light;

  Widget _section({required String heading, required Widget child}) => Material(
    color: _exploreTone(Colors.white, SocoDarkColors.surface),
    borderRadius: BorderRadius.circular(18),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            heading,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: _exploreTone(const Color(0xFF19233C), SocoDarkColors.ink),
            ),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    ),
  );

  Widget _link(String label, VoidCallback? onTap, {bool primary = false}) =>
      SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 44),
            foregroundColor: primary
                ? Colors.white
                : _exploreTone(purple, SocoDarkColors.accentText),
            backgroundColor: primary
                ? _exploreTone(purple, SocoDarkColors.primary)
                : _exploreTone(Colors.white, SocoDarkColors.surfaceSoft),
            side: BorderSide(
              color: primary
                  ? _exploreTone(purple, SocoDarkColors.primary)
                  : _exploreTone(const Color(0xFFE3E3F0), SocoDarkColors.line),
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Text(label, textAlign: TextAlign.center),
        ),
      );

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
            fontWeight: FontWeight.w800,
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
              style: TextStyle(color: muted),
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
            style: TextStyle(color: _exploreTone(muted, SocoDarkColors.muted)),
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
              child: Text(
                notice,
                style: TextStyle(
                  color: _exploreTone(purple, SocoDarkColors.accentText),
                ),
              ),
            ),
          ),
        // A failed refresh keeps the last loaded directory and offers Retry.
        if (communitiesLoadFailed) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              tr(context, 'explore.communityDirectoryUnavailable'),
              key: const ValueKey('explore-community-stale-error'),
              style: TextStyle(
                color: _exploreTone(muted, SocoDarkColors.muted),
              ),
            ),
          ),
          const SizedBox(height: 8),
          _link(tr(context, 'common.retry'), _loadCommunities),
          const SizedBox(height: 12),
        ],
        if (communities.isEmpty)
          Text(
            tr(context, 'explore.communityDirectoryEmpty'),
            style: TextStyle(color: _exploreTone(muted, SocoDarkColors.muted)),
          )
        else if (groups.isEmpty)
          Text(
            tr(context, 'explore.noMatchingChatGroups'),
            style: TextStyle(color: _exploreTone(muted, SocoDarkColors.muted)),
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
                    setState(() => topic = null);
                  },
                ),
                const SizedBox(width: 8),
                for (final option in topics) ...[
                  ChoiceChip(
                    label: Text(option),
                    selected: topic == option,
                    onSelected: (_) {
                      _clearQuery();
                      setState(() => topic = topic == option ? null : option);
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
            child: Container(
              key: ValueKey("explore-community-card-${group['id']}"),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _exploreOled ? SocoDarkColors.surfaceSoft : null,
                border: Border.all(
                  color: _exploreTone(
                    const Color(0xFFE3E3F0),
                    SocoDarkColors.line,
                  ),
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: const Color(0xFFEDEBFF),
                        child: Text(
                          (group['name'] as String).trim().isEmpty
                              ? '?'
                              : (group['name'] as String)
                                    .trim()
                                    .characters
                                    .first
                                    .toUpperCase(),
                          style: const TextStyle(
                            color: purple,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          group['name'].toString(),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if ((group['description']?.toString() ?? '').isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      group['description'].toString(),
                      style: TextStyle(
                        color: _exploreTone(muted, SocoDarkColors.muted),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    tr(context, 'explore.communityMemberCount').replaceAll(
                      '{count}',
                      (group['memberCount'] ?? 0).toString(),
                    ),
                    style: TextStyle(
                      color: _exploreTone(muted, SocoDarkColors.muted),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _link(
                    tr(
                      context,
                      joiningId == group['id']
                          ? 'explore.communityJoining'
                          : 'explore.communityJoin',
                    ),
                    joiningId == null ? () => _join(group) : null,
                    primary: true,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _nearYou() => _section(
    heading: tr(context, 'explore.nearYou'),
    child: Column(
      children: [
        Text(tr(context, 'explore.scanHint'), style: TextStyle(color: muted)),
        const SizedBox(height: 12),
        const AppIcon(LucideIcons.radar, color: purple, size: 68),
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
            Icons.person_add_alt_1_outlined,
          ),
          (
            ExploreCategory.posts,
            tr(context, 'explore.posts'),
            tr(context, 'explore.publicNearby'),
            Icons.article_outlined,
          ),
          (
            ExploreCategory.communities,
            tr(context, 'explore.communities'),
            tr(context, 'explore.interest'),
            Icons.groups_outlined,
          ),
          (
            ExploreCategory.recent,
            tr(context, 'explore.recent'),
            tr(context, 'explore.around'),
            Icons.location_on_outlined,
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
            leading: Icon(item.$4, color: purple),
            title: Text(item.$2),
            subtitle: Text(item.$3),
            trailing: const AppIcon(LucideIcons.arrowRight, size: 16),
            onTap: () => _select(item.$1),
          ),
        if (widget.onOpenMarket case final openMarket?)
          ListTile(
            key: const ValueKey('explore-shortcut-market'),
            contentPadding: EdgeInsets.zero,
            leading: const AppIcon(LucideIcons.shoppingBag, color: purple),
            title: Text(tr(context, 'explore.marketTitle')),
            subtitle: Text(tr(context, 'explore.marketHint')),
            trailing: const AppIcon(LucideIcons.arrowRight, size: 16),
            onTap: openMarket,
          ),
        ListTile(
          key: const ValueKey('explore-shortcut-saved-places'),
          contentPadding: EdgeInsets.zero,
          leading: const AppIcon(LucideIcons.bookmark, color: purple),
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
        if (mounted) setState(() => nearbyUsers = users);
      },
    ),
  };

  static String _count(num value) => value >= 1000
      ? '${(value / 1000).toStringAsFixed(value >= 10000 ? 0 : 1)}K'
      : '$value';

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
      MediaQuery.sizeOf(context).height >= 680;

  Widget _compactHeader(bool showSearch) => MobilePageHeader(
    title: tr(context, 'nav.exploreTab'),
    scene: SkyScene.explore,
    sceneHeight: _sceneHeight(showSearch),
    expandedSearch: widget.headerSearch,
    leading: widget.onBack == null
        ? null
        : IconButton(
            key: const ValueKey('explore-back'),
            tooltip: tr(context, 'ui.back'),
            onPressed: widget.onBack,
            icon: const AppIcon(LucideIcons.arrowLeft),
          ),
    actions: [
      if (widget.onSearchRequested != null)
        IconButton(
          key: const ValueKey('explore-search'),
          tooltip: tr(context, 'common.search'),
          onPressed: widget.onSearchRequested,
          icon: const AppIcon(LucideIcons.search, size: 22),
        ),
      _mapButton(),
    ],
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
                      fontSize: 28,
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
          if (showSearch)
            SizedBox(
              key: const ValueKey('explore-search-slot'),
              height: SocoTokens.touch,
              child: _searchField(),
            ),
        ],
      ),
    ),
  );

  double _sceneHeight(bool showSearch) => _showsPlace
      ? 256
      : showSearch
      ? 152
      : MobilePageHeader.shortScene;

  Widget _mapButton() {
    final label = tr(context, 'map.openMap');
    const ink = Color(0xFF1D4ED8);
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

  Widget _compactSectionTitle(
    String title,
    String action,
    VoidCallback onTap,
  ) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 2),
    child: Row(
      spacing: 8,
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: SocoTokens.subtitle,
              fontWeight: FontWeight.w700,
              color: _exploreTone(socoText, SocoDarkColors.ink),
            ),
          ),
        ),
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(44, 44),
            padding: EdgeInsets.zero,
          ),
          onPressed: onTap,
          child: Text(
            action,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: _exploreTone(socoBlue, SocoDarkColors.accentText),
            ),
          ),
        ),
      ],
    ),
  );

  BoxDecoration get _card => BoxDecoration(
    color: _exploreTone(Colors.white, SocoDarkColors.surface),
    borderRadius: BorderRadius.circular(20),
    border: Border.all(
      color: _exploreTone(const Color(0xFFEDF1F7), SocoDarkColors.line),
    ),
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
    final actionFill = filled
        ? _exploreTone(socoBlue, SocoDarkColors.primary)
        : _exploreTone(Colors.white, SocoDarkColors.surfaceSoft);
    final actionInk = filled
        ? Colors.white
        : _exploreTone(socoBlue, SocoDarkColors.accentText);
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
                    fontWeight: FontWeight.w800,
                    color: _exploreTone(socoText, SocoDarkColors.ink),
                  ),
                ),
                Text(
                  _personSubtitle(name, user),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: _exploreTone(socoMuted, SocoDarkColors.muted),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 38),
              child: Material(
                color: actionFill,
                shape: StadiumBorder(
                  side: BorderSide(
                    color: filled
                        ? actionFill
                        : _exploreTone(
                            const Color(0xFFD5DDF0),
                            SocoDarkColors.line,
                          ),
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
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: actionInk,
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
                      fontSize: 11.5,
                      color: _exploreTone(socoMuted, SocoDarkColors.muted),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    name.startsWith('#') ? name : '#$name',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: _exploreTone(socoText, SocoDarkColors.ink),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr(
                      context,
                      'explore.postCount',
                    ).replaceAll('{n}', _count(posts)),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: _exploreTone(socoMuted, SocoDarkColors.muted),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                color: _exploreOled ? SocoDarkColors.surfaceSoft : null,
                gradient: _exploreOled
                    ? null
                    : const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFFDDE7FF), Color(0xFFEADFFF)],
                      ),
              ),
              child: AppIcon(
                LucideIcons.hash,
                color: _exploreTone(socoBlue, SocoDarkColors.accentText),
              ),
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
                            color: _exploreTone(socoText, SocoDarkColors.ink),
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

  Widget _searchField() {
    final mutedInk = _exploreTone(socoMuted, SocoDarkColors.muted);
    final line = _exploreTone(const Color(0xFFEDF1F7), SocoDarkColors.line);
    return TextField(
      key: const ValueKey('explore-compact-search'),
      controller: _compactSearch,
      onChanged: (_) => setState(() {}),
      textInputAction: TextInputAction.search,
      style: const TextStyle(fontSize: 15),
      decoration: InputDecoration(
        hintText: tr(context, 'explore.searchHint'),
        hintStyle: TextStyle(color: mutedInk, fontSize: 14.5),
        prefixIcon: AppIcon(LucideIcons.search, color: mutedInk),
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_query.isNotEmpty)
              IconButton(
                key: const ValueKey('explore-clear'),
                tooltip: tr(context, 'explore.clear'),
                onPressed: _clearQuery,
                icon: AppIcon(LucideIcons.x, color: mutedInk),
              ),
            PopupMenuButton<ExploreCategory>(
              key: const ValueKey('explore-filter'),
              tooltip: tr(context, 'explore.scope'),
              icon: AppIcon(LucideIcons.slidersHorizontal, color: mutedInk),
              initialValue: category,
              onSelected: _select,
              itemBuilder: (context) => [
                for (final view in ExploreCategory.values)
                  if (view != ExploreCategory.interpretation)
                    PopupMenuItem(value: view, child: Text(titles[view.index])),
              ],
            ),
          ],
        ),
        filled: true,
        fillColor: _exploreTone(Colors.white, SocoDarkColors.surface),
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
          borderSide: BorderSide(color: line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
          borderSide: BorderSide(
            color: _exploreTone(socoBlue, SocoDarkColors.accentText),
          ),
        ),
      ),
    );
  }

  Future<List<Json>>? _publicPosts;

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
        _compactSectionTitle(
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

  Widget _compactAll() {
    final needle = _query.trim().toLowerCase();
    final mutedInk = _exploreTone(socoMuted, SocoDarkColors.muted);
    final line = _exploreTone(const Color(0xFFEDF1F7), SocoDarkColors.line);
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
          setState(() => _publicPosts = null);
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
                                fontWeight: FontWeight.w800,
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
            _compactSectionTitle(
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
              _compactSectionTitle(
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

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width <= 760;
    final showSearch = category != ExploreCategory.interpretation;
    final headerHeight = widget.headerSearch == null
        ? _sceneHeight(showSearch)
        : MobilePageHeader.height;
    return Material(
      color: _exploreTone(compact ? socoCanvas : canvas, SocoDarkColors.canvas),
      child: Column(
        children: [
          if (compact)
            AnimatedContainer(
              key: const ValueKey('mobile-header-slot'),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 540),
              curve: Curves.easeInOutCubic,
              height: widget.hideHeader ? 0 : headerHeight,
              child: ClipRect(
                clipper: SkySlotClipper(skyTopInset(context)),
                child: OverflowBox(
                  alignment: Alignment.bottomCenter,
                  minHeight: headerHeight,
                  maxHeight: headerHeight,
                  child: IgnorePointer(
                    ignoring: widget.hideHeader,
                    child: ExcludeSemantics(
                      excluding: widget.hideHeader,
                      child: AnimatedOpacity(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 540),
                        opacity: widget.hideHeader ? 0 : 1,
                        child: _compactHeader(showSearch),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          _tabs(),
          // Keep the Nearby scanner mounted when switching categories so an
          // active geolocation scan and its results are not discarded.
          Expanded(
            child: GestureDetector(
              onHorizontalDragEnd: MediaQuery.sizeOf(context).width <= 760
                  ? (details) => MobileSubtabBar.selectAdjacent(
                      index: category.index,
                      count: ExploreCategory.values.length,
                      velocity: details.primaryVelocity ?? 0,
                      onSelected: (index) =>
                          _select(ExploreCategory.values[index]),
                    )
                  : null,
              child: IndexedStack(
                index: category.index,
                children: [
                  for (final view in ExploreCategory.values)
                    TickerMode(
                      enabled: widget.visible && category == view,
                      child:
                          _visited.contains(view) ||
                              view == ExploreCategory.recent
                          ? _bodyFor(view)
                          : const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
