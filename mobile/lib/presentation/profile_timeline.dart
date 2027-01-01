import '../features/feed/presentation/widgets/post_extras_view.dart';
import '../public_post_location.dart';
import '../core/utils/post_extras.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../core/theme/soco_tokens.dart';
import '../core/widgets/app_icon.dart';
import '../core/widgets/sovo_card.dart';
import '../theme.dart';
import '../widgets.dart';
import '../localization.dart';
import '../features/feed/feed.dart';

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
  int? _postsBefore;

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
    final previousCursor = append ? _postsBefore : null;
    if (append &&
        (loading || loadingMore || !hasMore || previousCursor == null)) {
      return;
    }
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
        _postsBefore = null;
      }
      loading = !append;
      loadingMore = append;
      error = '';
    });
    try {
      final before = previousCursor == null ? '' : '&before=$previousCursor';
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
      // Saved and personal feeds use descending server IDs. Deduplicating
      // visible rows must not change the cursor or stop an advancing page.
      final tail = result.lastOrNull?['id'];
      final next = tail is num && tail.isFinite && tail > 0 && tail % 1 == 0
          ? tail.toInt()
          : null;
      final advances =
          next != null && (previousCursor == null || next < previousCursor);
      setState(() {
        posts = append ? [...posts, ...fresh] : fresh;
        _postsBefore = advances ? next : null;
        hasMore = result.length == pageSize && advances;
      });
    } catch (_) {
      if (current()) {
        setState(() => error = tr(context, 'profile.postsFailed'));
      }
    } finally {
      if (current()) {
        setState(() {
          loading = false;
          loadingMore = false;
        });
      }
    }
  }

  List<Json> get visiblePosts {
    if (posts.isEmpty) return const [];
    final query = widget.query.trim().toLowerCase();
    return posts
        .where(
          (post) =>
              "${post['content'] ?? ''} ${post['author'] ?? ''} ${post['authorDisplayName'] ?? ''} ${objects(post['attachments']).map((item) => item['name']).join(' ')}"
                  .toLowerCase()
                  .contains(query),
        )
        .toList();
  }

  List<(Json, Json)> _mediaFor(List<Json> visible) => [
    for (final post in visible)
      for (final item in objects(post['attachments']))
        if (item['kind'] == tab &&
            (item['url']?.toString().isNotEmpty ?? false))
          (post, item),
  ];

  @override
  Widget build(BuildContext context) {
    final sovo = context.sovo;
    // Evaluate each projection once, and only for the active tab.
    late final visible = visiblePosts;
    late final media = _mediaFor(visible);
    return Container(
      key: const ValueKey('profile-timeline'),
      color: sovo.bg,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.savedOnly && widget.selectedTab == null)
            Wrap(
              spacing: SocoTokens.space2,
              children: [
                for (final (id, label) in [
                  ('posts', 'profile.posts'),
                  ('image', 'profile.photos'),
                  ('video', 'profile.videos'),
                ])
                  ChoiceChip(
                    key: ValueKey('profile-tab-$id'),
                    label: Text(tr(context, label)),
                    selected: tab == id,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: (_) {
                      if (_tab == id) return;
                      widget.onSearchScopeChanged?.call();
                      setState(() => _tab = id);
                    },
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
                SovoCard(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _title(context, 'profile.personalInfo'),
                      const SizedBox(height: 6),
                      for (final (icon, value) in [
                        (LucideIcons.mapPin, widget.city),
                        (LucideIcons.briefcase, widget.workplace),
                        (LucideIcons.graduationCap, widget.school),
                      ])
                        if (value.trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                AppIcon(icon, color: sovo.text2, size: 18),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    value,
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: sovo.text,
                                    ),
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
                    Expanded(child: _title(context, 'nav.contacts')),
                    TextButton(
                      key: const ValueKey('profile-open-contacts'),
                      onPressed: widget.onOpenContacts,
                      style: TextButton.styleFrom(foregroundColor: sovo.accent),
                      child: Text(tr(context, 'explore.viewAll')),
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
                                      border: Border.all(color: sovo.line),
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
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: sovo.text,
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
              SovoCard(
                padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                child: Row(
                  children: [
                    UserAvatar(
                      name: widget.displayName,
                      username: widget.username,
                      size: 36,
                      circular: true,
                      fetchProfileImage: !widget.api.isDemo,
                    ),
                    Expanded(
                      child: TextButton(
                        key: const ValueKey('profile-new-post'),
                        onPressed: widget.onCreatePost,
                        style: TextButton.styleFrom(
                          alignment: AlignmentDirectional.centerStart,
                          minimumSize: const Size(0, SocoTokens.touch),
                          foregroundColor: sovo.text2,
                        ),
                        child: Text(tr(context, 'feed.threadPrompt')),
                      ),
                    ),
                    IconButton(
                      tooltip: tr(context, 'profile.photos'),
                      onPressed: widget.onCreatePost,
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        foregroundColor: sovo.accent,
                      ),
                      icon: const AppIcon(LucideIcons.image),
                    ),
                    IconButton(
                      tooltip: tr(context, 'feed.createStory'),
                      onPressed: widget.onCreateStory,
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        foregroundColor: sovo.accent,
                      ),
                      icon: const AppIcon(LucideIcons.circlePlus),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ] else
              Padding(
                padding: const EdgeInsets.only(bottom: SocoTokens.space3),
                child: Row(
                  children: [
                    AppIcon(
                      LucideIcons.lock,
                      size: SocoTokens.iconSm,
                      color: sovo.text2,
                    ),
                    const SizedBox(width: SocoTokens.space2),
                    Expanded(
                      child: Text(
                        tr(context, 'profile.savedPrivate'),
                        style: TextStyle(
                          fontSize: SocoTokens.label,
                          color: sovo.text2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (loading) const Center(child: CircularProgressIndicator()),
            if (error.isNotEmpty)
              Text(error, style: TextStyle(color: sovo.text2)),
            if (!loading && visible.isEmpty && error.isEmpty)
              _empty(
                widget.savedOnly ? 'profile.savedEmpty' : 'profile.postsEmpty',
              ),
            for (final post in visible)
              if (widget.savedOnly && widget.onOpenPost != null)
                _savedPostRow(post, widget.onOpenPost!)
              else
                Card(
                  key: ValueKey('profile-post-${post['id']}'),
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 10),
                  color: sovo.surface,
                  shape: RoundedRectangleBorder(
                    side: BorderSide(color: sovo.line),
                    borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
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
                                circular: true,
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
                                      style: TextStyle(
                                        color: sovo.text,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      displayDateTime(
                                        context,
                                        post['createdAt'],
                                      ),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: sovo.text2,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              AppIcon(LucideIcons.ellipsis, color: sovo.text2),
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
                          Row(
                            spacing: SocoTokens.space5,
                            children: [
                              _metric(
                                LucideIcons.heart,
                                post['likes'],
                                active:
                                    post['liked'] == true ||
                                    (post['myReaction']
                                            ?.toString()
                                            .isNotEmpty ??
                                        false),
                              ),
                              _metric(
                                LucideIcons.messageCircle,
                                post['commentCount'] ??
                                    objects(post['comments']).length,
                              ),
                              _metric(LucideIcons.repeat2, post['repostCount']),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
          ] else if (tab == 'image' || tab == 'video') ...[
            if (media.isEmpty)
              _empty(
                tab == 'image' ? 'profile.photosEmpty' : 'profile.videosEmpty',
              )
            else
              ..._mediaByMonth(context, media),
          ],
          if ((tab == 'posts' || tab == 'image' || tab == 'video') && hasMore)
            TextButton(
              key: const ValueKey('profile-more-posts'),
              onPressed: loadingMore ? null : () => _load(append: true),
              child: Text(tr(context, 'profile.loadMorePosts')),
            ),
        ],
      ),
    );
  }

  Widget _title(BuildContext context, String key) => Text(
    tr(context, key),
    style: TextStyle(
      fontSize: SocoTokens.subtitle,
      fontWeight: FontWeight.w700,
      color: context.sovo.text,
    ),
  );

  Widget _empty(String key) => Padding(
    padding: const EdgeInsets.symmetric(vertical: SocoTokens.space5),
    child: Text(
      tr(context, key),
      textAlign: TextAlign.center,
      style: TextStyle(color: context.sovo.text2),
    ),
  );

  Widget _image(Json item, {BoxFit fit = BoxFit.cover}) => FeedAttachmentImage(
    attachment: item,
    fit: fit,
    errorBuilder: (context, _, _) => ColoredBox(
      color: context.sovo.surface2,
      child: Center(
        child: AppIcon(LucideIcons.imageOff, color: context.sovo.text3),
      ),
    ),
  );

  Widget _videoTile() => ColoredBox(
    color: context.sovo.surface2,
    child: Center(
      child: AppIcon(
        LucideIcons.circlePlay,
        size: 36,
        color: context.sovo.accent,
      ),
    ),
  );

  /// Photos in a three-column grid per month; videos in two tall columns.
  List<Widget> _mediaByMonth(BuildContext context, List<(Json, Json)> media) {
    final photos = tab == 'image';
    if (media.isEmpty) return const [];
    final groups = <String, List<(Json, Json)>>{};
    if (!photos) {
      // Videos form one unlabelled group; reuse the already ordered entries.
      groups[''] = media;
    } else {
      // Media entries from the same post are adjacent. Format its month once.
      late final localizations = MaterialLocalizations.of(context);
      Json? previous;
      var month = '';
      for (final entry in media) {
        if (!identical(previous, entry.$1)) {
          previous = entry.$1;
          final date = DateTime.tryParse(
            entry.$1['createdAt']?.toString() ?? '',
          )?.toLocal();
          month = date == null ? '' : localizations.formatMonthYear(date);
        }
        (groups[month] ??= []).add(entry);
      }
    }
    return [
      for (final (index, group) in groups.entries.indexed) ...[
        if (group.key.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: SocoTokens.space2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    group.key,
                    style: TextStyle(
                      fontSize: SocoTokens.subtitle,
                      fontWeight: FontWeight.w700,
                      color: context.sovo.text,
                    ),
                  ),
                ),
                Text(
                  tr(
                    context,
                    'profile.photoCount',
                  ).replaceAll('{count}', '${group.value.length}'),
                  style: TextStyle(
                    fontSize: SocoTokens.label,
                    fontWeight: FontWeight.w600,
                    color: context.sovo.accent,
                  ),
                ),
              ],
            ),
          ),
        GridView.count(
          key: index == 0 ? const ValueKey('profile-media-grid') : null,
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: SocoTokens.space4),
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: photos ? 3 : 2,
          childAspectRatio: photos ? 1 : .8,
          mainAxisSpacing: photos ? SocoTokens.space1 : SocoTokens.space2,
          crossAxisSpacing: photos ? SocoTokens.space1 : SocoTokens.space2,
          children: [
            for (final (post, item) in group.value)
              InkWell(
                onTap: widget.onOpenPost == null
                    ? null
                    : () => widget.onOpenPost!((post['id'] as num).toInt()),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                  child: photos ? _image(item) : _videoTile(),
                ),
              ),
          ],
        ),
      ],
    ];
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
    final sovo = context.sovo;
    final fallback = ColoredBox(
      color: sovo.primarySoft,
      child: Center(child: AppIcon(LucideIcons.bookmark, color: sovo.accent)),
    );

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      color: sovo.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: sovo.line),
        borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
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
                      content.isEmpty ? tr(context, 'profile.posts') : content,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: sovo.text,
                      ),
                    ),
                    Text(
                      author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: SocoTokens.caption,
                        color: sovo.text2,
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

  Widget _metric(IconData icon, Object? value, {bool active = false}) {
    final count = value is num ? value.toInt() : 0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(
          icon,
          size: SocoTokens.iconMd,
          color: active ? context.sovo.like : context.sovo.text2,
        ),
        if (count > 0) ...[
          const SizedBox(width: 4),
          Text('$count', style: TextStyle(color: context.sovo.text2)),
        ],
      ],
    );
  }

  Widget _postMedia(List<Json> items) {
    Widget image(Json item, BoxFit fit) => ClipRRect(
      borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
      child: item['kind'] == 'image'
          ? _image(item, fit: fit)
          : SizedBox(height: 160, child: _videoTile()),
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
