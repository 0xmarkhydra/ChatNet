import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'state/app_providers.dart';
import 'presentation/feed_list_presenter.dart';
import 'presentation/post_topic_picker.dart';
import 'package:mime/mime.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'feed_post_detail.dart';
import 'public_post_location.dart';
import 'post_map_picker.dart';
import 'feed_story_create_sheet.dart';
import 'feed_story_viewer.dart';
import 'feed_post_links.dart';
import 'feed_post_share_sheet.dart';
import 'feed_visitor_profile.dart';
import 'media_viewer.dart';
import 'theme.dart';
import 'localization.dart';
import 'widgets.dart';

class FeedScreen extends ConsumerStatefulWidget {
  const FeedScreen({
    super.key,
    required this.api,
    required this.query,
    this.createRequest = 0,
    this.openPostRequest = 0,
    this.openPostId,
    this.showCommunities = false,
    this.onToggleCommunities,
    this.onOpenConversation,
    this.onOpenOwnProfile,
  });

  final Api api;
  final String query;
  final int createRequest;
  final int openPostRequest;
  final int? openPostId;
  final bool showCommunities;
  final VoidCallback? onToggleCommunities;
  final ValueChanged<Json>? onOpenConversation;
  final VoidCallback? onOpenOwnProfile;

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends ConsumerState<FeedScreen> {
  final postController = TextEditingController();
  final _postTranslationCache = <(String, String), Future<String>>{};
  final postFocusNode = FocusNode();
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
  String communityPostsError = '';
  int communityRevision = 0;
  String communitySearch = '';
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
  int? busyPost;
  String error = '';
  Timer? _searchDebounce;
  int _searchRevision = 0;
  List<Json> _searchResults = [];
  bool _searching = false, _searchMore = false;
  String _searchError = '';
  bool get _searchActive => widget.query.trim().isNotEmpty;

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
    if (widget.query != oldWidget.query) {
      _autoPageBlocked = false;
      _schedulePostSearch();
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

  Future<void> _load() async {
    _autoPageBlocked = false;
    try {
      // FeedNotifier isolates optional Story failures from the post list.
      ref.invalidate(feedProvider);
      final snapshot = await ref.read(feedProvider.future);
      if (!mounted) return;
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
      if (mounted) {
        setState(() {
          loading = false;
          error = value.toString();
        });
      }
    }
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

  Widget _communitiesPanel() {
    final query = communitySearch.trim().toLowerCase();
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
    return Container(
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: socoLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                key: const ValueKey('feed-communities-back'),
                tooltip: 'Quay lại bảng tin',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: _openCommunities,
              ),
              const Expanded(
                child: Text(
                  'Cộng đồng',
                  style: TextStyle(
                    color: socoNavy,
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
              ),
              Text(
                '${visible.length} cộng đồng',
                style: const TextStyle(color: socoMuted),
              ),
            ],
          ),
          const Text(
            'Chọn cộng đồng để xem bài viết hoặc trò chuyện nhóm.',
            style: TextStyle(fontSize: 13, color: socoMuted),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('feed-communities-search'),
            onChanged: (text) => setState(() => communitySearch = text),
            decoration: const InputDecoration(
              hintText: 'Tìm cộng đồng...',
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
          if (loadingCommunities) const LinearProgressIndicator(),
          if (communityError.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                communityError,
                style: const TextStyle(color: Colors.red),
              ),
            ),
          if (!loadingCommunities && communityError.isEmpty && visible.isEmpty)
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                query.isEmpty
                    ? 'Bạn chưa tham gia cộng đồng nào.'
                    : 'Không tìm thấy cộng đồng phù hợp.',
              ),
            ),
          for (final room in visible)
            Material(
              type: MaterialType.transparency,
              child: ListTile(
                key: ValueKey('feed-community-${room['id']}'),
                leading: UserAvatar(
                  name: room['name']?.toString() ?? 'Cộng đồng',
                  group: true,
                  size: 43,
                  imageUrl: room['avatarUrl']?.toString(),
                  fetchProfileImage: false,
                ),
                title: Text(
                  room['name']?.toString() ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${room['memberCount'] ?? 0} thành viên'
                      '${((room['unreadCount'] as num?)?.toInt() ?? 0) > 0 ? ' · ${room['unreadCount']} tin chưa đọc' : ''}',
                    ),
                    Text(
                      room['lastMessage']?.toString().isNotEmpty == true
                          ? room['lastMessage'].toString()
                          : 'Xem cuộc trò chuyện và các kênh của nhóm',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
                trailing: IconButton(
                  tooltip: 'Trò chuyện',
                  icon: const Icon(Icons.chat_bubble_outline),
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
              child: const Text('Tải thêm cộng đồng'),
            ),
          if (communityError.isNotEmpty)
            TextButton(
              onPressed: loadingCommunities ? null : () => _loadCommunities(),
              child: const Text('Thử lại'),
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
    if (posts.isEmpty || !morePosts) return;
    setState(() => loadingMore = true);
    try {
      final before = posts.last['id'];
      final items = objects(
        await widget.api.request('GET', '/api/posts?limit=15&before=$before'),
      );
      if (!mounted) return;
      final seen = posts.map((p) => p['id']).toSet();
      final fresh = items.where((p) => seen.add(p['id'])).toList();
      setState(() {
        posts = [...posts, ...fresh];
        morePosts = items.length == 15 && fresh.isNotEmpty;
      });
    } catch (err) {
      _autoPageBlocked = true;
      _show(err.toString());
    } finally {
      if (mounted) setState(() => loadingMore = false);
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
    if (uploading) return null;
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
    setState(() => uploading = true);
    try {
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
    if (posting || (content.isEmpty && attachments.isEmpty)) return false;
    if (content.runes.length > 5000) {
      _show('Nội dung bài viết vượt quá 5.000 ký tự.');
      return false;
    }
    final topics = postTopic;
    if (topics != null &&
        (topics.isEmpty ||
            topics.length > 5 ||
            topics.any(
              (name) => name.trim().isEmpty || name.runes.length > 80,
            ))) {
      _show('Vui lòng chọn ít nhất một chủ đề hợp lệ.');
      return false;
    }
    final visibility = topics == null ? postVisibility : 'public';
    setState(() => posting = true);
    try {
      final location = visibility == 'public'
          ? await capturePublicPostLocation()
          : null;
      if (!mounted) return false;
      final post = object(
        await widget.api.request('POST', '/api/posts', {
          'content': content,
          'attachments': attachments,
          'visibility': visibility,
          'background': postBackground,
          if (topics != null) 'topics': topics,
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
      _show('Không đăng được Story: $error');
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
      _show('Không đăng được Story dạng văn bản: $error');
      return false;
    }
  }

  Future<void> _createStory() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => FeedStoryCreateSheet(
        onCreateMedia: _publishMediaStory,
        onCreateText: _publishTextStory,
      ),
    );
  }

  Future<void> _like(Json post, {String emoji = '👍'}) async {
    final id = (post['id'] as num).toInt();
    if (busyPost != null) return;
    setState(() => busyPost = id);
    try {
      final updated = object(
        await widget.api.request(
          'POST',
          '/api/posts/$id/${emoji == '👍' ? 'like' : 'reactions'}',
          emoji == '👍' ? null : {'emoji': emoji},
        ),
      );
      if (!mounted) return;
      if (updated['id'] != post['id'] ||
          updated['liked'] is! bool ||
          updated['likes'] is! num) {
        throw const ApiError('Không cập nhật được cảm xúc.');
      }
      _applyUpdatedPost({...post, ...updated});
    } catch (value) {
      _show(value.toString());
    } finally {
      if (mounted) setState(() => busyPost = null);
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
      _show('Bài viết gốc không còn khả dụng: $error');
    }
  }

  Future<void> _openPostDetail(Json post) async {
    if (!mounted) return;
    final profileName = await showDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (_) => FeedPostDetail(
        key: ValueKey('post-detail-${post['id']}'),
        api: widget.api,
        initialPost: post,
        onUpdate: _applyUpdatedPost,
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
    return ColoredBox(
      color: Colors.white,
      child: SizedBox(
        height: 208,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
          children: [
            _StoryCard(
              label: tr(context, 'feed.createStory'),
              onTap: uploading ? null : _createStory,
              create: true,
              busy: uploading,
              author: user['username']?.toString() ?? '',
              displayName: user['displayName']?.toString() ?? '',
              demo: widget.api.isDemo,
            ),
            for (final group in groups)
              _StoryCard(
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
                demo: widget.api.isDemo,
                unseen: group.any((story) => !seen.contains(story['id'])),
                onTap: () => _showStory(
                  group.firstWhere(
                    (story) => !seen.contains(story['id']),
                    orElse: () => group.first,
                  ),
                ),
                attachment: group.last['attachment'] is Map
                    ? object(group.last['attachment'])
                    : null,
                text: group.last['text']?.toString(),
                background: group.last['background']?.toString(),
              ),
          ],
        ),
      ),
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
            title: const Text('Xóa story?'),
            content: const Text('Story sẽ bị xóa ngay khỏi bảng tin.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Hủy'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Xóa'),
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
      final reason = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Báo cáo bình luận'),
          children: [
            for (final reason in [
              'Nội dung spam',
              'Quấy rối hoặc xúc phạm',
              'Lừa đảo hoặc giả mạo',
              'Nội dung không phù hợp',
            ])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, reason),
                child: Text(reason),
              ),
          ],
        ),
      );
      if (reason == null) return null;
      try {
        await widget.api.request('POST', '/api/feed/reports', {
          'targetType': 'comment',
          'targetId': commentId,
          'reason': reason,
        });
        _show('Đã gửi báo cáo.');
      } catch (err) {
        _show(err.toString());
      }
      return null;
    }
    if (action == 'delete') {
      final confirmed =
          await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Xóa bình luận?'),
              content: const Text(
                'Các phản hồi bên dưới bình luận cũng sẽ bị xóa.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Hủy'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Xóa'),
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
          title: const Text('Chỉnh sửa bình luận'),
          content: TextField(
            controller: editor,
            minLines: 2,
            maxLines: 5,
            maxLength: 1000,
            decoration: const InputDecoration(hintText: 'Nội dung bình luận'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, editor.text.trim()),
              child: const Text('Lưu'),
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
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) {
        Widget option(
          String key,
          IconData icon,
          String label, {
          bool danger = false,
        }) {
          return ListTile(
            leading: Icon(
              icon,
              size: 22,
              color: danger ? const Color(0xFFD23D55) : socoNavy,
            ),
            title: Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: danger ? const Color(0xFFD23D55) : socoNavy,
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
          padding: const EdgeInsets.only(bottom: 15),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 2, 20, 13),
                child: Text(
                  'Tùy chọn bài viết',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: socoNavy,
                  ),
                ),
              ),
              option(
                'save',
                Icons.bookmark_border_rounded,
                post['saved'] == true ? 'Bỏ lưu bài viết' : 'Lưu bài viết',
              ),
              option('share', Icons.ios_share_rounded, 'Chia sẻ bài viết'),
              option('copy', Icons.link_rounded, 'Sao chép liên kết'),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 18, vertical: 7),
                child: Divider(height: 1),
              ),
              if (mine) ...[
                if (post['repostKind'] != 'quick')
                  option('edit', Icons.edit_outlined, 'Chỉnh sửa bài viết'),
                option(
                  'delete',
                  Icons.delete_outline_rounded,
                  post['repostKind'] == 'quick'
                      ? 'Bỏ đăng lại'
                      : 'Xóa bài viết',
                  danger: true,
                ),
              ] else
                option('report', Icons.flag_outlined, 'Báo cáo bài viết'),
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
              text: postShareUri(id).toString(),
              sharePositionOrigin: box == null
                  ? const Rect.fromLTWH(0, 0, 1, 1)
                  : box.localToGlobal(Offset.zero) & box.size,
            ),
          );
        } catch (err) {
          _show('Không thể chia sẻ bài viết: $err');
        }
        return;
      case 'copy':
        final link = postShareUri(id).toString();
        await Clipboard.setData(ClipboardData(text: link));
        _show('Đã sao chép liên kết bài viết.');
        return;
      case 'save':
        try {
          final updated = object(
            await widget.api.request('POST', '/api/posts/$id/save'),
          );
          _applyUpdatedPost(updated);
          _show(updated['saved'] == true ? 'Đã lưu bài viết.' : 'Đã bỏ lưu.');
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
                      ? 'Bỏ đăng lại bài viết?'
                      : 'Xóa bài viết?',
                ),
                content: Text(
                  post['repostKind'] == 'quick'
                      ? 'Bài viết gốc sẽ không bị xóa.'
                      : 'Bài viết cùng các bình luận sẽ bị xóa.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Hủy'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(
                      post['repostKind'] == 'quick' ? 'Bỏ đăng lại' : 'Xóa',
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
                ? 'Đã bỏ đăng lại.'
                : 'Đã xóa bài viết.',
          );
          if (post['repostKind'] == 'quick') await _load();
        } catch (err) {
          _show(err.toString());
        }
        return;
      case 'report':
        final reason = await showDialog<String>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: const Text('Báo cáo bài viết'),
            children: [
              for (final reason in [
                'Nội dung spam',
                'Quấy rối hoặc xúc phạm',
                'Lừa đảo hoặc giả mạo',
                'Nội dung không phù hợp',
              ])
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, reason),
                  child: Text(reason),
                ),
            ],
          ),
        );
        if (reason == null) return;
        try {
          await widget.api.request('POST', '/api/feed/reports', {
            'targetType': 'post',
            'targetId': id,
            'reason': reason,
          });
          _show('Đã gửi báo cáo.');
        } catch (err) {
          _show(err.toString());
        }
        return;
      case 'edit':
        var editCheckIn = namedPostCheckIn(post);
        final rawContent = post['content']?.toString() ?? '';
        final editor = TextEditingController(
          text: editCheckIn.isEmpty
              ? rawContent
              : rawContent
                    .replaceAll('\r\n', '\n')
                    .split('\n')
                    .skip(1)
                    .join('\n'),
        );
        var visibility = post['visibility']?.toString() ?? 'public';
        var background = post['background']?.toString() ?? '';
        var busy = false;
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
                      'Chỉnh sửa bài viết',
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: editor,
                      maxLines: 5,
                      minLines: 2,
                      maxLength: 5000,
                      decoration: const InputDecoration(
                        labelText: 'Nội dung bài viết',
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButton<String>(
                      value: visibility,
                      isExpanded: true,
                      items: const [
                        DropdownMenuItem(
                          value: 'public',
                          child: Text('🌐 Công khai'),
                        ),
                        DropdownMenuItem(
                          value: 'friends',
                          child: Text('👥 Bạn bè'),
                        ),
                        DropdownMenuItem(
                          value: 'private',
                          child: Text('🔒 Chỉ mình tôi'),
                        ),
                      ],
                      onChanged: busy
                          ? null
                          : (value) {
                              if (value != null) {
                                setSheetState(() => visibility = value);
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
                            label: Text(item.isEmpty ? 'Không nền' : item),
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
                        icon: const Icon(Icons.location_on_outlined),
                        label: Text(
                          editCheckIn.isEmpty
                              ? 'Chọn vị trí trên bản đồ'
                              : checkInDisplayName(editCheckIn),
                        ),
                      ),
                    if (visibility == 'public' &&
                        post['visibility'] != null &&
                        post['visibility'] != 'public')
                      const Text(publicPostLocationNotice),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: busy
                          ? null
                          : () async {
                              setSheetState(() => busy = true);
                              try {
                                final location =
                                    visibility == 'public' &&
                                        post['visibility'] != null &&
                                        post['visibility'] != 'public'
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
                                        if (editor.text.trim().isNotEmpty)
                                          editor.text.trim(),
                                      ].join('\n'),
                                      'visibility': visibility,
                                      'background': background,
                                      'publishLocation': ?location,
                                    },
                                  ),
                                );
                                _applyUpdatedPost(updated);
                                if (ctx.mounted) Navigator.pop(ctx);
                                _show('Đã cập nhật bài viết.');
                              } catch (err) {
                                _show(err.toString());
                                if (ctx.mounted) {
                                  setSheetState(() => busy = false);
                                }
                              }
                            },
                      child: Text(busy ? 'Đang lưu...' : 'Lưu thay đổi'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        editor.dispose();
        return;
    }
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
                  const Padding(
                    padding: EdgeInsets.all(14),
                    child: Text(
                      'Gắn thẻ bạn bè',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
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
      _show('Không tải được danh sách bạn bè: $error');
    }
  }

  Future<void> _chooseFeeling(StateSetter refreshSheet) async {
    const feelings = [
      ('😊', 'vui vẻ'),
      ('🥰', 'hạnh phúc'),
      ('🤩', 'hào hứng'),
      ('😌', 'bình yên'),
      ('🙏', 'biết ơn'),
      ('😍', 'yêu đời'),
      ('😔', 'buồn'),
      ('😟', 'lo lắng'),
      ('😴', 'mệt mỏi'),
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
                title: Text(item.$2),
                onTap: () =>
                    Navigator.pop(ctx, '${item.$1} Đang cảm thấy ${item.$2}'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, ''),
              child: const Text('Bỏ cảm xúc'),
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
    final controller = TextEditingController(
      text: checkInDisplayName(checkInLocation),
    );
    final location = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Gắn thẻ vị trí'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              maxLength: 120,
              decoration: const InputDecoration(hintText: 'Nhập tên địa điểm'),
            ),
            Text(
              postVisibility == 'public'
                  ? 'Bài công khai luôn có vị trí GPS. Địa điểm nhập thêm là check-in tùy chọn.'
                  : 'Không bắt buộc. Chỉ người có quyền xem bài viết mới thấy vị trí này.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ''),
            child: const Text('Xóa'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (location != null && mounted) {
      setState(() => checkInLocation = location);
      refreshSheet(() {});
    }
  }

  Future<void> _openComposer() async {
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refreshSheet) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
          ),
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * .79,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 10, 8),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Tạo bài viết',
                          style: TextStyle(
                            color: socoNavy,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Đóng',
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            UserAvatar(
                              name:
                                  widget.api.user['displayName']?.toString() ??
                                  widget.api.user['username']?.toString() ??
                                  '',
                              username: widget.api.user['username']?.toString(),
                              size: 44,
                              fetchProfileImage: !widget.api.isDemo,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                widget.api.user['displayName']?.toString() ??
                                    widget.api.user['username']?.toString() ??
                                    '',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (postTopic == null)
                              DropdownButton<String>(
                                value: postVisibility,
                                underline: const SizedBox.shrink(),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'public',
                                    child: Text('Công khai'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'friends',
                                    child: Text('Bạn bè'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'private',
                                    child: Text('Riêng tư'),
                                  ),
                                ],
                                onChanged: (value) {
                                  if (value == null) return;
                                  setState(() => postVisibility = value);
                                  refreshSheet(() {});
                                },
                              ),
                          ],
                        ),
                        const Text(
                          'Nơi đăng bài',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Wrap(
                          spacing: 8,
                          children: [
                            ChoiceChip(
                              avatar: const Icon(Icons.person_outline),
                              label: const Text('Trang cá nhân'),
                              selected: postTopic == null,
                              onSelected: posting
                                  ? null
                                  : (_) {
                                      setState(() => postTopic = null);
                                      refreshSheet(() {});
                                    },
                            ),
                            ChoiceChip(
                              avatar: const Icon(Icons.tag),
                              label: const Text('Chủ đề'),
                              selected: postTopic != null,
                              onSelected: posting
                                  ? null
                                  : (_) {
                                      setState(
                                        () =>
                                            postTopic = postTopic ?? <String>[],
                                      );
                                      refreshSheet(() {});
                                    },
                            ),
                          ],
                        ),
                        if (postTopic != null)
                          PostTopicPicker(
                            api: widget.api,
                            selected: postTopic!,
                            disabled: posting,
                            onChanged: (topics) {
                              setState(() => postTopic = topics);
                              refreshSheet(() {});
                            },
                          ),
                        if (postTopic != null || postVisibility == 'public')
                          const Text(
                            publicPostLocationNotice,
                            style: TextStyle(fontSize: 12),
                          ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: postController,
                          focusNode: postFocusNode,
                          autofocus: true,
                          maxLines: null,
                          minLines: 5,
                          maxLength: 5000,
                          onChanged: (_) => refreshSheet(() {}),
                          decoration: const InputDecoration(
                            hintText: 'Hôm nay bạn thế nào?',
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            fillColor: Colors.white,
                          ),
                        ),
                        if (attachments.isNotEmpty)
                          Wrap(
                            spacing: 5,
                            runSpacing: 5,
                            children: [
                              for (var i = 0; i < attachments.length; i++)
                                InputChip(
                                  label: Text(
                                    attachments[i]['name']?.toString() ??
                                        'Media',
                                  ),
                                  avatar: const Icon(
                                    Icons.image_outlined,
                                    size: 17,
                                  ),
                                  onDeleted: () {
                                    setState(() => attachments.removeAt(i));
                                    refreshSheet(() {});
                                  },
                                ),
                            ],
                          ),
                        if (checkInLocation.isNotEmpty)
                          Chip(
                            backgroundColor: Colors.grey.shade100,
                            side: BorderSide.none,
                            avatar: Icon(
                              Icons.place_outlined,
                              size: 17,
                              color: Colors.grey.shade600,
                            ),
                            label: Text(
                              checkInDisplayName(checkInLocation),
                              style: TextStyle(color: Colors.grey.shade700),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onDeleted: () {
                              setState(() => checkInLocation = '');
                              refreshSheet(() {});
                            },
                          ),
                        if (taggedUsernames.isNotEmpty)
                          Text(
                            'Cùng với ${taggedUsernames.map((name) => '@$name').join(', ')}',
                            style: const TextStyle(color: socoMuted),
                          ),
                        if (feelingLine.isNotEmpty)
                          Text(
                            feelingLine,
                            style: const TextStyle(color: socoMuted),
                          ),
                        const SizedBox(height: 10),
                        const Divider(),
                        Wrap(
                          spacing: 4,
                          runSpacing: 2,
                          children: [
                            ActionChip(
                              avatar: const Icon(
                                Icons.image_outlined,
                                color: Color(0xFF3CAD70),
                              ),
                              label: const Text('Ảnh/Video'),
                              onPressed: uploading
                                  ? null
                                  : () async {
                                      await _pickAndUpload(
                                        'feed',
                                        multiple: true,
                                      );
                                      refreshSheet(() {});
                                    },
                            ),
                            ActionChip(
                              avatar: const Icon(
                                Icons.person_add_alt_rounded,
                                color: socoBlue,
                              ),
                              label: const Text('Gắn thẻ'),
                              onPressed: () => _chooseTags(refreshSheet),
                            ),
                            ActionChip(
                              avatar: const Icon(
                                Icons.place_outlined,
                                color: Color(0xFFDB7436),
                              ),
                              label: const Text('Vị trí'),
                              onPressed: () => _chooseCheckIn(refreshSheet),
                            ),
                            ActionChip(
                              avatar: const Icon(
                                Icons.emoji_emotions_outlined,
                                color: Color(0xFFF5AE2A),
                              ),
                              label: const Text('Cảm xúc'),
                              onPressed: () => _chooseFeeling(refreshSheet),
                            ),
                            ActionChip(
                              avatar: const Icon(
                                Icons.palette_outlined,
                                color: socoViolet,
                              ),
                              label: const Text('Nền chữ'),
                              onPressed: () {
                                setState(
                                  () => postBackground = postBackground.isEmpty
                                      ? 'violet'
                                      : '',
                                );
                                refreshSheet(() {});
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: posting
                          ? null
                          : () async {
                              final published = await _createPost();
                              if (!sheetContext.mounted) return;
                              if (published) {
                                Navigator.pop(sheetContext);
                              } else {
                                refreshSheet(() {});
                              }
                            },
                      child: Text(posting ? 'Đang đăng...' : 'Đăng bài viết'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _compactComposer() {
    final enabled = !posting && !uploading;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: socoLine)),
      ),
      child: Row(
        children: [
          UserAvatar(
            name: widget.api.user['displayName']?.toString() ?? '',
            username: widget.api.user['username']?.toString(),
            size: 40,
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
                constraints: const BoxConstraints(minHeight: 40),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    tr(
                      context,
                      postController.text.trim().isEmpty
                          ? 'feed.threadPrompt'
                          : 'feed.continuePost',
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: socoMuted, fontSize: 14),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton(
            key: const ValueKey('feed-composer-publish'),
            onPressed: enabled ? _openComposer : null,
            style: OutlinedButton.styleFrom(
              foregroundColor: socoText,
              backgroundColor: Colors.white,
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              side: const BorderSide(color: socoLine),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              textStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error.isNotEmpty && posts.isEmpty) {
      return EmptyState(
        icon: Icons.cloud_off_outlined,
        title: 'Chưa tải được bảng tin',
        description: error,
        action: FilledButton(onPressed: _load, child: const Text('Thử lại')),
      );
    }
    final visible = collapseQuickReposts(
      _searchActive
          ? _searchResults
          : filterFeedPosts(showingSaved ? savedPosts : posts),
    );
    return ColoredBox(
      color: socoCanvas,
      child: RefreshIndicator(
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
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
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
                              icon: const Icon(Icons.arrow_back),
                              onPressed: _closeCommunityFeed,
                            ),
                            title: Text(
                              activeCommunity?['name']?.toString() ?? '',
                            ),
                            trailing: IconButton(
                              tooltip: 'Trò chuyện',
                              icon: const Icon(Icons.chat_bubble_outline),
                              onPressed: () => widget.onOpenConversation?.call(
                                activeCommunity!,
                              ),
                            ),
                          ),
                          if (communityPostsBusy)
                            const LinearProgressIndicator(),
                          if (communityPostsError.isNotEmpty)
                            TextButton(
                              onPressed: () =>
                                  _openCommunityFeed(activeCommunity!),
                              child: Text(communityPostsError),
                            ),
                          if (!communityPostsBusy &&
                              communityPostsError.isEmpty &&
                              communityPosts.isEmpty)
                            const Padding(
                              padding: EdgeInsets.all(16),
                              child: Text('Chưa có bài viết trong cộng đồng.'),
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
                  if (communityPostsMore)
                    SliverToBoxAdapter(
                      child: TextButton(
                        onPressed: communityPostsBusy
                            ? null
                            : () => _openCommunityFeed(
                                activeCommunity!,
                                append: true,
                              ),
                        child: const Text('Tải thêm'),
                      ),
                    ),
                ],
              ] else ...[
                SliverToBoxAdapter(
                  child: _feedWidth(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _storyTray(),
                        _compactComposer(),
                        if (showingSaved)
                          TextButton(
                            onPressed: () =>
                                setState(() => showingSaved = false),
                            child: const Text('Quay lại Bảng tin'),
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
                  const SliverToBoxAdapter(
                    child: EmptyState(
                      icon: Icons.dynamic_feed_outlined,
                      title: 'Chưa có bài viết',
                      description: 'Hãy chia sẻ khoảnh khắc đầu tiên của bạn.',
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
                                ? 'Đang tải...'
                                : 'Tải thêm bài viết',
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 30)),
            ],
          ),
        ),
      ),
    );
  }

  String _compactCount(int count) {
    if (count < 1000) return '$count';
    final scaled = (count / 1000).toStringAsFixed(1);
    return '${scaled.endsWith('.0') ? scaled.substring(0, scaled.length - 2) : scaled}K';
  }

  Widget _post(Json post) {
    final media = objects(post['attachments']);
    final original = post['originalPost'] is Map
        ? object(post['originalPost'])
        : null;
    final comments = objects(post['comments']);
    final liked = post['liked'] == true;
    final likes = (post['likes'] as num?)?.toInt() ?? 0;
    final engagementStyle = TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      foregroundColor: socoMuted,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      minimumSize: const Size(32, 42),
      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400),
    );
    return Container(
      key: ValueKey('feed-post-${post['id']}'),
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(bottom: BorderSide(color: socoLine)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            key: ValueKey('feed-post-author-${post['id']}'),
            onTap: () => _openVisitor(post['author']?.toString() ?? ''),
            borderRadius: BorderRadius.circular(50),
            child: UserAvatar(
              name: post['authorDisplayName']?.toString().isNotEmpty == true
                  ? post['authorDisplayName'].toString()
                  : post['author']?.toString() ?? '',
              username: post['author']?.toString(),
              size: 40,
              circular: true,
              showShadow: false,
              fetchProfileImage: !widget.api.isDemo,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (post['topics'] is List || post['topic'] != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      ((post['topics'] as List?)
                                  ?.whereType<String>()
                                  .toList() ??
                              [
                                if (post['topic'] is String)
                                  post['topic'] as String,
                              ])
                          .map((name) => '# $name')
                          .join('  '),
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: socoMuted,
                      ),
                    ),
                  ),
                if (post['communityName'] != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      'Cộng đồng · ${post['communityName']}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: socoMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                if (post['repostKind'] == 'quick')
                  const Padding(
                    padding: EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Icon(Icons.repeat_rounded, size: 16, color: socoMuted),
                        SizedBox(width: 6),
                        Text(
                          'Đã đăng lại',
                          style: TextStyle(
                            fontSize: 12,
                            color: socoMuted,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 2,
                            children: [
                              InkWell(
                                onTap: () => _openVisitor(
                                  post['author']?.toString() ?? '',
                                ),
                                child: Text(
                                  post['authorDisplayName']
                                              ?.toString()
                                              .isNotEmpty ==
                                          true
                                      ? post['authorDisplayName'].toString()
                                      : post['author']?.toString() ?? '',
                                  style: const TextStyle(
                                    color: socoText,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              InkWell(
                                onTap: () => _openPostDetail(post),
                                child: Text(
                                  _feedRelativeTime(post['createdAt']),
                                  style: const TextStyle(
                                    color: socoMuted,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          PublicPostLocationLink(post: post),
                        ],
                      ),
                    ),
                    IconButton(
                      key: ValueKey('feed-post-options-${post['id']}'),
                      tooltip: 'Tùy chọn bài viết',
                      icon: const Icon(
                        Icons.more_horiz_rounded,
                        color: socoMuted,
                        size: 22,
                      ),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        minimumSize: const Size.square(32),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => _showPostOptions(post),
                    ),
                  ],
                ),
                if (postContentWithoutLocation(post).isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Padding(
                    padding: EdgeInsets.zero,
                    child: Container(
                      width: double.infinity,
                      padding: EdgeInsets.all(
                        (post['background']?.toString().isNotEmpty ?? false)
                            ? 20
                            : 0,
                      ),
                      decoration: _backgroundDecoration(
                        post['background']?.toString() ?? '',
                      ),
                      child: _TranslatedPostText(
                        key: ValueKey('feed-translation-${post['id']}'),
                        text: postContentWithoutLocation(post),
                        api: widget.api,
                        cache: _postTranslationCache,
                        target:
                            ref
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
                if (media.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _mediaCarousel(media),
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
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          border: Border.all(color: socoLine),
                          borderRadius: BorderRadius.circular(13),
                          color: const Color(0xFFF8FAFE),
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
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              original['content']?.toString() ?? '',
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (objects(original['attachments']).isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 7),
                                child: Text(
                                  'Bài viết có tệp phương tiện',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 2),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 1,
                  children: [
                    if (post['repostKind'] != 'quick') ...[
                      GestureDetector(
                        onLongPress: busyPost != null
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
                        child: Tooltip(
                          message: 'Thích',
                          child: TextButton.icon(
                            key: ValueKey('feed-post-like-${post['id']}'),
                            onPressed: busyPost != null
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
                            icon: Icon(
                              liked || post['myReaction'] != null
                                  ? Icons.favorite
                                  : Icons.favorite_border,
                              color: liked || post['myReaction'] != null
                                  ? Colors.red
                                  : socoMuted,
                              size: 20,
                            ),
                            label: Text(likes > 0 ? _compactCount(likes) : ''),
                          ),
                        ),
                      ),
                      Tooltip(
                        message: 'Bình luận',
                        child: TextButton.icon(
                          key: ValueKey('feed-post-comment-${post['id']}'),
                          onPressed: () => _openPostDetail(post),
                          style: engagementStyle,
                          icon: const Icon(
                            Icons.chat_bubble_outline_rounded,
                            size: 19,
                          ),
                          label: Text(
                            comments.isNotEmpty
                                ? _compactCount(comments.length)
                                : '',
                          ),
                        ),
                      ),
                    ],
                    Tooltip(
                      message: 'Chia sẻ',
                      child: TextButton.icon(
                        key: ValueKey('feed-post-share-${post['id']}'),
                        onPressed: () => _sharePost(post),
                        style: engagementStyle,
                        icon: const Icon(Icons.repeat_rounded, size: 19),
                        label: Text(
                          ((post['repostCount'] as num?)?.toInt() ?? 0) > 0
                              ? _compactCount(
                                  (post['repostCount'] as num).toInt(),
                                )
                              : '',
                        ),
                      ),
                    ),
                    IconButton(
                      key: ValueKey('feed-post-send-${post['id']}'),
                      tooltip: 'Chia sẻ',
                      onPressed: () => _postAction(post, 'share'),
                      icon: const Icon(
                        Icons.send_outlined,
                        size: 20,
                        color: socoMuted,
                      ),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        minimumSize: const Size(32, 42),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    IconButton(
                      key: ValueKey('feed-post-save-${post['id']}'),
                      tooltip: post['saved'] == true
                          ? 'Bỏ lưu'
                          : 'Lưu bài viết',
                      onPressed: () => _postAction(post, 'save'),
                      icon: Icon(
                        post['saved'] == true
                            ? Icons.bookmark
                            : Icons.bookmark_border,
                        size: 20,
                        color: socoMuted,
                      ),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        minimumSize: const Size(32, 42),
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
  }

  BoxDecoration? _backgroundDecoration(String name) {
    const gradients = <String, List<Color>>{
      'violet': [Color(0xFF536BE9), Color(0xFFAD52D5)],
      'blue': [Color(0xFF1D70E9), Color(0xFF19BAD1)],
      'sunset': [Color(0xFFEC668F), Color(0xFFFEAE5E)],
      'mint': [Color(0xFF0D9488), Color(0xFF5BAA99)],
      'night': [Color(0xFF121D3D), Color(0xFF49527C)],
    };
    final colors = gradients[name];
    if (colors == null) return null;
    return BoxDecoration(
      borderRadius: BorderRadius.circular(16),
      gradient: LinearGradient(colors: colors),
    );
  }

  String _feedRelativeTime(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return '';
    final elapsed = DateTime.now().difference(date);
    if (elapsed.inMinutes < 1) return 'Vừa xong';
    if (elapsed.inHours < 1) return '${elapsed.inMinutes} phút trước';
    if (elapsed.inDays < 1) return '${elapsed.inHours} giờ trước';
    if (elapsed.inDays < 7) return '${elapsed.inDays} ngày trước';
    return displayDateTime(value);
  }

  Future<void> _openFeedMedia(BuildContext context, Json item) async {
    if (item['kind'] != 'image') {
      await openAttachment(context, item);
      return;
    }
    await showGeneralDialog<void>(
      context: context,
      barrierColor: Colors.transparent,
      barrierDismissible: false,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => _FeedImageViewer(item: item),
      transitionBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    );
  }

  Widget _mediaCarousel(List<Json> media) {
    return LayoutBuilder(
      builder: (context, constraints) {
        Widget tile(Json item, {required bool single}) => InkWell(
          onTap: () => _openFeedMedia(context, item),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: item['kind'] == 'image'
                ? Image.network(
                    item['url']?.toString() ?? '',
                    fit: single ? BoxFit.contain : BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox(
                      height: 120,
                      child: Center(
                        child: Icon(
                          Icons.broken_image_outlined,
                          color: socoMuted,
                        ),
                      ),
                    ),
                  )
                : SizedBox(
                    height: 200,
                    width: double.infinity,
                    child: _mediaTile(item),
                  ),
          ),
        );
        if (media.length == 1) {
          return Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 440),
              child: tile(media.first, single: true),
            ),
          );
        }
        return SizedBox(
          height: 224,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: media.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) => SizedBox(
              width: constraints.maxWidth * .85,
              child: tile(media[index], single: false),
            ),
          ),
        );
      },
    );
  }

  Widget _mediaTile(Json item) {
    if (item['kind'] == 'image') {
      return Image.network(
        item['url']?.toString() ?? '',
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFFE8EDFA)),
      );
    }
    return const ColoredBox(
      color: socoNavy,
      child: Icon(
        Icons.play_circle_fill_rounded,
        color: Colors.white,
        size: 56,
      ),
    );
  }
}

class _FeedImageViewer extends StatefulWidget {
  const _FeedImageViewer({required this.item});
  final Json item;

  @override
  State<_FeedImageViewer> createState() => _FeedImageViewerState();
}

class _FeedImageViewerState extends State<_FeedImageViewer>
    with SingleTickerProviderStateMixin {
  final _zoom = TransformationController();
  late final AnimationController _animation =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 260),
      )..addListener(() {
        setState(
          () => _offset =
              _settleFrom +
              (_settleTo - _settleFrom) *
                  Curves.easeOutCubic.transform(_animation.value),
        );
      });
  final _pointers = <int>{};
  Offset? _start;
  int? _pointer;
  bool? _vertical;
  bool _closing = false;
  double _offset = 0, _settleFrom = 0, _settleTo = 0;

  bool get _atRest => _zoom.value.getMaxScaleOnAxis() <= 1.01;

  void _down(PointerDownEvent event) {
    _pointers.add(event.pointer);
    if (_closing) return;
    if (_pointers.length != 1 || !_atRest) {
      _start = null;
      _pointer = null;
      if (_offset > 0) _settle(false);
      return;
    }
    if (_animation.isAnimating) return;
    _start = event.position;
    _pointer = event.pointer;
    _vertical = null;
  }

  void _move(PointerMoveEvent event) {
    final start = _start;
    if (_closing ||
        start == null ||
        event.pointer != _pointer ||
        _pointers.length != 1 ||
        !_atRest) {
      return;
    }
    final delta = event.position - start;
    if (_vertical == null && delta.distance > 8) {
      _vertical = delta.dy > 0 && delta.dy.abs() > delta.dx.abs() * 1.3;
    }
    if (_vertical == true) {
      setState(
        () => _offset = delta.dy
            .clamp(0.0, MediaQuery.sizeOf(context).height)
            .toDouble(),
      );
    }
  }

  void _end(PointerEvent event, {bool cancel = false}) {
    _pointers.remove(event.pointer);
    if (event.pointer != _pointer) return;
    _pointer = null;
    _start = null;
    _vertical = null;
    final threshold = (MediaQuery.sizeOf(context).height * .23).clamp(
      0.0,
      180.0,
    );
    if (_offset > 0) _settle(!cancel && _offset >= threshold);
  }

  Future<void> _settle(bool close) async {
    if (_closing) return;
    _closing = close;
    _settleFrom = _offset;
    _settleTo = close ? MediaQuery.sizeOf(context).height : 0;
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _offset = _settleTo);
    } else {
      await _animation.forward(from: 0).orCancel.catchError((Object _) {});
    }
    if (close && mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    _zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final backdrop = (1 - _offset / (height * .75)).clamp(0.0, 1.0);
    return Material(
      color: Colors.black.withValues(alpha: backdrop),
      child: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: _down,
                onPointerMove: _move,
                onPointerUp: _end,
                onPointerCancel: (event) => _end(event, cancel: true),
                child: Transform.translate(
                  offset: Offset(0, _offset),
                  child: Transform.scale(
                    scale: 1 - (_offset / 1800).clamp(0.0, .18),
                    child: InteractiveViewer(
                      transformationController: _zoom,
                      minScale: 1,
                      maxScale: 5,
                      child: Center(
                        child: Image.network(
                          widget.item['url']?.toString() ?? '',
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => const Icon(
                            Icons.broken_image_outlined,
                            color: Colors.white70,
                            size: 64,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (!_closing)
              Positioned(
                top: 10,
                left: 10,
                child: IconButton(
                  tooltip: 'Đóng',
                  onPressed: () => Navigator.of(context).pop(),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white12,
                    foregroundColor: Colors.white70,
                    shape: const CircleBorder(),
                  ),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TranslatedPostText extends StatefulWidget {
  const _TranslatedPostText({
    super.key,
    required this.text,
    required this.api,
    required this.cache,
    required this.target,
    required this.onOpen,
    required this.colored,
  });

  final String text, target;
  final Api api;
  final Map<(String, String), Future<String>> cache;
  final VoidCallback onOpen;
  final bool colored;

  @override
  State<_TranslatedPostText> createState() => _TranslatedPostTextState();
}

class _TranslatedPostTextState extends State<_TranslatedPostText> {
  String? translated;
  bool original = false, failed = false;
  int revision = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _TranslatedPostText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != oldWidget.text ||
        widget.target != oldWidget.target ||
        widget.api != oldWidget.api) {
      _load();
    }
  }

  Future<void> _load() async {
    final attempt = ++revision;
    translated = null;
    original = false;
    failed = false;
    final text = widget.text;
    final target = widget.target.trim();
    if (target.isEmpty || text.trim().isEmpty) return;
    final cache = widget.cache;
    final api = widget.api;
    final key = (target, text);
    final future = cache.putIfAbsent(key, () async {
      final result = object(
        await api.request('POST', '/api/translate', {
          'text': text,
          'target': target,
        }),
      );
      final value = result['translatedText']?.toString();
      if (value == null || value.trim().isEmpty) {
        throw StateError('Empty translation');
      }
      return value;
    });
    if (cache.length > 200) cache.remove(cache.keys.first);
    try {
      final value = await future;
      if (!mounted || revision != attempt) return;
      setState(() => translated = value);
    } catch (_) {
      if (identical(cache[key], future)) cache.remove(key);
      if (!mounted || revision != attempt) return;
      setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canToggle = translated != null && translated != widget.text;
    final visible = original ? widget.text : translated ?? widget.text;
    final style = TextStyle(
      fontSize: 16,
      height: 1.4,
      color: widget.colored ? Colors.white : socoText,
      fontWeight: widget.colored ? FontWeight.w700 : FontWeight.normal,
    );
    final linkStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      color: widget.colored ? Colors.white70 : socoMuted,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: widget.onOpen,
          child: Text.rich(
            TextSpan(
              text: visible,
              children: [
                if (canToggle)
                  WidgetSpan(
                    alignment: PlaceholderAlignment.baseline,
                    baseline: TextBaseline.alphabetic,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: InkWell(
                        onTap: () => setState(() => original = !original),
                        child: Text(
                          tr(
                            context,
                            original
                                ? 'feed.showTranslation'
                                : 'feed.showOriginal',
                          ),
                          style: linkStyle,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            style: style,
            maxLines: 5,
            overflow: TextOverflow.ellipsis,
            textAlign: widget.colored ? TextAlign.center : TextAlign.start,
          ),
        ),
        if (failed)
          InkWell(
            onTap: () => setState(() {
              _load();
            }),
            child: Text(
              tr(context, 'feed.translationFailed'),
              style: linkStyle,
            ),
          ),
      ],
    );
  }
}

class _StoryCard extends StatelessWidget {
  const _StoryCard({
    required this.label,
    required this.onTap,
    required this.author,
    required this.displayName,
    this.create = false,
    this.busy = false,
    this.unseen = false,
    this.demo = false,
    this.attachment,
    this.text,
    this.background,
  });

  final String label, author, displayName;
  final VoidCallback? onTap;
  final bool create, busy, unseen, demo;
  final Json? attachment;
  final String? text, background;

  Widget _avatarFallback() => DecoratedBox(
    decoration: const BoxDecoration(gradient: socoGradient),
    child: Center(
      child: UserAvatar(
        name: displayName,
        size: 64,
        fetchProfileImage: false,
        showShadow: false,
      ),
    ),
  );

  Widget _cover() {
    if (text?.isNotEmpty == true) {
      return Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors:
                storyBackgrounds[background ?? 'berry'] ??
                storyBackgrounds['berry']!,
          ),
        ),
        child: Text(
          text!,
          maxLines: 5,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
        ),
      );
    }
    if (attachment?['kind'] == 'image') {
      return Image.network(
        attachment!['url']?.toString() ?? '',
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const ColoredBox(color: socoSoftBlue),
      );
    }
    return const ColoredBox(
      color: socoNavy,
      child: Center(
        child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 32),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: SizedBox(
        width: 112,
        child: Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: socoLine),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: create
                ? Column(
                    children: [
                      Expanded(
                        child: SizedBox.expand(
                          child: demo
                              ? _avatarFallback()
                              : Image.network(
                                  profileAssetUrl(author, 'avatar'),
                                  fit: BoxFit.cover,
                                  frameBuilder:
                                      (_, child, frame, synchronous) =>
                                          frame != null || synchronous
                                          ? child
                                          : _avatarFallback(),
                                  errorBuilder: (_, _, _) => _avatarFallback(),
                                ),
                        ),
                      ),
                      SizedBox(
                        height: 56,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 18),
                                child: Text(
                                  label,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              top: -16,
                              left: 0,
                              right: 0,
                              child: Center(
                                child: Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: socoBlue,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 3,
                                    ),
                                  ),
                                  child: busy
                                      ? const Padding(
                                          padding: EdgeInsets.all(5),
                                          child: CircularProgressIndicator(
                                            color: Colors.white,
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.add,
                                          color: Colors.white,
                                          size: 19,
                                        ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      _cover(),
                      const Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 80,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.transparent, Color(0xB3000000)],
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 8,
                        left: 8,
                        child: UserAvatar(
                          name: displayName,
                          username: author,
                          size: 34,
                          circular: true,
                          showShadow: false,
                          fetchProfileImage: !demo,
                          storyStatus: unseen
                              ? AvatarStoryStatus.unseen
                              : AvatarStoryStatus.seen,
                        ),
                      ),
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: 8,
                        child: Text(
                          label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            shadows: [
                              Shadow(
                                color: Colors.black54,
                                blurRadius: 3,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
