import 'features/feed/presentation/widgets/post_extras_view.dart';
import 'core/utils/post_extras.dart';
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:soco/core/widgets/soco_nav_clearance.dart';
import 'package:soco/core/theme/sovo_font.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'state/app_providers.dart';
import 'core/widgets/mobile_subtab_bar.dart';
import 'presentation/feed_list_presenter.dart';
import 'presentation/post_topic_picker.dart';
import 'package:mime/mime.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'feed_post_detail.dart';
import 'core/theme/soco_tokens.dart';
import 'core/widgets/app_icon.dart';
import 'features/feed/presentation/events_screen.dart';
import 'features/feed/presentation/feed_thread_composer.dart';
import 'features/feed/presentation/widgets/feed_attachment_image.dart';
import 'core/widgets/sovo_burst.dart';
import 'core/widgets/sovo_refresh.dart';
import 'features/feed/presentation/widgets/feed_post_media.dart';
import 'features/feed/presentation/widgets/post_stamp.dart';
import 'features/feed/presentation/widgets/story_postcard.dart';
import 'features/feed/presentation/widgets/feed_thread_parts.dart';
import 'features/feed/presentation/widgets/post_background.dart';
import 'features/feed/models/post_reaction.dart';
import 'features/feed/presentation/widgets/feed_post_author_line.dart';
import 'public_post_location.dart';
import 'post_map_picker.dart';
import 'feed_story_create_sheet.dart';
import 'feed_story_viewer.dart';
import 'feed_post_links.dart';
import 'feed_post_share_sheet.dart';
import 'feed_visitor_profile.dart';
import 'localization.dart';
import 'core/utils/locale_number.dart';
import 'widgets.dart';
import 'core/theme/sovo_colors.dart';
import 'core/widgets/sky_app_bar.dart';
import 'core/widgets/sky_scene.dart';
import 'core/theme/sovo_hues.dart';

class FeedScreen extends ConsumerStatefulWidget {
  const FeedScreen({
    super.key,
    required this.api,
    required this.query,
    this.createRequest = 0,
    this.scrollTopRequest = 0,
    this.openPostRequest = 0,
    this.openPostId,
    this.showCommunities = false,
    this.onToggleCommunities,
    this.onOpenConversation,
    this.onOpenOwnProfile,
    this.headerBuilder,
    this.headerScrolls = false,
  });

  final Api api;
  final String query;
  final int createRequest;

  /// Bumped by the shell's back-to-top arrow to bring the timeline home.
  final int scrollTopRequest;
  final int openPostRequest;
  final int? openPostId;
  final bool showCommunities;
  final VoidCallback? onToggleCommunities;
  final ValueChanged<Json>? onOpenConversation;
  final VoidCallback? onOpenOwnProfile;

  /// Compact shell header. Receives the story tray while the timeline shows.
  final Widget Function(Widget? stories)? headerBuilder;

  /// Puts the header at the top of the timeline, so it scrolls away with the
  /// posts and is back as soon as the reader returns to the top. The page
  /// never resizes or jumps while the header comes and goes.
  final bool headerScrolls;

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

/// Lets the header's sky keep painting behind the status bar while the
/// timeline sits at its top, and clips posts out of it once scrolled.
class _StatusBarSkyClip extends CustomClipper<Rect> {
  _StatusBarSkyClip(this.controller, this.inset) : super(reclip: controller);

  final ScrollController controller;
  final double inset;

  @override
  Rect getClip(Size size) {
    // A second timeline can be attached for a frame while views swap.
    final position = controller.positions.lastOrNull;
    final offset = position != null && position.hasPixels
        ? position.pixels
        : 0.0;
    final above = (inset - offset).clamp(0.0, inset).toDouble();
    return Rect.fromLTRB(0, -above, size.width, size.height);
  }

  @override
  bool shouldReclip(_StatusBarSkyClip old) =>
      old.controller != controller || old.inset != inset;
}

class _FeedScreenState extends ConsumerState<FeedScreen> {
  final postController = TextEditingController();
  final _postTranslationCache = <(String, String), Future<String>>{};
  final postFocusNode = FocusNode();
  final _timeline = ScrollController();
  List<Json> posts = [];
  List<Json> stories = [];
  List<Json> attachments = [];
  List<Json> savedPosts = [];
  bool showingSaved = false;
  bool loadingCommunities = false;
  bool moreCommunities = false;
  List<Json> communities = [];
  Json? activeCommunity;
  List<String>? postTopic;
  List<Json> communityPosts = [];
  bool communityPostsBusy = false;
  bool communityPostsMore = false;
  bool communityPostsFailed = false;
  bool _retryCommunityPostsAppend = false;
  int communityRevision = 0;
  String communityError = '';
  bool morePosts = false;
  bool moreSaved = false;
  bool loadingMore = false;
  bool _autoPageBlocked = false;
  bool _pageScheduled = false;
  String postVisibility = 'public';
  String postBackground = '';
  String checkInLocation = '';
  String feelingLine = '';
  List<String> taggedUsernames = [];
  bool loading = true;
  bool posting = false;
  bool uploading = false;
  final _pendingReactions = <int>{};

  /// When the user last turned a post's heart on, by post id.
  final _likeBursts = <int, DateTime>{};
  String error = '';
  Timer? _searchDebounce;
  int _searchRevision = 0;
  List<Json> _searchResults = [];
  bool _searching = false, _searchMore = false;
  String _searchError = '';
  bool get _searchActive =>
      !widget.showCommunities && widget.query.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _load();
    if (_searchActive) _schedulePostSearch();
    if (widget.openPostRequest > 0 && widget.openPostId != null) {
      final id = widget.openPostId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.openPostId == id) _openOriginalPost({'id': id});
      });
    }
  }

  @override
  void didUpdateWidget(covariant FeedScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != oldWidget.query ||
        widget.showCommunities != oldWidget.showCommunities) {
      _autoPageBlocked = false;
      _schedulePostSearch();
    }
    if (widget.scrollTopRequest != oldWidget.scrollTopRequest &&
        _timeline.hasClients) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _timeline.jumpTo(_timeline.position.minScrollExtent);
      } else {
        _timeline.animateTo(
          _timeline.position.minScrollExtent,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
        );
      }
    }
    if (widget.createRequest != oldWidget.createRequest) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openComposer();
      });
    }
    if (!widget.showCommunities && oldWidget.showCommunities) {
      communityRevision++;
      activeCommunity = null;
      communityPosts = [];
      communityPostsBusy = false;
    }
    if (widget.showCommunities && !oldWidget.showCommunities) {
      _loadCommunities();
    }
    if (widget.openPostRequest != oldWidget.openPostRequest &&
        widget.openPostId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openOriginalPost({'id': widget.openPostId});
      });
    }
  }

  String _filter = 'feed.forYouTab';
  int _feedRevision = 0;
  Set<String> _friendAuthors = const {};
  bool get _friendsOnly => _filter == 'feed.postCompose.friends';
  bool get _connections => _friendsOnly || _filter == 'feed.followingTab';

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
      setState(() => _filter = key);
      if (previous != _connections || wasFriends != _friendsOnly) {
        setState(() {
          posts = [];
          morePosts = false;
          loading = true;
          loadingMore = false;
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
    final revision = ++_feedRevision;
    final friendsOnly = _friendsOnly;
    _autoPageBlocked = false;
    // The posts' translation button needs the preferences too.
    if (ref.read(preferencesProvider).hasError) {
      ref.invalidate(preferencesProvider);
    }
    try {
      // FeedNotifier isolates optional Story failures from the post list.
      ref.invalidate(feedProvider);
      final snapshot = await ref.read(feedProvider.future);
      if (!mounted || revision != _feedRevision) return;
      final friendAuthors = <String>{};
      if (friendsOnly) {
        // Following can include followed topics as well as accepted friends.
        final friends = objects(
          await widget.api.request('GET', '/api/friends'),
        );
        if (!mounted || revision != _feedRevision) return;
        for (final friend in friends) {
          final username = friend['username'];
          if (username is String && username.isNotEmpty) {
            friendAuthors.add(username);
          }
          if (widget.api.isDemo) {
            final name = friend['displayName'];
            if (name is String && name.isNotEmpty) friendAuthors.add(name);
          }
        }
      }
      final timeline = friendsOnly && friendAuthors.isEmpty
          ? <Json>[]
          : _connections
          ? objects(
              await widget.api.request(
                'GET',
                '/api/posts?scope=following&limit=15',
              ),
            )
          : snapshot.posts.map((post) => post.toJson()).toList();
      if (!mounted || revision != _feedRevision) return;
      setState(() {
        _friendAuthors = friendAuthors;
        posts = timeline;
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
    final switching = activeCommunity?['id'] != id;
    final before = append ? '&before=${communityPosts.last['id']}' : '';
    setState(() {
      activeCommunity = room;
      communityPostsBusy = true;
      communityPostsFailed = false;
      _retryCommunityPostsAppend = false;
      if (switching) {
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
        final known = append
            ? communityPosts.map((p) => p['id']).toSet()
            : <Object?>{};
        final fresh = result.where((p) => known.add(p['id'])).toList();
        communityPosts = append ? [...communityPosts, ...fresh] : fresh;
        communityPostsMore = result.length == 15 && fresh.isNotEmpty;
      });
    } catch (_) {
      if (mounted && revision == communityRevision) {
        setState(() {
          communityPostsFailed = true;
          _retryCommunityPostsAppend = append;
        });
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

  Widget _communitiesPanel() {
    final query = widget.query.trim().toLowerCase();
    final visible =
        communities
            .where(
              (room) => (room['name']?.toString() ?? '').toLowerCase().contains(
                query,
              ),
            )
            .toList()
          ..sort(
            (a, b) => (a['name']?.toString() ?? '').compareTo(
              b['name']?.toString() ?? '',
            ),
          );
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
          if (moreCommunities)
            TextButton(
              key: const ValueKey('feed-communities-load-more'),
              onPressed: loadingCommunities
                  ? null
                  : () => _loadCommunities(append: true),
              child: Text(tr(context, 'feedx.moreCommunities')),
            ),
          if (communityError.isNotEmpty)
            TextButton(
              onPressed: loadingCommunities ? null : () => _loadCommunities(),
              child: Text(tr(context, 'ui.retry')),
            ),
        ],
      ),
    );
  }

  Future<void> _loadSaved({bool append = false}) async {
    if (loadingMore) return;
    if (!append) _autoPageBlocked = false;
    setState(() => loadingMore = true);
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
      _show(err.toString());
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
    final scope = showingSaved ? '&scope=saved' : '';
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
        setState(() => _searchError = tr(context, 'feedx.searchFailed'));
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
    if (posts.isEmpty || !morePosts) return;
    final revision = _feedRevision;
    final scope = _connections ? '&scope=following' : '';
    setState(() => loadingMore = true);
    try {
      final before = posts.last['id'];
      final items = objects(
        await widget.api.request(
          'GET',
          '/api/posts?limit=15&before=$before$scope',
        ),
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
      if (mounted && revision == _feedRevision) {
        setState(() => loadingMore = false);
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

  Widget _feedWidth(Widget child) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );

  void _applyUpdatedPost(Json updated) {
    if (!mounted) return;
    final id = updated['id'];
    setState(() {
      posts = [
        for (final p in posts)
          if (p['id'] == id) updated else p,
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

  Future<Json?> _pickAndUpload(
    String scope, {
    bool multiple = false,
    PlatformFile? selectedFile,
  }) async {
    if (uploading || posting) return null;
    setState(() => uploading = true);
    try {
      final picked = selectedFile != null
          ? <PlatformFile>[selectedFile]
          : multiple
          ? await FilePicker.pickFiles(type: FileType.media)
          : <PlatformFile>[];
      if (!multiple && selectedFile == null) {
        final file = await FilePicker.pickFile(type: FileType.media);
        if (file != null) picked.add(file);
      }
      if (picked.isEmpty || !mounted) return null;
      Json? first;
      for (final file in picked.take(scope == 'feed' ? 12 : 1)) {
        final bytes = await file.readAsBytes();
        final uploaded = await widget.api.upload(
          scope,
          file.name,
          lookupMimeType(file.name, headerBytes: bytes) ??
              'application/octet-stream',
          bytes,
        );
        if (!mounted) return first;
        first ??= uploaded;
        if (scope == 'feed') attachments.add(uploaded);
      }
      if (mounted) setState(() {});
      return first;
    } catch (value) {
      _show(value.toString());
      return null;
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  Future<bool> _createPost() async {
    final text = postController.text.trim();
    final content = [
      if (checkInLocation.trim().isNotEmpty) '📍 ${checkInLocation.trim()}',
      if (taggedUsernames.isNotEmpty)
        '👥 Cùng với ${taggedUsernames.map((name) => '@$name').join(', ')}',
      if (feelingLine.isNotEmpty) feelingLine,
      if (text.isNotEmpty) text,
    ].join('\n');
    if (posting || uploading || (content.isEmpty && attachments.isEmpty)) {
      return false;
    }
    if (content.runes.length > 5000) {
      _show(tr(context, 'feedx.tooLong'));
      return false;
    }
    final topics = postTopic == null ? null : List<String>.of(postTopic!);
    if (topics != null &&
        (topics.isEmpty ||
            topics.length > 5 ||
            topics.any(
              (name) => name.trim().isEmpty || name.runes.length > 80,
            ))) {
      _show(tr(context, 'feedx.topicNeeded'));
      return false;
    }
    final visibility = topics == null ? postVisibility : 'public';
    final payloadAttachments = List<Json>.of(attachments);
    final background = postBackground;
    setState(() => posting = true);
    try {
      final location = visibility == 'public'
          ? await capturePublicPostLocation()
          : null;
      if (!mounted) return false;
      final post = object(
        await widget.api.request('POST', '/api/posts', {
          'content': content,
          'attachments': payloadAttachments,
          'visibility': visibility,
          'background': background,
          'topics': ?topics,
          'publishLocation': ?location,
        }),
      );
      if (!mounted) return false;
      setState(() {
        posts = [post, ...posts];
        if (activeCommunity != null &&
            post['communityId'] == activeCommunity?['id']) {
          communityPosts = [post, ...communityPosts];
        }
        postTopic = null;
        postController.clear();
        attachments = [];
        postBackground = '';
        checkInLocation = '';
        feelingLine = '';
        taggedUsernames = [];
      });
      return true;
    } on PublicPostLocationPermissionDenied {
      rethrow;
    } catch (value) {
      _show(value.toString());
      return false;
    } finally {
      if (mounted) setState(() => posting = false);
    }
  }

  Future<bool> _publishMediaStory(PlatformFile file) async {
    final media = await _pickAndUpload('story', selectedFile: file);
    if (!mounted) return false;
    if (media == null) return false;
    try {
      final story = object(
        await widget.api.request('POST', '/api/stories', {'attachment': media}),
      );
      if (mounted) {
        setState(() => stories = [story, ...stories]);
        ref.invalidate(storiesProvider);
      }
      return true;
    } catch (error) {
      _show(tr(context, 'feedx.storyFailed'));
      return false;
    }
  }

  Future<bool> _publishTextStory(String text, String background) async {
    try {
      final story = object(
        await widget.api.request('POST', '/api/stories', {
          'text': text.trim(),
          'background': background,
        }),
      );
      if (mounted) {
        setState(() => stories = [story, ...stories]);
        ref.invalidate(storiesProvider);
      }
      return true;
    } catch (error) {
      _show(tr(context, 'feedx.storyFailed'));
      return false;
    }
  }

  Future<void> _createStory() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => FeedStoryCreateSheet(
          onCreateMedia: _publishMediaStory,
          onCreateText: _publishTextStory,
        ),
      ),
    );
  }

  Json _latestReactionPost(Json fallback) {
    for (final list in [posts, communityPosts, _searchResults, savedPosts]) {
      for (final item in list) {
        if (item['id'] == fallback['id']) return item;
      }
    }
    return fallback;
  }

  Future<void> _like(
    Json post, {
    String emoji = '👍',
    ValueChanged<Json>? onPatch,
  }) async {
    if (!mounted || post['repostKind'] == 'quick') return;
    final current = _latestReactionPost(post);
    final id = (current['id'] as num).toInt();
    if (_pendingReactions.contains(id)) return;
    final previous = postReactionFields(current);
    final optimistic = optimisticPostReaction(current, emoji);
    final api = widget.api;
    final epoch = api.generation;
    bool isCurrent() =>
        mounted && identical(widget.api, api) && api.generation == epoch;
    void apply(Json fields) {
      if (!isCurrent()) return;
      _applyUpdatedPost({..._latestReactionPost(current), ...fields});
      onPatch?.call(fields);
    }

    bool on(Json fields) =>
        fields['liked'] == true ||
        (fields['myReaction'] ?? '').toString().isNotEmpty;
    final turningOn = !on(current) && on({...current, ...optimistic});
    setState(() {
      _pendingReactions.add(id);
      _likeBursts.removeWhere(
        (_, start) => DateTime.now().difference(start) > SovoBurst.duration,
      );
      if (turningOn) _likeBursts[id] = DateTime.now();
    });
    if (turningOn) unawaited(HapticFeedback.lightImpact());
    apply(optimistic);
    try {
      final updated = object(
        await api.request(
          'POST',
          '/api/posts/$id/${emoji == '👍' ? 'like' : 'reactions'}',
          emoji == '👍' ? null : {'emoji': emoji},
        ),
      );
      if (!isCurrent()) return;
      if (updated['id'] != id ||
          updated['liked'] is! bool ||
          updated['likes'] is! num) {
        throw ApiError(tr(context, 'feedx.reactionFailed'));
      }
      apply(postReactionFields(updated));
    } catch (error) {
      if (!isCurrent()) return;
      final latest = _latestReactionPost({...current, ...optimistic});
      if (matchesPostReaction(latest, optimistic)) {
        apply(previous);
      } else {
        onPatch?.call(postReactionFields(latest));
      }
      // Read back the canonical state; never replay a non-idempotent toggle.
      try {
        final fresh = object(await api.request('GET', '/api/posts/$id'));
        if (fresh['id'] == id &&
            fresh['liked'] is bool &&
            fresh['likes'] is num) {
          apply(postReactionFields(fresh));
        }
      } catch (_) {
        // Offline: keep the rollback until the next successful feed refresh.
      }
      if (isCurrent()) _show(error.toString());
    } finally {
      if (isCurrent()) setState(() => _pendingReactions.remove(id));
    }
  }

  Future<void> _openVisitor(String username) async {
    final safe = username.trim();
    if (safe.isEmpty || !mounted) return;
    if (safe == widget.api.user['username']) {
      widget.onOpenOwnProfile?.call();
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => FeedVisitorProfile(
          api: widget.api,
          username: safe,
          onOpenConversation: (room) => widget.onOpenConversation?.call(room),
          onOpenPost: _openPostDetail,
        ),
      ),
    );
  }

  Future<void> _sharePost(Json post) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => FeedPostShareSheet(
        api: widget.api,
        post: post,
        onRepostChanged: (updated) async {
          _applyUpdatedPost(updated);
          await _load();
        },
        onReact: (emoji) => _like(_latestReactionPost(post), emoji: emoji),
        onToggleSave: () => _postAction(_latestReactionPost(post), 'save'),
      ),
    );
  }

  Future<void> _openOriginalPost(Json original) async {
    final id = (original['id'] as num?)?.toInt();
    if (id == null) return;
    try {
      final post = object(await widget.api.request('GET', '/api/posts/$id'));
      if (mounted) await _openPostDetail(post);
    } catch (error) {
      _show(tr(context, 'feedx.originalGone'));
    }
  }

  Future<void> _openPostDetail(Json post) async {
    if (!mounted) return;
    final profileName = await showDialog<String>(
      context: context,
      useSafeArea: false,
      barrierDismissible: true,
      builder: (_) => FeedPostDetail(
        key: ValueKey('post-detail-${post['id']}'),
        api: widget.api,
        initialPost: post,
        onUpdate: _applyUpdatedPost,
        onReaction: (emoji, onPatch) =>
            _like(_latestReactionPost(post), emoji: emoji, onPatch: onPatch),
        onShare: _sharePost,
        onPostAction: (detail, action) => action == 'options'
            ? _showPostOptions(detail)
            : _postAction(detail, action),
        onCommentAction: _manageComment,
      ),
    );
    if (!mounted || profileName == null || profileName.isEmpty) return;
    // The PWA fixes #192 close details before opening visitor profiles.
    // Awaiting showDialog guarantees the post dialog is gone first.
    await _openVisitor(profileName);
  }

  List<List<Json>> _storyGroups(Set<int> seen) {
    final byAuthor = <String, List<Json>>{};
    int time(Json story) =>
        DateTime.tryParse(
          story['createdAt']?.toString() ?? '',
        )?.millisecondsSinceEpoch ??
        0;
    for (final story in stories) {
      (byAuthor[story['author']?.toString() ?? ''] ??= []).add(story);
    }
    final groups = byAuthor.values.toList();
    for (final group in groups) {
      group.sort((a, b) => time(a).compareTo(time(b)));
    }
    bool own(List<Json> group) =>
        group.first['author'] == widget.api.user['username'];
    bool unseen(List<Json> group) =>
        group.any((story) => !seen.contains(story['id']));
    groups.sort((a, b) {
      if (own(a) != own(b)) return own(a) ? -1 : 1;
      if (unseen(a) != unseen(b)) return unseen(a) ? -1 : 1;
      return time(b.last).compareTo(time(a.last));
    });
    return groups;
  }

  Widget _storyTray() {
    final seen = ref.watch(seenStoriesProvider).value ?? const <int>{};
    final groups = _storyGroups(seen);
    final user = widget.api.user;
    const tilts = [-3.0, 2.0, -2.0, 3.0];
    return Align(
      alignment: Alignment.topCenter,
      heightFactor: 1,
      child: SizedBox(
        height: StoryPostcard.height + 10,
        child: ListView(
          key: const PageStorageKey('feed-story-tray'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
          children: [
            StoryPostcard(
              key: const ValueKey('story-create-card'),
              label: tr(context, 'feed.createStory'),
              onTap: uploading ? null : _createStory,
              create: true,
              busy: uploading,
              author: user['username']?.toString() ?? '',
              displayName: user['displayName']?.toString() ?? '',
            ),
            for (final (index, group) in groups.indexed)
              StoryPostcard(
                key: ValueKey('story-group-${group.first['author']}'),
                label: group.first['author'] == user['username']
                    ? tr(context, 'feed.yourStory')
                    : (group.first['authorDisplayName']?.toString() ??
                          group.first['author']?.toString() ??
                          ''),
                author: group.first['author']?.toString() ?? '',
                displayName:
                    group.first['authorDisplayName']?.toString() ??
                    group.first['author']?.toString() ??
                    '',
                tilt: tilts[index % tilts.length],
                fetchProfileImage: !widget.api.isDemo,
                unseen: group.any((story) => !seen.contains(story['id'])),
                onTap: () => _showStory(
                  group.firstWhere(
                    (story) => !seen.contains(story['id']),
                    orElse: () => group.first,
                  ),
                ),
                media: _storyPhoto(group.last),
                text: group.last['text']?.toString() ?? '',
                colors:
                    storyBackgrounds[group.last['background']] ??
                    storyBackgrounds['indigo']!,
              ),
          ],
        ),
      ),
    );
  }

  Widget? _storyPhoto(Json story) {
    final media = story['attachment'];
    if (media is! Map || media['kind'] != 'image') return null;
    return FeedAttachmentImage(
      attachment: object(media),
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) =>
          const ColoredBox(color: SovoHues.postcardIndigo),
    );
  }

  void _showStory(Json story) {
    final seen = ref.read(seenStoriesProvider).value ?? const <int>{};
    final snapshot = _storyGroups(seen).expand((group) => group).toList();
    final index = snapshot.indexWhere((item) => item['id'] == story['id']);
    if (index < 0) return;
    showDialog<void>(
      context: context,
      barrierColor: Colors.black,
      builder: (_) => FeedStoryViewer(
        api: widget.api,
        stories: snapshot,
        initialIndex: index,
        onSeen: (id) {
          if (mounted) {
            unawaited(ref.read(seenStoriesProvider.notifier).markSeen(id));
          }
        },
        onDelete: (story) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _deleteStory(story);
          });
        },
        onProfile: (author) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _openVisitor(author);
          });
        },
        onConversation: (room) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onOpenConversation?.call(room);
          });
        },
      ),
    );
  }

  Future<void> _deleteStory(Json story) async {
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(tr(context, 'feedx.storyDelete')),
            content: Text(tr(context, 'feedx.storyDeleteBody')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr(context, 'common.cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr(context, 'ui.delete')),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    try {
      await widget.api.request('DELETE', '/api/stories/${story['id']}');
      if (mounted) {
        setState(
          () => stories.removeWhere((item) => item['id'] == story['id']),
        );
        ref.invalidate(storiesProvider);
      }
    } catch (value) {
      _show(value.toString());
    }
  }

  Future<Json?> _manageComment(Json post, Json comment, String action) async {
    final postId = (post['id'] as num).toInt();
    final commentId = (comment['id'] as num).toInt();
    if (action == 'report') {
      await _reportFeedTarget(
        targetType: 'comment',
        targetId: commentId,
        title: tr(context, 'feed.reportComment'),
      );
      return null;
    }
    if (action == 'delete') {
      final confirmed =
          await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(tr(context, 'feedx.commentDelete')),
              content: Text(tr(context, 'feedx.commentDeleteBody')),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(tr(context, 'common.cancel')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(tr(context, 'ui.delete')),
                ),
              ],
            ),
          ) ??
          false;
      if (!confirmed) return null;
      try {
        return object(
          await widget.api.request(
            'DELETE',
            '/api/posts/$postId/comments/$commentId',
          ),
        );
      } catch (err) {
        _show(err.toString());
        return null;
      }
    }
    if (action == 'edit') {
      final editor = TextEditingController(
        text: comment['content']?.toString() ?? '',
      );
      final content = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr(context, 'feedx.commentEdit')),
          content: TextField(
            controller: editor,
            minLines: 2,
            maxLines: 5,
            maxLength: 1000,
            decoration: InputDecoration(
              hintText: tr(context, 'feedx.commentHint'),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr(context, 'common.cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, editor.text.trim()),
              child: Text(tr(context, 'places.save')),
            ),
          ],
        ),
      );
      editor.dispose();
      if (content == null || content.isEmpty) return null;
      try {
        return object(
          await widget.api.request(
            'PATCH',
            '/api/posts/$postId/comments/$commentId',
            {'content': content},
          ),
        );
      } catch (err) {
        _show(err.toString());
        return null;
      }
    }
    return null;
  }

  Future<void> _showPostOptions(Json post) async {
    final mine = post['author'] == widget.api.user['username'];
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: context.sovo.surface,
      builder: (sheetContext) {
        Widget option(
          String key,
          IconData icon,
          String label, {
          bool danger = false,
        }) {
          final ink = danger ? colors.error : (context.sovo.text);
          return ListTile(
            leading: AppIcon(icon, size: 22, color: ink),
            title: Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: ink,
              ),
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            minTileHeight: 52,
            onTap: () {
              Navigator.pop(sheetContext);
              _postAction(post, key);
            },
          );
        }

        return Padding(
          key: const ValueKey('feed-post-options-sheet'),
          padding: const EdgeInsets.only(bottom: 15),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 13),
                child: Text(
                  tr(sheetContext, 'feed.postOptions'),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: context.sovo.text,
                  ),
                ),
              ),
              option(
                'save',
                LucideIcons.bookmark,
                post['saved'] == true
                    ? tr(context, 'feedx.unsave')
                    : tr(context, 'feed.savePost'),
              ),
              option('share', LucideIcons.share2, tr(context, 'feedx.share')),
              option('copy', LucideIcons.link, tr(context, 'feedx.copyLink')),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 18, vertical: 7),
                child: Divider(height: 1),
              ),
              if (mine) ...[
                if (post['repostKind'] != 'quick')
                  option('edit', LucideIcons.pencil, tr(context, 'feedx.edit')),
                option(
                  'delete',
                  LucideIcons.trash2,
                  post['repostKind'] == 'quick'
                      ? tr(context, 'feed.shareSheet.undoRepost')
                      : tr(context, 'feedx.delete'),
                  danger: true,
                ),
              ] else
                option('report', LucideIcons.flag, tr(context, 'feedx.report')),
            ],
          ),
        );
      },
    );
  }

  Future<void> _postAction(Json post, String action) async {
    final id = (post['id'] as num).toInt();
    switch (action) {
      case 'share':
        try {
          final box = context.findRenderObject() as RenderBox?;
          await SharePlus.instance.share(
            ShareParams(
              text: postShareUri(
                id,
                username: post['author']?.toString(),
              ).toString(),
              sharePositionOrigin: box == null
                  ? const Rect.fromLTWH(0, 0, 1, 1)
                  : box.localToGlobal(Offset.zero) & box.size,
            ),
          );
        } catch (err) {
          _show(tr(context, 'feedx.shareFailed'));
        }
        return;
      case 'copy':
        final link = postShareUri(
          id,
          username: post['author']?.toString(),
        ).toString();
        await Clipboard.setData(ClipboardData(text: link));
        _show(tr(context, 'feedx.linkCopied'));
        return;
      case 'save':
        try {
          final updated = object(
            await widget.api.request('POST', '/api/posts/$id/save'),
          );
          _applyUpdatedPost(updated);
          _show(
            updated['saved'] == true
                ? tr(context, 'feedx.saved')
                : tr(context, 'feedx.unsaved'),
          );
        } catch (err) {
          _show(err.toString());
        }
        return;
      case 'delete':
        final yes =
            await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(
                  post['repostKind'] == 'quick'
                      ? tr(context, 'feedx.undoRepostAsk')
                      : tr(context, 'feedx.deleteAsk'),
                ),
                content: Text(
                  post['repostKind'] == 'quick'
                      ? tr(context, 'feedx.undoRepostBody')
                      : tr(context, 'feedx.deleteBody'),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text(tr(context, 'common.cancel')),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(
                      post['repostKind'] == 'quick'
                          ? tr(context, 'feed.shareSheet.undoRepost')
                          : tr(context, 'ui.delete'),
                    ),
                  ),
                ],
              ),
            ) ??
            false;
        if (!yes) return;
        try {
          await widget.api.request('DELETE', '/api/posts/$id');
          if (mounted) {
            setState(() {
              posts.removeWhere((item) => item['id'] == id);
              communityPosts.removeWhere((item) => item['id'] == id);
              savedPosts.removeWhere((item) => item['id'] == id);
            });
          }
          _show(
            post['repostKind'] == 'quick'
                ? tr(context, 'feedx.repostRemoved')
                : tr(context, 'feedx.deleted'),
          );
          if (post['repostKind'] == 'quick') await _load();
        } catch (err) {
          _show(err.toString());
        }
        return;
      case 'report':
        await _reportFeedTarget(
          targetType: 'post',
          targetId: id,
          title: tr(context, 'feedx.report'),
        );
        return;
      case 'edit':
        var editCheckIn = namedPostCheckIn(post);
        final extras = PostExtras.parse(post['content']?.toString() ?? '');
        final initialText = extras.caption;
        var editedText = initialText;
        var visibility = post['visibility']?.toString() ?? 'public';
        var background = post['background']?.toString() ?? '';
        var busy = false;
        var locationDenied = false;
        final requiresLocationForPublic =
            post['visibility'] != null && post['visibility'] != 'public';
        await showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setSheetState) => Padding(
              padding: EdgeInsets.fromLTRB(
                18,
                18,
                18,
                MediaQuery.viewInsetsOf(ctx).bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      tr(context, 'feedx.edit'),
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      initialValue: initialText,
                      onChanged: (value) => editedText = value,
                      maxLines: 5,
                      minLines: 2,
                      maxLength: 5000,
                      decoration: InputDecoration(
                        labelText: tr(context, 'feedx.editField'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButton<String>(
                      value: visibility,
                      isExpanded: true,
                      items: [
                        DropdownMenuItem(
                          value: 'public',
                          child: Text(
                            '🌐 ${tr(ctx, 'feed.postCompose.public')}',
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'friends',
                          child: Text(
                            '👥 ${tr(ctx, 'feed.postCompose.friends')}',
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'private',
                          child: Text(
                            '🔒 ${tr(ctx, 'feed.postCompose.private')}',
                          ),
                        ),
                      ],
                      onChanged: busy
                          ? null
                          : (value) {
                              if (value != null) {
                                setSheetState(() {
                                  visibility = value;
                                  locationDenied = false;
                                });
                              }
                            },
                    ),
                    Wrap(
                      spacing: 7,
                      children: [
                        for (final item in [
                          '',
                          'violet',
                          'blue',
                          'sunset',
                          'mint',
                          'night',
                        ])
                          ChoiceChip(
                            label: Text(
                              tr(ctx, switch (item) {
                                'violet' => 'feedx.bgViolet',
                                'blue' => 'feedx.bgBlue',
                                'sunset' => 'feedx.bgSunset',
                                'mint' => 'feedx.bgMint',
                                'night' => 'feedx.bgNight',
                                _ => 'feedx.bgNone',
                              }),
                            ),
                            selected: background == item,
                            onSelected: busy
                                ? null
                                : (_) => setSheetState(() => background = item),
                          ),
                      ],
                    ),
                    if (visibility != 'public')
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () async {
                                final result = await choosePostMapLocation(
                                  ctx,
                                  editCheckIn,
                                );
                                if (result != null && ctx.mounted) {
                                  setSheetState(() => editCheckIn = result);
                                }
                              },
                        icon: const AppIcon(LucideIcons.mapPin),
                        label: Text(
                          editCheckIn.isEmpty
                              ? tr(context, 'feedx.pickOnMap')
                              : checkInDisplayName(editCheckIn),
                        ),
                      ),
                    if (visibility == 'public' && requiresLocationForPublic)
                      Text(tr(context, 'feed.publicLocationNotice')),
                    if (locationDenied && visibility == 'public')
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Semantics(
                          key: const ValueKey('feed-edit-location-denied'),
                          liveRegion: true,
                          child: Text(
                            tr(ctx, 'feed.publicEditLocationDenied'),
                            style: TextStyle(
                              color: Theme.of(ctx).colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: busy
                          ? null
                          : () async {
                              setSheetState(() {
                                busy = true;
                                locationDenied = false;
                              });
                              try {
                                final location =
                                    visibility == 'public' &&
                                        requiresLocationForPublic
                                    ? await capturePublicPostLocation()
                                    : null;
                                if (!ctx.mounted) return;
                                final updated = object(
                                  await widget.api.request(
                                    'PATCH',
                                    '/api/posts/$id',
                                    {
                                      'content': [
                                        if (editCheckIn.isNotEmpty)
                                          '📍 $editCheckIn',
                                        ...extras.headerLines,
                                        if (editedText.trim().isNotEmpty)
                                          editedText.trim(),
                                      ].join('\n'),
                                      'visibility': visibility,
                                      'background': background,
                                      'publishLocation': ?location,
                                    },
                                  ),
                                );
                                _applyUpdatedPost(updated);
                                if (ctx.mounted) Navigator.pop(ctx);
                                _show(tr(context, 'feedx.updated'));
                              } on PublicPostLocationPermissionDenied {
                                if (ctx.mounted) {
                                  setSheetState(() {
                                    locationDenied = true;
                                    busy = false;
                                  });
                                }
                              } catch (err) {
                                _show(err.toString());
                                if (ctx.mounted) {
                                  setSheetState(() => busy = false);
                                }
                              }
                            },
                      child: Text(
                        busy
                            ? tr(context, 'common.saving')
                            : tr(context, 'common.save'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        return;
    }
  }

  final _reportingTargets = <(Api, int, String, int)>{};

  Future<void> _reportFeedTarget({
    required String targetType,
    required int targetId,
    required String title,
  }) async {
    if (!mounted) return;
    final api = widget.api;
    final epoch = api.generation;
    final key = (api, epoch, targetType, targetId);
    if (!_reportingTargets.add(key)) return;
    bool sameSession() => identical(widget.api, api) && api.generation == epoch;
    try {
      final reason = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text(title),
          children: [
            // The reason is stored for moderators; only its label is translated.
            for (final (reason, label) in [
              ('Nội dung spam', 'feedx.reasonSpam'),
              ('Quấy rối hoặc xúc phạm', 'feedx.reasonAbuse'),
              ('Lừa đảo hoặc giả mạo', 'feedx.reasonFraud'),
              ('Nội dung không phù hợp', 'feedx.reasonOther'),
            ])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, reason),
                child: Text(tr(ctx, label)),
              ),
          ],
        ),
      );
      if (!mounted || !sameSession() || reason == null) return;
      await api.request('POST', '/api/feed/reports', {
        'targetType': targetType,
        'targetId': targetId,
        'reason': reason,
      });
      if (mounted && sameSession()) _show(tr(context, 'feed.reportSubmitted'));
    } catch (cause) {
      if (mounted && sameSession()) _showReportError(cause);
    } finally {
      _reportingTargets.remove(key);
    }
  }

  void _showReportError(Object cause) {
    if (!mounted) return;
    final status = cause is ApiError ? cause.status : null;
    final key = switch (status) {
      401 => 'feed.reportAuthRequired',
      404 => 'feed.reportTargetUnavailable',
      429 => 'feed.reportRateLimited',
      int code when code >= 400 && code < 500 => 'feed.reportRejected',
      _ => 'feed.reportSubmitFailed',
    };
    _show(tr(context, key));
  }

  void _show(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _chooseTags(StateSetter refreshSheet) async {
    try {
      final friends = objects(await widget.api.request('GET', '/api/friends'));
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, refreshTags) => SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(ctx).height * .58,
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.all(14),
                    child: Text(
                      tr(context, 'feedx.tagFriends'),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: friends.length,
                      itemBuilder: (context, index) {
                        final person = friends[index];
                        final username = person['username']?.toString() ?? '';
                        return CheckboxListTile(
                          title: Text(
                            person['displayName']?.toString() ?? username,
                          ),
                          subtitle: Text('@$username'),
                          value: taggedUsernames.contains(username),
                          onChanged: username.isEmpty
                              ? null
                              : (checked) {
                                  setState(() {
                                    if (checked == true) {
                                      if (!taggedUsernames.contains(username)) {
                                        taggedUsernames.add(username);
                                      }
                                    } else {
                                      taggedUsernames.remove(username);
                                    }
                                  });
                                  refreshTags(() {});
                                  refreshSheet(() {});
                                },
                        );
                      },
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Xong'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    } catch (error) {
      _show(tr(context, 'feedx.friendsFailed'));
    }
  }

  Future<void> _chooseFeeling(StateSetter refreshSheet) async {
    // The web client reads this exact Vietnamese line from the post content.
    const feelings = [
      ('😊', 'vui vẻ', 'feedx.feel.happy'),
      ('🥰', 'hạnh phúc', 'feedx.feel.blessed'),
      ('🤩', 'hào hứng', 'feedx.feel.excited'),
      ('😌', 'bình yên', 'feedx.feel.calm'),
      ('🙏', 'biết ơn', 'feedx.feel.grateful'),
      ('😍', 'yêu đời', 'feedx.feel.loving'),
      ('😔', 'buồn', 'feedx.feel.sad'),
      ('😟', 'lo lắng', 'feedx.feel.worried'),
      ('😴', 'mệt mỏi', 'feedx.feel.tired'),
    ];
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final item in feelings)
              ListTile(
                leading: Text(item.$1, style: const TextStyle(fontSize: 24)),
                title: Text(tr(ctx, item.$3)),
                onTap: () =>
                    Navigator.pop(ctx, '${item.$1} Đang cảm thấy ${item.$2}'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, ''),
              child: Text(tr(context, 'feedx.feelClear')),
            ),
          ],
        ),
      ),
    );
    if (choice != null && mounted) {
      setState(() => feelingLine = choice);
      refreshSheet(() {});
    }
  }

  Future<void> _chooseCheckIn(StateSetter refreshSheet) async {
    if (postVisibility != 'public') {
      final result = await choosePostMapLocation(context, checkInLocation);
      if (result != null && mounted) {
        setState(() => checkInLocation = result);
        refreshSheet(() {});
      }
      return;
    }
    var locationName = checkInDisplayName(checkInLocation);
    final location = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(context, 'feed.tagLocation')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: locationName,
              onChanged: (value) => locationName = value,
              autofocus: true,
              maxLength: 120,
              decoration: InputDecoration(
                hintText: tr(context, 'feedx.placeHint'),
              ),
            ),
            Text(
              (postTopic != null || postVisibility == 'public')
                  ? tr(context, 'feedx.placePublic')
                  : tr(context, 'feedx.placePrivate'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr(context, 'common.cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ''),
            child: Text(tr(context, 'ui.delete')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, locationName.trim()),
            child: Text(tr(context, 'places.save')),
          ),
        ],
      ),
    );
    if (location != null && mounted) {
      setState(() => checkInLocation = location);
      refreshSheet(() {});
    }
  }

  /// TH-05: a self-thread is written in its own screen and lands on top of
  /// the feed once every part is saved.
  Future<void> _openThreadComposer() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => FeedThreadComposer(
        api: widget.api,
        onPosted: (post) {
          if (mounted) setState(() => posts = [post, ...posts]);
        },
      ),
    ),
  );

  Future<void> _openComposer() async {
    if (!mounted) return;
    var confirming = false;
    var locationDenied = false;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (routeContext) => StatefulBuilder(
          builder: (sheetContext, setComposerState) {
            void refreshSheet(VoidCallback update) {
              if (sheetContext.mounted) setComposerState(update);
            }

            final theme = Theme.of(sheetContext);
            final colors = theme.colorScheme;
            final dark = theme.brightness == Brightness.dark;
            final optionSurface = dark ? colors.surface : Colors.white;
            final activeSurface = dark
                ? colors.surfaceContainer
                : colors.primaryContainer;
            final optionAccent = dark ? colors.secondary : colors.primary;
            final enabled = !posting && !uploading;
            final hasContent =
                postController.text.trim().isNotEmpty ||
                attachments.isNotEmpty ||
                taggedUsernames.isNotEmpty ||
                checkInLocation.isNotEmpty ||
                feelingLine.isNotEmpty;
            final name =
                widget.api.user['displayName']?.toString() ??
                widget.api.user['username']?.toString() ??
                '';
            final effectiveVisibility = postTopic == null
                ? postVisibility
                : 'public';
            final topicsValid =
                postTopic == null ||
                (postTopic!.isNotEmpty &&
                    postTopic!.length <= 5 &&
                    postTopic!.every(
                      (name) =>
                          name.trim().isNotEmpty && name.runes.length <= 80,
                    ));
            String audienceLabel(BuildContext ctx, String visibility) =>
                tr(ctx, switch (visibility) {
                  'friends' => 'feed.postCompose.friends',
                  'private' => 'feed.postCompose.private',
                  _ => 'feed.postCompose.public',
                });
            final audience = audienceLabel(sheetContext, effectiveVisibility);
            final audienceIcon = switch (effectiveVisibility) {
              'friends' => LucideIcons.users,
              'private' => LucideIcons.lock,
              _ => LucideIcons.globe,
            };
            Future<void> publish() async {
              if (!enabled ||
                  !hasContent ||
                  !topicsValid ||
                  confirming ||
                  posting ||
                  uploading) {
                return;
              }
              confirming = true;
              try {
                FocusScope.of(sheetContext).unfocus();
                final confirmed = await showDialog<bool>(
                  context: sheetContext,
                  builder: (ctx) => AlertDialog(
                    title: Text(tr(ctx, 'feed.postCompose.confirm')),
                    scrollable: effectiveVisibility == 'public',
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            AppIcon(audienceIcon),
                            const SizedBox(width: 8),
                            Expanded(child: Text(audience)),
                          ],
                        ),
                        if (effectiveVisibility == 'public') ...[
                          const SizedBox(height: 12),
                          Text(tr(ctx, 'feed.publicLocationNotice')),
                        ],
                      ],
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(tr(ctx, 'feed.postCompose.back')),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(tr(ctx, 'feed.postCompose.publish')),
                      ),
                    ],
                  ),
                );
                if (confirmed != true || !sheetContext.mounted) return;
                final future = _createPost();
                refreshSheet(() => locationDenied = false);
                final published = await future;
                if (!sheetContext.mounted) return;
                if (published) {
                  Navigator.pop(sheetContext);
                } else {
                  refreshSheet(() {});
                }
              } on PublicPostLocationPermissionDenied {
                refreshSheet(() => locationDenied = true);
              } finally {
                confirming = false;
              }
            }

            Future<void> pickMedia() async {
              if (!enabled) return;
              final future = _pickAndUpload('feed', multiple: true);
              refreshSheet(() {});
              await future;
              refreshSheet(() {});
            }

            Widget option(
              IconData icon,
              String label,
              VoidCallback callback, {
              bool active = false,
            }) => Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Material(
                color: active ? activeSurface : optionSurface,
                shape: StadiumBorder(
                  side: BorderSide(
                    color: active ? optionAccent : colors.outlineVariant,
                  ),
                ),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: enabled ? callback : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppIcon(
                          icon,
                          size: 18,
                          color: active ? optionAccent : colors.onSurface,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: active ? optionAccent : colors.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );

            Widget advanceButton() => ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 138),
              child: FilledButton(
                key: const ValueKey('feed-post-compose-next'),
                onPressed: enabled && hasContent && topicsValid
                    ? publish
                    : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(76, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: const StadiumBorder(),
                ),
                child: Text(
                  tr(
                    sheetContext,
                    posting
                        ? 'feed.postCompose.posting'
                        : 'feed.postCompose.next',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            );

            return PopScope(
              canPop: enabled,
              child: Scaffold(
                key: const ValueKey('feed-compose-canvas'),
                backgroundColor: context.sovo.bg,
                appBar: SkyAppBar(
                  title: tr(context, 'feedx.newPost'),
                  scene: SkyScene.feed,
                  onBack: enabled ? () => Navigator.pop(sheetContext) : null,
                  actions: [
                    IconButton(
                      tooltip: tr(context, 'common.close'),
                      onPressed: enabled
                          ? () => Navigator.pop(sheetContext)
                          : null,
                      icon: const AppIcon(LucideIcons.x),
                    ),
                  ],
                ),
                body: SafeArea(
                  top: false,
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            UserAvatar(
                              name: name,
                              username: widget.api.user['username']?.toString(),
                              size: 42,
                              circular: true,
                              fetchProfileImage: !widget.api.isDemo,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  PopupMenuButton<String>(
                                    key: const ValueKey(
                                      'feed-post-compose-audience',
                                    ),
                                    enabled: enabled && postTopic == null,
                                    initialValue: effectiveVisibility,
                                    offset: const Offset(0, 6),
                                    position: PopupMenuPosition.under,
                                    color: colors.surface,
                                    surfaceTintColor: Colors.transparent,
                                    elevation: 8,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(
                                        SocoTokens.radiusLg,
                                      ),
                                      side: BorderSide(
                                        color: colors.outlineVariant,
                                      ),
                                    ),
                                    menuPadding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 8,
                                    ),
                                    onSelected: (value) {
                                      setState(() => postVisibility = value);
                                      refreshSheet(
                                        () => locationDenied = false,
                                      );
                                    },
                                    itemBuilder: (menuContext) => [
                                      for (final value in [
                                        'public',
                                        'friends',
                                        'private',
                                      ])
                                        PopupMenuItem(
                                          value: value,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              AppIcon(
                                                switch (value) {
                                                  'public' => LucideIcons.globe,
                                                  'friends' =>
                                                    LucideIcons.users,
                                                  _ => LucideIcons.lock,
                                                },
                                                size: 16,
                                                color:
                                                    value == effectiveVisibility
                                                    ? colors.primary
                                                    : colors.onSurfaceVariant,
                                              ),
                                              const SizedBox(width: 10),
                                              Flexible(
                                                child: Text(
                                                  audienceLabel(
                                                    menuContext,
                                                    value,
                                                  ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                    child: Container(
                                      constraints: const BoxConstraints(
                                        minHeight: 44,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: context.sovo.primarySoft,
                                        borderRadius: BorderRadius.circular(
                                          SocoTokens.radiusFull,
                                        ),
                                        border: Border.all(
                                          color: colors.outlineVariant,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          AppIcon(audienceIcon, size: 14),
                                          const SizedBox(width: 4),
                                          Flexible(
                                            child: Text(
                                              audience,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          const AppIcon(
                                            LucideIcons.chevronDown,
                                            size: 14,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (effectiveVisibility == 'public')
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: InkWell(
                                        onTap: () => showDialog<void>(
                                          context: sheetContext,
                                          builder: (ctx) => AlertDialog(
                                            title: Text(
                                              tr(
                                                ctx,
                                                'feed.postCompose.locationDetails',
                                              ),
                                            ),
                                            content: Text(
                                              tr(
                                                ctx,
                                                'feed.publicLocationNotice',
                                              ),
                                            ),
                                            actions: [
                                              TextButton(
                                                onPressed: () =>
                                                    Navigator.pop(ctx),
                                                child: Text(
                                                  tr(
                                                    ctx,
                                                    'feed.postCompose.locationAcknowledged',
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            AppIcon(
                                              LucideIcons.mapPin,
                                              size: 14,
                                              color: colors.onSurfaceVariant,
                                            ),
                                            const SizedBox(width: 4),
                                            Flexible(
                                              child: Text(
                                                tr(
                                                  context,
                                                  'feedx.locationShared',
                                                ),
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color:
                                                      colors.onSurfaceVariant,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            AppIcon(
                                              LucideIcons.info,
                                              size: 14,
                                              color: colors.onSurfaceVariant,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            option(
                              LucideIcons.userRoundPlus,
                              tr(context, 'feedx.tag'),
                              () => _chooseTags(refreshSheet),
                              active: taggedUsernames.isNotEmpty,
                            ),
                            option(
                              LucideIcons.mapPin,
                              tr(context, 'feedx.place'),
                              () => _chooseCheckIn(refreshSheet),
                              active: checkInLocation.isNotEmpty,
                            ),
                            option(
                              LucideIcons.smile,
                              tr(context, 'feedx.feeling'),
                              () => _chooseFeeling(refreshSheet),
                              active: feelingLine.isNotEmpty,
                            ),
                            option(
                              LucideIcons.palette,
                              tr(context, 'feedx.textBackground'),
                              () {
                                setState(
                                  () => postBackground = postBackground.isEmpty
                                      ? 'violet'
                                      : '',
                                );
                                refreshSheet(() {});
                              },
                              active: postBackground.isNotEmpty,
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (locationDenied &&
                                  effectiveVisibility == 'public')
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: Semantics(
                                    key: const ValueKey(
                                      'feed-compose-location-denied',
                                    ),
                                    liveRegion: true,
                                    child: Text(
                                      tr(
                                        sheetContext,
                                        postTopic == null
                                            ? 'feed.publicLocationDenied'
                                            : 'feed.publicLocationDeniedTopic',
                                      ),
                                      style: TextStyle(color: colors.error),
                                    ),
                                  ),
                                ),
                              Text(
                                tr(context, 'feedx.destination'),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Wrap(
                                spacing: 8,
                                children: [
                                  ChoiceChip(
                                    label: Text(tr(context, 'feedx.profile')),
                                    selected: postTopic == null,
                                    onSelected: enabled
                                        ? (_) {
                                            setState(() => postTopic = null);
                                            refreshSheet(() {});
                                          }
                                        : null,
                                  ),
                                  ChoiceChip(
                                    label: Text(
                                      tr(context, 'feed.topicDestination'),
                                    ),
                                    selected: postTopic != null,
                                    onSelected: enabled
                                        ? (_) {
                                            setState(
                                              () => postTopic =
                                                  postTopic ?? <String>[],
                                            );
                                            refreshSheet(() {});
                                          }
                                        : null,
                                  ),
                                ],
                              ),
                              if (postTopic != null)
                                PostTopicPicker(
                                  api: widget.api,
                                  selected: postTopic!,
                                  disabled: !enabled,
                                  onChanged: (topics) {
                                    setState(() => postTopic = topics);
                                    refreshSheet(() {});
                                  },
                                ),
                              const SizedBox(height: 12),
                              TextField(
                                key: const ValueKey('feed-post-compose-input'),
                                controller: postController,
                                focusNode: postFocusNode,
                                enabled: enabled,
                                maxLines: null,
                                minLines: 5,
                                maxLength: 5000,
                                onChanged: (_) => refreshSheet(() {}),
                                style: TextStyle(
                                  fontSize: 16,
                                  height: 1.2,
                                  color: colors.onSurface,
                                ),
                                decoration: InputDecoration(
                                  hintText: tr(context, 'feedx.prompt'),
                                  filled: true,
                                  fillColor: colors.surface,
                                  contentPadding: const EdgeInsets.all(14),
                                  counterText: '',
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    borderSide: BorderSide(
                                      color: colors.outlineVariant,
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    borderSide: BorderSide(
                                      color: colors.primary,
                                    ),
                                  ),
                                ),
                              ),
                              if (attachments.isNotEmpty)
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (var i = 0; i < attachments.length; i++)
                                      InputChip(
                                        label: Text(
                                          attachments[i]['name']?.toString() ??
                                              'Media',
                                        ),
                                        avatar: const AppIcon(
                                          LucideIcons.image,
                                          size: 16,
                                        ),
                                        onDeleted: !enabled
                                            ? null
                                            : () {
                                                setState(
                                                  () => attachments.removeAt(i),
                                                );
                                                refreshSheet(() {});
                                              },
                                      ),
                                  ],
                                ),
                              if (checkInLocation.isNotEmpty)
                                Chip(
                                  avatar: const AppIcon(
                                    LucideIcons.mapPin,
                                    size: 16,
                                  ),
                                  label: Text(
                                    checkInDisplayName(checkInLocation),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  onDeleted: !enabled
                                      ? null
                                      : () {
                                          setState(() => checkInLocation = '');
                                          refreshSheet(() {});
                                        },
                                ),
                              if (taggedUsernames.isNotEmpty)
                                Text(
                                  tr(context, 'feedx.with').replaceFirst(
                                    '{names}',
                                    taggedUsernames
                                        .map((name) => '@$name')
                                        .join(', '),
                                  ),
                                  style: TextStyle(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              if (feelingLine.isNotEmpty)
                                Text(
                                  feelingLine,
                                  style: TextStyle(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const Divider(height: 1),
                      ColoredBox(
                        key: const ValueKey('feed-compose-media-tools'),
                        color: optionSurface,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              IconButton(
                                tooltip: tr(
                                  context,
                                  'story.create.mediaChoice',
                                ),
                                onPressed: enabled ? pickMedia : null,
                                icon: const AppIcon(
                                  LucideIcons.images,
                                  size: 24,
                                ),
                              ),
                              if (uploading)
                                const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              const Spacer(),
                              advanceButton(),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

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

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchRevision++;
    postController.dispose();
    postFocusNode.dispose();
    _timeline.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final header = widget.headerBuilder;
    if (header == null) return _body(context);
    final timeline =
        !widget.showCommunities &&
        !_searchActive &&
        !showingSaved &&
        (error.isEmpty || posts.isNotEmpty);
    final top = header(timeline ? _storyTray() : null);
    final failed = error.isNotEmpty && posts.isEmpty;
    if (widget.headerScrolls && !loading && !failed) {
      return _body(context, leading: top);
    }
    return Column(
      children: [
        top,
        Expanded(child: _body(context)),
      ],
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
          : filterFeedPosts(showingSaved ? savedPosts : _filterTimeline(posts)),
    );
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
                                  setState(() => showingSaved = false),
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
                          onPressed: () => _searchPosts(++_searchRevision),
                          child: Text(_searchError),
                        ),
                      ),
                    )
                  else if (_searchActive && _searching && visible.isEmpty)
                    const SliverToBoxAdapter(
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (visible.isEmpty)
                    SliverToBoxAdapter(
                      child: EmptyState(
                        icon: LucideIcons.newspaper,
                        title: tr(context, 'feed.empty'),
                        description: tr(context, 'feed.emptyHint'),
                      ),
                    )
                  else
                    SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) => KeyedSubtree(
                          key: ValueKey('feed-row-${visible[index]['id']}'),
                          child: _feedWidth(_post(visible[index])),
                        ),
                        childCount: visible.length,
                        findChildIndexCallback: (key) {
                          final index = visible.indexWhere(
                            (post) => key == ValueKey('feed-row-${post['id']}'),
                          );
                          return index < 0 ? null : index;
                        },
                      ),
                    ),
                  if (_hasNextPage)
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

  Widget _post(Json post) {
    final theme = Theme.of(context);
    final muted = context.sovo.text2;
    final compactAuthor = MediaQuery.sizeOf(context).width <= 760;
    final media = objects(post['attachments']);
    final original = post['originalPost'] is Map
        ? object(post['originalPost'])
        : null;
    final comments = objects(post['comments']);
    final commentCount =
        (post['commentCount'] as num?)?.toInt() ?? comments.length;
    final liked = post['liked'] == true;
    final likes = (post['likes'] as num?)?.toInt() ?? 0;
    final stampPlace = checkInDisplayName(namedPostCheckIn(post));
    final stampDate = DateTime.tryParse(post['createdAt']?.toString() ?? '');
    final engagementStyle = TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      foregroundColor: muted,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      minimumSize: const Size(SocoTokens.touch, SocoTokens.touch),
      textStyle: const TextStyle(
        fontFamily: kSovoFontFamily,
        fontSize: SocoTokens.label,
        fontWeight: FontWeight.w400,
      ),
    );
    final card = Container(
      key: ValueKey('feed-post-${post['id']}'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        border: Border(bottom: BorderSide(color: context.sovo.line)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (post['topics'] is List || post['topic'] != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                ((post['topics'] as List?)?.whereType<String>().toList() ??
                        [if (post['topic'] is String) post['topic'] as String])
                    .map((name) => '# $name')
                    .join('  '),
                style: TextStyle(fontWeight: FontWeight.w600, color: muted),
              ),
            ),
          if (post['communityName'] != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '${tr(context, 'feed.communities')} · ${post['communityName']}',
                style: TextStyle(
                  fontSize: 12,
                  color: muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          if (post['repostKind'] == 'quick')
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  AppIcon(
                    LucideIcons.repeat2,
                    size: SocoTokens.iconSm,
                    color: muted,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    tr(context, 'feed.reposted'),
                    style: TextStyle(
                      fontSize: SocoTokens.caption,
                      color: muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The avatar opens the author's profile; say whose it is.
              Semantics(
                button: true,
                label: post['authorDisplayName']?.toString().isNotEmpty == true
                    ? post['authorDisplayName'].toString()
                    : post['author']?.toString() ?? '',
                child: InkWell(
                  key: ValueKey('feed-post-author-${post['id']}'),
                  onTap: () => _openVisitor(post['author']?.toString() ?? ''),
                  borderRadius: BorderRadius.circular(50),
                  child: SizedBox.square(
                    dimension: compactAuthor ? SocoTokens.touch : 40,
                    child: Center(
                      child: UserAvatar(
                        name:
                            post['authorDisplayName']?.toString().isNotEmpty ==
                                true
                            ? post['authorDisplayName'].toString()
                            : post['author']?.toString() ?? '',
                        username: post['author']?.toString(),
                        size: 40,
                        circular: true,
                        showShadow: false,
                        fetchProfileImage: !widget.api.isDemo,
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(width: compactAuthor ? 8 : 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FeedPostAuthorLine(
                      stacked:
                          compactAuthor &&
                          MediaQuery.sizeOf(context).width < 360,
                      name:
                          post['authorDisplayName']?.toString().isNotEmpty ==
                              true
                          ? post['authorDisplayName'].toString()
                          : post['author']?.toString() ?? '',
                      time: _feedRelativeTime(
                        post['createdAt'],
                      ).replaceFirst(' trước', ''),
                      visibility: post['visibility']?.toString(),
                      onAuthorTap: () =>
                          _openVisitor(post['author']?.toString() ?? ''),
                      onTimeTap: () => _openPostDetail(post),
                    ),
                    PublicPostLocationLink(post: post),
                  ],
                ),
              ),
              if (stampDate != null && stampPlace.isNotEmpty)
                PostStamp(place: stampPlace, date: stampDate),
              IconButton(
                key: ValueKey('feed-post-options-${post['id']}'),
                tooltip: tr(context, 'feed.postOptions'),
                icon: AppIcon(
                  LucideIcons.ellipsis,
                  color: muted,
                  size: SocoTokens.iconSm,
                ),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  minimumSize: Size.square(
                    compactAuthor ? SocoTokens.touch : SocoTokens.controlMd,
                  ),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => _showPostOptions(post),
              ),
            ],
          ),
          Padding(
            padding: EdgeInsets.only(
              left: compactAuthor && MediaQuery.sizeOf(context).width >= 360
                  ? 52
                  : 0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (postContentWithoutLocation(post).isNotEmpty) ...[
                  Padding(
                    padding: EdgeInsets.zero,
                    child: Container(
                      width: double.infinity,
                      padding: EdgeInsets.all(
                        (post['background']?.toString().isNotEmpty ?? false)
                            ? 20
                            : 0,
                      ),
                      decoration: postBackgroundDecoration(
                        post['background']?.toString() ?? '',
                      ),
                      child: TranslatedPostText(
                        key: ValueKey('feed-translation-${post['id']}'),
                        text: postContentWithoutLocation(post),
                        api: widget.api,
                        cache: _postTranslationCache,
                        fontSize: 15,
                        target:
                            ref
                                    .watch(preferencesProvider)
                                    .value
                                    ?.autoTranslate ==
                                false
                            ? ''
                            : ref
                                      .watch(preferencesProvider)
                                      .value
                                      ?.targetLanguage ??
                                  '',
                        onOpen: () => _openPostDetail(post),
                        colored:
                            post['background']?.toString().isNotEmpty ?? false,
                      ),
                    ),
                  ),
                ],
                PostExtrasView(content: post['content']),
                if (media.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  FeedPostMedia(
                    items: media,
                    post: post,
                    onLike:
                        _pendingReactions.contains((post['id'] as num).toInt())
                        ? null
                        : () {
                            final current = _latestReactionPost(post);
                            return _like(
                              current,
                              emoji: togglePostReactionEmoji(current),
                            );
                          },
                    onAction: (action) async {
                      final current = _latestReactionPost(post);
                      switch (action) {
                        case 'comment':
                          await _openPostDetail(current);
                        case 'repost':
                          await _sharePost(current);
                        case 'share':
                          await _postAction(current, 'share');
                      }
                    },
                  ),
                ],
                if (original != null) ...[
                  const SizedBox(height: 10),
                  Padding(
                    padding: EdgeInsets.zero,
                    child: InkWell(
                      key: ValueKey('feed-original-post-${post['id']}'),
                      onTap: () => _openOriginalPost(original),
                      borderRadius: BorderRadius.circular(13),
                      child: Container(
                        key: ValueKey("feed-original-surface-${post['id']}"),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          border: Border.all(color: context.sovo.line),
                          borderRadius: BorderRadius.circular(13),
                          color: context.sovo.surface2,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              original['authorDisplayName']
                                          ?.toString()
                                          .isNotEmpty ==
                                      true
                                  ? original['authorDisplayName'].toString()
                                  : original['author']?.toString() ?? '',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              PostExtras.parse(
                                original['content']?.toString() ?? '',
                              ).caption,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                            ),
                            PostExtrasView(content: original['content']),
                            if (objects(
                              original['attachments'],
                            ).isNotEmpty) ...[
                              const SizedBox(height: 7),
                              FeedPostMedia(
                                items: objects(original['attachments']),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                FeedThreadParts(
                  post: post,
                  fetchProfileImage: !widget.api.isDemo,
                ),
                const SizedBox(height: 2),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 1,
                  children: [
                    if (post['repostKind'] != 'quick') ...[
                      GestureDetector(
                        // The button inside carries the spoken name and action.
                        excludeFromSemantics: true,
                        // A pending like must not fall through to the card.
                        onTap: () {},
                        onLongPress:
                            _pendingReactions.contains(
                              (post['id'] as num).toInt(),
                            )
                            ? null
                            : () async {
                                final emoji =
                                    await showModalBottomSheet<String>(
                                      context: context,
                                      builder: (ctx) => SafeArea(
                                        child: Padding(
                                          padding: const EdgeInsets.all(12),
                                          child: Wrap(
                                            alignment: WrapAlignment.center,
                                            children: [
                                              for (final emoji in [
                                                '👍',
                                                '❤️',
                                                '😂',
                                                '😮',
                                                '😢',
                                                '😡',
                                              ])
                                                TextButton(
                                                  onPressed: () =>
                                                      Navigator.pop(ctx, emoji),
                                                  child: Text(
                                                    emoji,
                                                    style: const TextStyle(
                                                      fontSize: 28,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                if (mounted && emoji != null) {
                                  await _like(post, emoji: emoji);
                                }
                              },
                        child: _namedEngagement(
                          tr(context, liked ? 'feed.unlike' : 'feed.like'),
                          TextButton.icon(
                            key: ValueKey('feed-post-like-${post['id']}'),
                            onPressed:
                                _pendingReactions.contains(
                                  (post['id'] as num).toInt(),
                                )
                                ? null
                                : () => _like(
                                    post,
                                    emoji:
                                        post['myReaction']
                                                ?.toString()
                                                .isNotEmpty ==
                                            true
                                        ? post['myReaction'].toString()
                                        : (liked ? '👍' : '❤️'),
                                  ),
                            style: engagementStyle,
                            icon: SovoBurst(
                              startedAt:
                                  _likeBursts[(post['id'] as num).toInt()],
                              color: SocoTokens.reactionLike,
                              sparksKey: ValueKey(
                                'feed-like-burst-${post['id']}',
                              ),
                              child: AppIcon(
                                LucideIcons.heart,
                                selected: liked || post['myReaction'] != null,
                                color: liked || post['myReaction'] != null
                                    ? SocoTokens.reactionLike
                                    : muted,
                              ),
                            ),
                            label: Text(
                              likes > 0 ? compactCount(context, likes) : '',
                            ),
                          ),
                        ),
                      ),
                      _namedEngagement(
                        tr(context, 'feed.comment'),
                        TextButton.icon(
                          key: ValueKey('feed-post-comment-${post['id']}'),
                          onPressed: () => _openPostDetail(post),
                          style: engagementStyle,
                          icon: const AppIcon(LucideIcons.messageCircle),
                          label: Text(
                            commentCount > 0
                                ? compactCount(context, commentCount)
                                : '',
                          ),
                        ),
                      ),
                    ],
                    _namedEngagement(
                      tr(context, 'feed.repost'),
                      TextButton.icon(
                        key: ValueKey('feed-post-share-${post['id']}'),
                        onPressed: () => _sharePost(post),
                        style: engagementStyle,
                        icon: const AppIcon(LucideIcons.repeat2),
                        label: Text(
                          ((post['repostCount'] as num?)?.toInt() ?? 0) > 0
                              ? compactCount(
                                  context,
                                  (post['repostCount'] as num).toInt(),
                                )
                              : '',
                        ),
                      ),
                    ),
                    IconButton(
                      key: ValueKey('feed-post-send-${post['id']}'),
                      tooltip: tr(context, 'feed.share'),
                      onPressed: () => _postAction(post, 'share'),
                      icon: AppIcon(LucideIcons.send, color: muted),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        minimumSize: const Size(
                          SocoTokens.touch,
                          SocoTokens.touch,
                        ),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    IconButton(
                      key: ValueKey('feed-post-save-${post['id']}'),
                      tooltip: tr(
                        context,
                        post['saved'] == true
                            ? 'feed.unsavePost'
                            : 'feed.savePost',
                      ),
                      onPressed: () => _postAction(post, 'save'),
                      icon: AppIcon(
                        LucideIcons.bookmark,
                        selected: post['saved'] == true,
                        color: muted,
                      ),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        minimumSize: const Size(
                          SocoTokens.touch,
                          SocoTokens.touch,
                        ),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: () => _openPostDetail(post),
      child: card,
    );
  }

  String _feedRelativeTime(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return '';
    final elapsed = DateTime.now().difference(date);
    if (elapsed.inMinutes < 1) return tr(context, 'contacts.justNow');
    if (elapsed.inHours < 1)
      return tr(
        context,
        'contacts.minutesAgo',
      ).replaceFirst('{n}', '${elapsed.inMinutes}');
    if (elapsed.inDays < 1)
      return tr(
        context,
        'feedx.hoursAgo',
      ).replaceFirst('{n}', '${elapsed.inHours}');
    if (elapsed.inDays < 7)
      return tr(
        context,
        'feedx.daysAgo',
      ).replaceFirst('{n}', '${elapsed.inDays}');
    return displayDateTime(context, value);
  }
}
