import 'package:flutter/material.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'core/theme/soco_tokens.dart';
import 'core/widgets/app_icon.dart';
import 'features/places/presentation/saved_places_screen.dart';
import 'core/widgets/mobile_subtab_bar.dart';

import 'api.dart';
import 'discover_screen.dart';
import 'features/interpretation/presentation/interpretation_screen.dart';
import 'localization.dart';
import 'soco_map_view.dart';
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

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  ExploreCategory category = ExploreCategory.all;
  int scanRequest = 0;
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
    'Tất cả',
    'Mọi người',
    'Bài viết',
    'Cộng đồng',
    'Gần đây',
    tr(context, 'calls.ambientTab'),
  ];
  static const purple = Color(0xFF4F46E5);
  static const canvas = Color(0xFFF6F6FB);
  static const muted = Color(0xFF5B5B7B);

  @override
  void initState() {
    super.initState();
    if (widget.interpretationRequest > 0) {
      category = ExploreCategory.interpretation;
    }
    _loadCommunities();
    _loadRelationships();
    _loadSuggestions();
    _loadTrending();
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

  Future<void> _loadRelationships() async {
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
    'accepted' => 'Nhắn tin',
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
        widget.onOpenConversation?.call(result);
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
    widget.onSearchScopeChanged?.call();
    setState(() => category = next);
    widget.onCategoryChanged?.call(next);
  }

  void _scanNearby() {
    if (category != ExploreCategory.recent) widget.onSearchScopeChanged?.call();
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
          useDarkPalette: _exploreOled,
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
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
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
        const Text(
          'Hôm nay bạn muốn khám phá gì?',
          style: TextStyle(
            color: Colors.white,
            fontSize: 24,
            height: 1.2,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Tìm người mới, kết nối cộng đồng và khám phá các bài viết công khai trên Sovo.',
          style: TextStyle(color: Color(0xFFEAE9FF), fontSize: 14),
        ),
        const SizedBox(height: 20),
        _link('Tìm người gần đây', _scanNearby, primary: true),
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
                    'Tham gia cộng đồng',
                    () => _select(ExploreCategory.communities),
                  ),
                ),
                SizedBox(
                  width: width,
                  child: _link(
                    'Xem bài viết mới',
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
        heading: 'Người nên kết nối',
        child: _suggestionsUnavailable(),
      );
    }
    if (peopleItems.isEmpty) {
      return _section(
        heading: 'Người nên kết nối',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Chưa có gợi ý kết nối',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Text(
              'Hãy quét ở mục Gần đây để tìm thêm bạn bè.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 12),
            _link('Khám phá gần đây', () => _select(ExploreCategory.recent)),
          ],
        ),
      );
    }
    final query = widget.query.trim().toLowerCase();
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
      heading: 'Người nên kết nối',
      child: Column(
        children: [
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
                  .contains(widget.query.trim().toLowerCase()),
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
                    widget.onSearchScopeChanged?.call();
                    setState(() => topic = null);
                  },
                ),
                const SizedBox(width: 8),
                for (final option in topics) ...[
                  ChoiceChip(
                    label: Text(option),
                    selected: topic == option,
                    onSelected: (_) {
                      widget.onSearchScopeChanged?.call();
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
    heading: 'Gần bạn',
    child: Column(
      children: [
        const Text(
          'Bật quét để thấy người đang ở trong bán kính bạn chọn.',
          style: TextStyle(color: muted),
        ),
        const SizedBox(height: 12),
        const Icon(Icons.radar_rounded, color: purple, size: 68),
        const SizedBox(height: 12),
        _link('Quét người gần đây', _scanNearby),
      ],
    ),
  );

  Widget _shortcuts() => _section(
    heading: 'Khám phá nhanh',
    child: Column(
      children: [
        for (final item in [
          (
            ExploreCategory.people,
            'Mọi người',
            'Kết nối mới',
            Icons.person_add_alt_1_outlined,
          ),
          (
            ExploreCategory.posts,
            'Bài viết',
            'Công khai quanh bạn',
            Icons.article_outlined,
          ),
          (
            ExploreCategory.communities,
            'Cộng đồng',
            'Nhóm cùng sở thích',
            Icons.groups_outlined,
          ),
          (
            ExploreCategory.recent,
            'Gần đây',
            'Người xung quanh',
            Icons.location_on_outlined,
          ),
          (
            ExploreCategory.interpretation,
            tr(context, 'calls.ambientTab'),
            tr(context, 'calls.ambientTitle'),
            Icons.translate_rounded,
          ),
        ])
          ListTile(
            key: ValueKey('explore-shortcut-${item.$1.name}'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(item.$4, color: purple),
            title: Text(item.$2),
            subtitle: Text(item.$3),
            trailing: const Icon(Icons.arrow_forward, size: 16),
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
                  heading: 'Bắt đầu khám phá Sovo',
                  child: Column(
                    children: [
                      _link('Quét người gần đây', _scanNearby),
                      const SizedBox(height: 8),
                      _link(
                        'Xem cộng đồng',
                        () => _select(ExploreCategory.communities),
                      ),
                    ],
                  ),
                ),
              _section(
                heading: 'Cộng đồng chủ đề',
                child: ExploreTopicCommunities(
                  key: topicPreviewKey,
                  api: widget.api,
                  query: widget.query,
                  enabled: category == ExploreCategory.all,
                  preview: true,
                  onOpenPost: widget.onOpenPost,
                ),
              ),
              if (communities.isNotEmpty || loading || communitiesLoadFailed)
                _section(heading: 'Nhóm chat', child: _communityList()),
              ExploreNearbyPosts(
                key: const ValueKey('explore-posts-preview'),
                api: widget.api,
                query: widget.query,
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
                heading: 'Mẹo kết nối',
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('• Hoàn thiện hồ sơ để mọi người dễ nhận ra bạn.'),
                    Text('• Quét gần đây để tìm kết nối mới.'),
                    Text('• Tham gia cộng đồng cùng sở thích.'),
                  ],
                ),
              ),
            ]),
    ExploreCategory.people => _scroll('people', [_people()]),
    ExploreCategory.posts => _scroll('posts', [
      ExploreNearbyPosts(
        key: const ValueKey('explore-posts-full'),
        api: widget.api,
        query: widget.query,
        preview: false,
        onViewAll: () {},
        onOpenPost: widget.onOpenPost,
      ),
    ]),
    ExploreCategory.communities => _scroll('communities', [
      _section(
        heading: 'Cộng đồng chủ đề',
        child: ExploreTopicCommunities(
          key: topicListKey,
          api: widget.api,
          query: widget.query,
          enabled: category == ExploreCategory.communities,
          onOpenPost: widget.onOpenPost,
        ),
      ),
      _section(heading: 'Nhóm chat', child: _communityList()),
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
      query: widget.query,
      onSearchScopeChanged: widget.onSearchScopeChanged,
      onOpenConversation: widget.onOpenConversation,
      scanRequest: scanRequest,
      onRelationshipChanged: _loadRelationships,
      onPeopleScanned: (users) {
        if (mounted) setState(() => nearbyUsers = users);
        _loadRelationships();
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

  Widget _compactHeader() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
    child: Row(
      children: [
        if (widget.onBack case final onBack?) ...[
          _roundButton(
            LucideIcons.arrowLeft,
            'Quay lại',
            onBack,
            key: const ValueKey('explore-back'),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Text(
            tr(context, 'nav.exploreTab'),
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: Theme.of(context).brightness == Brightness.dark
                  ? SocoDarkColors.ink
                  : socoText,
            ),
          ),
        ),
        if (widget.onSearchRequested case final onSearch?) ...[
          _roundButton(
            LucideIcons.search,
            tr(context, 'common.search'),
            onSearch,
            key: const ValueKey('explore-search'),
          ),
          const SizedBox(width: 8),
        ],
        _roundButton(
          LucideIcons.mapPin,
          tr(context, 'map.openMap'),
          _openMap,
          key: const ValueKey('explore-map'),
        ),
      ],
    ),
  );

  Widget _roundButton(
    IconData icon,
    String label,
    VoidCallback onTap, {
    Key? key,
  }) => Semantics(
    button: true,
    child: Tooltip(
      message: label,
      child: Material(
        color: Theme.of(context).brightness == Brightness.dark
            ? SocoDarkColors.surface
            : Colors.white,
        shape: CircleBorder(
          side: BorderSide(
            color: Theme.of(context).brightness == Brightness.dark
                ? SocoDarkColors.line
                : const Color(0xFFEDF1F7),
          ),
        ),
        child: InkWell(
          key: key,
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox.square(
            dimension: SocoTokens.touch,
            child: AppIcon(
              icon,
              size: 21,
              color: Theme.of(context).brightness == Brightness.dark
                  ? SocoDarkColors.accentText
                  : socoBlue,
            ),
          ),
        ),
      ),
    ),
  );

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
              fontSize: 17,
              fontWeight: FontWeight.w800,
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
                    '${index + 1} · Thịnh hành',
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
                    '${_count(posts)} bài viết',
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
                Icons.tag_rounded,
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
          appBar: AppBar(title: Text(tr(context, 'common.saved'))),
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
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        spacing: 8,
        children: [
          for (final item in actions)
            Expanded(
              child: Material(
                color: _exploreTone(Colors.white, SocoDarkColors.surface),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
                  side: BorderSide(
                    color: _exploreTone(socoLine, SocoDarkColors.line),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey(item.$1),
                  onTap: item.$5,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 3,
                      vertical: 10,
                    ),
                    child: Column(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: item.$4,
                            borderRadius: BorderRadius.circular(
                              SocoTokens.radiusMd,
                            ),
                          ),
                          child: AppIcon(
                            item.$3,
                            size: 18,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          tr(context, item.$2),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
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

  Widget _compactAll() {
    final needle = _compactSearch.text.trim().toLowerCase();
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
    return ListView(
      key: const ValueKey('explore-compact-all'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 130),
      children: [
        TextField(
          key: const ValueKey('explore-compact-search'),
          controller: _compactSearch,
          onChanged: (_) => setState(() {}),
          style: const TextStyle(fontSize: 15),
          decoration: InputDecoration(
            hintText: 'Tìm kiếm người quen, bạn chung...',
            hintStyle: TextStyle(color: mutedInk, fontSize: 14.5),
            prefixIcon: AppIcon(Icons.search, color: mutedInk),
            suffixIcon: AppIcon(Icons.tune_rounded, color: mutedInk),
            filled: true,
            fillColor: _exploreTone(Colors.white, SocoDarkColors.surface),
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide(color: line),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide(
                color: _exploreTone(socoBlue, SocoDarkColors.accentText),
              ),
            ),
          ),
        ),
        if (needle.isEmpty) ...[
          _compactShortcuts(),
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
          'Người quen có thể bạn biết',
          'Xem tất cả',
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
              'Chưa có gợi ý kết nối. Hãy thử quét ở mục Gần đây.',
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
            'Chủ đề thịnh hành',
            'Xem thêm',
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
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width <= 760;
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
              height: widget.hideHeader ? 0 : 60,
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.bottomCenter,
                  minHeight: 60,
                  maxHeight: 60,
                  child: IgnorePointer(
                    ignoring: widget.hideHeader,
                    child: _compactHeader(),
                  ),
                ),
              ),
            ),
          if (!compact || category != ExploreCategory.all) _tabs(),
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
                      child: _bodyFor(view),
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
