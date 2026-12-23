import '../features/feed/presentation/widgets/post_extras_view.dart';
import '../public_post_location.dart';
import '../core/utils/post_extras.dart';
import 'package:flutter/material.dart';
import 'package:soco/core/theme/sovo_font.dart';

import '../api.dart';
import '../core/widgets/app_icon.dart';
import '../theme.dart';
import '../widgets.dart';
import '../localization.dart';
import '../features/feed/presentation/widgets/feed_attachment_image.dart';

/// Native Dart counterpart of the PWA ProfilePage tabs. The profile editor
/// remains outside this widget, so tab switching never discards edits.
class ProfileTimeline extends StatefulWidget {
  const ProfileTimeline({
    super.key,
    required this.api,
    this.refreshRequest = 0,
    this.savedOnly = false,
    this.selectedTab,
    required this.username,
    required this.displayName,
    required this.bio,
    required this.city,
    this.workplace = '',
    this.school = '',
    required this.email,
    this.onCreatePost,
    this.onOpenPost,
    this.onOpenContacts,
    this.onViewFriend,
    this.friends = const [],
    this.onEditProfile,
    this.onSettings,
    this.onCreateStory,
    this.highlights,
    this.query = '',
    this.onSearchScopeChanged,
  });

  final Api api;
  final int refreshRequest;
  final bool savedOnly;
  final String? selectedTab;
  final String username;
  final String displayName;
  final String bio;
  final String city;
  final String workplace;
  final String school;
  final String email;
  final VoidCallback? onCreatePost;
  final ValueChanged<int>? onOpenPost;
  final VoidCallback? onOpenContacts;
  final ValueChanged<String>? onViewFriend;
  final List<Json> friends;
  final VoidCallback? onEditProfile, onSettings, onCreateStory;
  final Widget? highlights;
  final String query;
  final VoidCallback? onSearchScopeChanged;

  @override
  State<ProfileTimeline> createState() => _ProfileTimelineState();
}

class _ProfileTimelineState extends State<ProfileTimeline> {
  String _tab = 'posts';
  String get tab => widget.selectedTab ?? _tab;
  List<Json> posts = [];
  bool loading = true;
  bool loadingMore = false;
  bool hasMore = false;
  String error = '';
  static const pageSize = 15;
  int _postsRevision = 0;
  int? _postsEpoch;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ProfileTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    final scopeChanged =
        !identical(oldWidget.api, widget.api) ||
        oldWidget.username != widget.username ||
        oldWidget.savedOnly != widget.savedOnly ||
        _postsEpoch != widget.api.generation;
    if (scopeChanged || oldWidget.refreshRequest != widget.refreshRequest) {
      _load(reset: scopeChanged);
    }
  }

  Future<void> _load({bool append = false, bool reset = false}) async {
    if (append && (loading || loadingMore || !hasMore)) return;
    final revision = ++_postsRevision;
    final api = widget.api;
    final epoch = api.generation;
    final savedOnly = widget.savedOnly;
    _postsEpoch = epoch;
    bool current() =>
        mounted &&
        revision == _postsRevision &&
        identical(widget.api, api) &&
        api.generation == epoch;
    setState(() {
      if (reset) {
        posts = [];
        hasMore = false;
      }
      loading = !append;
      loadingMore = append;
      error = '';
    });
    try {
      final before = append && posts.isNotEmpty
          ? '&before=${posts.map((post) => (post['id'] as num).toInt()).reduce((a, b) => a < b ? a : b)}'
          : '';
      final response = await api.request(
        'GET',
        '/api/posts?scope=${savedOnly ? 'saved' : 'mine'}&limit=$pageSize$before',
      );
      final result = objects(response);
      if (!current()) return;
      final seen = append ? posts.map((p) => p['id']).toSet() : <Object?>{};
      final fresh = result.where((post) {
        final id = post['id'];
        if (savedOnly &&
            (id is! num || !id.isFinite || id <= 0 || id % 1 != 0)) {
          return false;
        }
        return seen.add(id);
      }).toList();
      setState(() {
        posts = append ? [...posts, ...fresh] : fresh;
        hasMore = result.length == pageSize && fresh.isNotEmpty;
      });
    } catch (cause) {
      if (current()) setState(() => error = 'Không tải được bài viết: $cause');
    } finally {
      if (current()) {
        setState(() {
          loading = false;
          loadingMore = false;
        });
      }
    }
  }

  List<Json> get visiblePosts => posts
      .where(
        (post) =>
            "${post['content'] ?? ''} ${post['author'] ?? ''} ${post['authorDisplayName'] ?? ''} ${objects(post['attachments']).map((item) => item['name']).join(' ')}"
                .toLowerCase()
                .contains(widget.query.trim().toLowerCase()),
      )
      .toList();

  List<(int, Json)> get media => [
    for (final post in visiblePosts)
      for (final item in objects(post['attachments']))
        if (item['kind'] == tab &&
            (item['url']?.toString().isNotEmpty ?? false))
          ((post['id'] as num).toInt(), item),
  ];

  @override
  Widget build(BuildContext context) {
    final items = [
      ('posts', _label(context, 'discover.posts', 'Bài viết')),
      ('image', _label(context, 'common.photos', 'Ảnh')),
      ('video', _label(context, 'common.ui.video', 'Video')),
    ];
    return Container(
      key: const ValueKey('profile-timeline'),
      color: Theme.of(context).brightness == Brightness.dark
          ? Theme.of(context).scaffoldBackgroundColor
          : Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.savedOnly && widget.selectedTab == null)
            Row(
              children: [
                for (final item in items)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: TextButton(
                      key: ValueKey('profile-tab-${item.$1}'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        backgroundColor: tab == item.$1
                            ? const Color(0xFFE2ECFF)
                            : Colors.transparent,
                        foregroundColor: tab == item.$1 ? socoBlue : socoNavy,
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                          fontFamily: kSovoFontFamily,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      onPressed: () {
                        if (_tab == item.$1) return;
                        widget.onSearchScopeChanged?.call();
                        setState(() => _tab = item.$1);
                      },
                      child: Text(item.$2),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          if (tab == 'posts') ...[
            if (!widget.savedOnly) ...[
              if ([
                widget.city,
                widget.workplace,
                widget.school,
              ].any((value) => value.trim().isNotEmpty)) ...[
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                  decoration: BoxDecoration(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFF121B30)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xFF23314E)
                          : socoLine,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _label(
                          context,
                          'profile.personalInfo',
                          'Chi tiết cá nhân',
                        ),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final detail in [
                        (Icons.location_on_outlined, widget.city),
                        (Icons.work_outline, widget.workplace),
                        (Icons.school_outlined, widget.school),
                      ])
                        if (detail.$2.trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Icon(detail.$1, color: socoMuted, size: 18),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    detail.$2,
                                    style: const TextStyle(fontSize: 14),
                                  ),
                                ),
                              ],
                            ),
                          ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (widget.friends.isNotEmpty) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr(context, 'nav.contacts'),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    TextButton(
                      key: const ValueKey('profile-open-contacts'),
                      onPressed: widget.onOpenContacts,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      child: Text(
                        _label(context, 'common.seeAll', 'Xem tất cả'),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF7DD3FC)
                              : socoBlue,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final friend in widget.friends.take(4))
                      Expanded(
                        child: InkWell(
                          key: ValueKey('profile-friend-${friend['id']}'),
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => widget.onViewFriend?.call(
                            friend['username']?.toString() ?? '',
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Column(
                              children: [
                                LayoutBuilder(
                                  builder: (context, constraints) => Container(
                                    padding: const EdgeInsets.all(2),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color:
                                            Theme.of(context).brightness ==
                                                Brightness.dark
                                            ? const Color(0xFF2D3F63)
                                            : socoLine,
                                      ),
                                    ),
                                    child: UserAvatar(
                                      name:
                                          friend['displayName']?.toString() ??
                                          friend['username']?.toString() ??
                                          '',
                                      username: friend['username']?.toString(),
                                      circular: true,
                                      size: (constraints.maxWidth - 6)
                                          .clamp(0, 68)
                                          .toDouble(),
                                      fetchProfileImage: !widget.api.isDemo,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 7),
                                Text(
                                  friend['displayName']?.toString() ??
                                      friend['username']?.toString() ??
                                      '',
                                  maxLines: 1,
                                  textAlign: TextAlign.center,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    for (var i = widget.friends.length; i < 4; i++)
                      const Spacer(),
                  ],
                ),
                const SizedBox(height: 16),
              ],
              if (widget.highlights != null) widget.highlights!,
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                decoration: BoxDecoration(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? const Color(0xFF121B30)
                      : Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFF23314E)
                        : socoLine,
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        UserAvatar(
                          name: widget.displayName,
                          username: widget.username,
                          size: 38,
                          circular: true,
                          fetchProfileImage: !widget.api.isDemo,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton(
                            key: const ValueKey('profile-new-post'),
                            onPressed: widget.onCreatePost,
                            style: OutlinedButton.styleFrom(
                              alignment: Alignment.centerLeft,
                              backgroundColor:
                                  Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? const Color(0xFF0B1224)
                                  : Colors.transparent,
                              foregroundColor: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                              side: BorderSide(
                                color:
                                    Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? const Color(0xFF23314E)
                                    : Theme.of(
                                        context,
                                      ).colorScheme.outlineVariant,
                              ),
                              shape: const StadiumBorder(),
                            ),
                            child: Text(tr(context, 'feed.threadPrompt')),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    OverflowBar(
                      alignment: MainAxisAlignment.spaceEvenly,
                      overflowAlignment: OverflowBarAlignment.center,
                      overflowSpacing: 4,
                      children: [
                        TextButton.icon(
                          onPressed: widget.onCreatePost,
                          icon: const Icon(Icons.image_outlined, size: 18),
                          label: Text(_label(context, 'common.photos', 'Ảnh')),
                        ),
                        TextButton.icon(
                          onPressed: widget.onCreateStory,
                          icon: const Icon(Icons.add_circle_outline, size: 18),
                          label: Text(tr(context, 'feed.createStory')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ] else
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _label(context, 'profile.savedPosts', 'Bài viết đã lưu'),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            if (loading) const Center(child: CircularProgressIndicator()),
            if (error.isNotEmpty)
              Text(error, style: const TextStyle(color: Colors.red)),
            if (!loading && visiblePosts.isEmpty && error.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Text(
                  widget.savedOnly
                      ? 'Chưa có bài viết đã lưu.'
                      : 'Bạn chưa có bài viết nào.',
                ),
              ),
            for (final post in visiblePosts)
              if (widget.savedOnly && widget.onOpenPost != null)
                _savedPostRow(post, widget.onOpenPost!)
              else
                Card(
                  key: ValueKey('profile-post-${post['id']}'),
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 10),
                  color: Theme.of(context).colorScheme.surface,
                  shape: RoundedRectangleBorder(
                    side: const BorderSide(color: socoLine),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: widget.onOpenPost == null
                        ? null
                        : () => widget.onOpenPost!((post['id'] as num).toInt()),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              UserAvatar(
                                name:
                                    post['authorDisplayName']?.toString() ??
                                    post['author']?.toString() ??
                                    widget.displayName,
                                username:
                                    post['author']?.toString() ??
                                    widget.username,
                                size: 38,
                                fetchProfileImage: !widget.api.isDemo,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      post['authorDisplayName']?.toString() ??
                                          post['author']?.toString() ??
                                          widget.displayName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      displayDateTime(post['createdAt']),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: socoMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(
                                Icons.more_horiz_rounded,
                                color: socoMuted,
                              ),
                            ],
                          ),
                          if (postContentWithoutLocation(post).isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Text(postContentWithoutLocation(post)),
                          ],
                          PostExtrasView(content: post['content']),
                          if (objects(post['attachments']).isNotEmpty) ...[
                            const SizedBox(height: 8),
                            _postMedia(objects(post['attachments'])),
                          ],
                          if (post['originalPost'] is Map &&
                              objects(
                                object(post['originalPost'])['attachments'],
                              ).isNotEmpty)
                            _postMedia(
                              objects(
                                object(post['originalPost'])['attachments'],
                              ),
                            ),
                          const SizedBox(height: 12),
                          const Divider(height: 1),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              _metric(
                                post['liked'] == true ||
                                        (post['myReaction']
                                                ?.toString()
                                                .isNotEmpty ??
                                            false)
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                post['likes'],
                                color: post['liked'] == true
                                    ? Colors.red
                                    : socoMuted,
                              ),
                              _metric(
                                Icons.mode_comment_outlined,
                                post['commentCount'] ??
                                    objects(post['comments']).length,
                              ),
                              _metric(
                                Icons.repeat_rounded,
                                post['repostCount'],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
          ] else if (tab == 'image' || tab == 'video') ...[
            Text(
              tab == 'image' ? 'Ảnh' : 'Video',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            if (media.isEmpty)
              const Text('Chưa có ảnh hoặc video trong các bài viết đã tải.')
            else
              GridView.builder(
                key: const ValueKey('profile-media-grid'),
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: media.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                ),
                itemBuilder: (ctx, index) {
                  final item = media[index];
                  return InkWell(
                    onTap: widget.onOpenPost == null
                        ? null
                        : () => widget.onOpenPost!(item.$1),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: item.$2['kind'] == 'image'
                          ? FeedAttachmentImage(
                              attachment: item.$2,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const Icon(Icons.broken_image_outlined),
                            )
                          : const ColoredBox(
                              color: socoSoftBlue,
                              child: Center(
                                child: Icon(Icons.play_arrow_rounded),
                              ),
                            ),
                    ),
                  );
                },
              ),
          ],
          if ((tab == 'posts' || tab == 'image' || tab == 'video') && hasMore)
            TextButton(
              key: const ValueKey('profile-more-posts'),
              onPressed: loadingMore ? null : () => _load(append: true),
              child: Text(loadingMore ? 'Đang tải...' : 'Tải thêm bài viết'),
            ),
        ],
      ),
    );
  }

  Widget _savedPostRow(Json post, ValueChanged<int> onOpenPost) {
    final id = (post['id'] as num).toInt();
    final content = postPreviewText(post['content']).trim();
    final author =
        post['authorDisplayName']?.toString() ??
        post['author']?.toString() ??
        widget.displayName;
    final original = post['originalPost'];
    final attachments = [
      ...objects(post['attachments']),
      if (original is Map) ...objects(original['attachments']),
    ];
    final thumbnail = attachments.firstWhere(
      (item) =>
          item['kind'] == 'image' &&
          (item['url']?.toString().isNotEmpty ?? false),
      orElse: () => const <String, dynamic>{},
    );
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final fallback = ColoredBox(
      color: dark ? colors.surfaceContainer : socoSoftBlue,
      child: Center(
        child: AppIcon(
          LucideIcons.bookmark,
          color: dark ? colors.secondary : socoBlue,
        ),
      ),
    );

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      color: dark ? colors.surface : Colors.white,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: dark ? colors.outlineVariant : socoLine),
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('profile-post-$id'),
        onTap: () => onOpenPost(id),
        child: Padding(
          padding: const EdgeInsets.all(11),
          child: Row(
            children: [
              SizedBox.square(
                key: ValueKey('saved-post-thumbnail-$id'),
                dimension: 54,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: thumbnail.isEmpty
                      ? fallback
                      : FeedAttachmentImage(
                          attachment: thumbnail,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => fallback,
                        ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      content.isEmpty
                          ? _label(context, 'discover.posts', 'Bài viết')
                          : content,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: dark ? colors.onSurface : socoNavy,
                      ),
                    ),
                    Text(
                      author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: dark ? colors.onSurfaceVariant : socoMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _label(BuildContext context, String key, String fallback) {
    final value = tr(context, key);
    return value == key ? fallback : value;
  }

  Widget _metric(IconData icon, Object? value, {Color color = socoMuted}) {
    final count = value is num ? value.toInt() : 0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 22, color: color),
        if (count > 0) ...[const SizedBox(width: 4), Text('$count')],
      ],
    );
  }

  Widget _postMedia(List<Json> items) {
    Widget image(Json item, BoxFit fit) => ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: item['kind'] == 'image'
          ? FeedAttachmentImage(
              attachment: item,
              fit: fit,
              errorBuilder: (_, _, _) => const SizedBox(
                height: 120,
                child: Center(
                  child: Icon(Icons.broken_image_outlined, color: socoMuted),
                ),
              ),
            )
          : const SizedBox(
              height: 160,
              child: ColoredBox(
                color: socoSoftBlue,
                child: Center(
                  child: Icon(Icons.play_circle_outline_rounded, size: 40),
                ),
              ),
            ),
    );
    if (items.length == 1) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 440),
        child: image(items.first, BoxFit.contain),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => SizedBox(
        height: 224,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (_, index) => SizedBox(
            width: constraints.maxWidth * .85,
            child: image(items[index], BoxFit.cover),
          ),
        ),
      ),
    );
  }
}
