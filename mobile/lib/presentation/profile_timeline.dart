import 'package:flutter/material.dart';

import '../api.dart';
import '../localization.dart';
import '../theme.dart';
import '../widgets.dart';

/// Native Dart counterpart of the PWA ProfilePage tabs. The profile editor
/// remains outside this widget, so tab switching never discards edits.
class ProfileTimeline extends StatefulWidget {
  const ProfileTimeline({
    super.key,
    required this.api,
    this.refreshRequest = 0,
    this.savedOnly = false,
    this.selectedTab,
    this.onEditProfile,
    this.highlights,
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
  });

  final Api api;
  final int refreshRequest;
  final bool savedOnly;
  final String? selectedTab;
  final VoidCallback? onEditProfile;
  final Widget? highlights;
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

  @override
  State<ProfileTimeline> createState() => _ProfileTimelineState();
}

class _ProfileTimelineState extends State<ProfileTimeline> {
  String _tab = 'posts';
  String get tab => widget.selectedTab ?? _tab;
  List<Json> posts = [];
  List<Json> friends = [];
  bool loading = true;
  bool loadingMore = false;
  bool hasMore = false;
  String error = '';
  static const pageSize = 15;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ProfileTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshRequest != widget.refreshRequest ||
        oldWidget.username != widget.username) {
      _load();
    }
  }

  Future<void> _load({bool append = false}) async {
    if (loadingMore) return;
    setState(() {
      if (append) {
        loadingMore = true;
      } else {
        loading = true;
      }
      error = '';
    });
    try {
      final before = append && posts.isNotEmpty
          ? '&before=${posts.map((post) => (post['id'] as num).toInt()).reduce((a, b) => a < b ? a : b)}'
          : '';
      final response = await widget.api.request(
        'GET',
        '/api/posts?scope=${widget.savedOnly ? 'saved' : 'mine'}&limit=$pageSize$before',
      );
      final result = objects(response);
      List<Json> loadedFriends = friends;
      if (!append && !widget.savedOnly) {
        try {
          loadedFriends = objects(
            await widget.api.request('GET', '/api/friends'),
          ).where((user) => user['status'] == 'accepted').toList();
        } catch (_) {
          // Timeline availability must not depend on optional friends fetch.
        }
      }
      if (!mounted) return;
      final seen = append ? posts.map((p) => p['id']).toSet() : <Object?>{};
      final fresh = result.where((p) => seen.add(p['id'])).toList();
      setState(() {
        posts = append ? [...posts, ...fresh] : fresh;
        friends = loadedFriends;
        hasMore = result.length == pageSize && fresh.isNotEmpty;
      });
    } catch (cause) {
      if (mounted) setState(() => error = 'Không tải được bài viết: $cause');
    } finally {
      if (mounted) {
        setState(() {
          loading = false;
          loadingMore = false;
        });
      }
    }
  }

  List<(int, Json)> get media => [
    for (final post in posts)
      for (final item in objects(post['attachments']))
        if (item['kind'] == tab &&
            (item['url']?.toString().isNotEmpty ?? false))
          ((post['id'] as num).toInt(), item),
  ];

  @override
  Widget build(BuildContext context) {
    const items = [
      ('posts', 'Bài viết'),
      ('about', 'Giới thiệu'),
      ('friends', 'Bạn bè'),
      ('image', 'Ảnh'),
      ('video', 'Video'),
    ];
    return Container(
      key: const ValueKey('profile-timeline'),
      margin: widget.selectedTab == null
          ? const EdgeInsets.fromLTRB(9, 0, 9, 12)
          : EdgeInsets.zero,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: widget.selectedTab == null ? Border.all(color: socoLine) : null,
        borderRadius: BorderRadius.circular(
          widget.selectedTab == null ? 18 : 0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.savedOnly && widget.selectedTab == null)
            Row(
              children: [
                for (final item in items)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: InkWell(
                        key: ValueKey('profile-tab-${item.$1}'),
                        onTap: () => setState(() => _tab = item.$1),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 11,
                            horizontal: 2,
                          ),
                          decoration: BoxDecoration(
                            color: tab == item.$1
                                ? socoSoftBlue
                                : const Color(0xFFF8F9FC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: tab == item.$1 ? socoBlue : socoLine,
                            ),
                          ),
                          child: Text(
                            item.$2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: tab == item.$1 ? socoBlue : socoMuted,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          if (tab == 'posts') ...[
            if (!widget.savedOnly && widget.selectedTab != null) ...[
              _profileDetails(context),
              const SizedBox(height: 20),
              _friendsPreview(context),
              const SizedBox(height: 20),
              if (widget.highlights != null) widget.highlights!,
              if (widget.onCreatePost != null)
                Row(
                  children: [
                    UserAvatar(
                      name: widget.displayName,
                      username: widget.username,
                      size: 40,
                      circular: true,
                      fetchProfileImage: !widget.api.isDemo,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: widget.onCreatePost,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(tr(context, 'feed.threadPrompt')),
                        ),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 12),
              const Divider(height: 8, thickness: 8, color: socoCanvas),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.savedOnly ? 'Bài viết đã lưu' : 'Bài viết của bạn',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                ),
                IconButton(
                  key: const ValueKey('profile-reload-posts'),
                  tooltip: 'Làm mới bài viết',
                  onPressed: loading ? null : _load,
                  icon: const Icon(Icons.refresh_rounded),
                ),
                if (!widget.savedOnly)
                  IconButton(
                    key: const ValueKey('profile-new-post'),
                    tooltip: 'Đăng bài mới',
                    onPressed: widget.onCreatePost,
                    icon: const Icon(Icons.add_rounded),
                  ),
              ],
            ),
            if (loading) const Center(child: CircularProgressIndicator()),
            if (error.isNotEmpty)
              Text(error, style: const TextStyle(color: Colors.red)),
            if (!loading && posts.isEmpty && error.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Text(
                  widget.savedOnly
                      ? 'Chưa có bài viết đã lưu.'
                      : 'Bạn chưa có bài viết nào.',
                ),
              ),
            for (final post in posts)
              Card(
                key: ValueKey('profile-post-${post['id']}'),
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 10),
                color: Colors.white,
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
                                  post['author']?.toString() ?? widget.username,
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
                        if ((post['content']?.toString() ?? '').isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(post['content'].toString()),
                        ],
                        if (objects(post['attachments']).isNotEmpty) ...[
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: SizedBox(
                              width: double.infinity,
                              height: 180,
                              child: Builder(
                                builder: (context) {
                                  final attachment = objects(
                                    post['attachments'],
                                  ).first;
                                  final url =
                                      attachment['url']?.toString() ?? '';
                                  return attachment['kind'] == 'image' &&
                                          url.isNotEmpty
                                      ? Image.network(
                                          url,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) =>
                                              const Center(
                                                child: Icon(
                                                  Icons.broken_image_outlined,
                                                ),
                                              ),
                                        )
                                      : const ColoredBox(
                                          color: socoSoftBlue,
                                          child: Center(
                                            child: Icon(
                                              Icons.play_circle_outline_rounded,
                                              size: 40,
                                            ),
                                          ),
                                        );
                                },
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        const Divider(height: 1),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: const [
                            Icon(
                              Icons.favorite_border_rounded,
                              color: socoMuted,
                            ),
                            Icon(Icons.mode_comment_outlined, color: socoMuted),
                            Icon(Icons.share_outlined, color: socoMuted),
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
                          ? Image.network(
                              item.$2['url']?.toString() ?? '',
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
          ] else if (tab == 'about') ...[
            const Text(
              'Giới thiệu',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            ListTile(
              title: const Text('Tên hiển thị'),
              subtitle: Text(widget.displayName),
            ),
            ListTile(
              title: const Text('Username'),
              subtitle: Text('@${widget.username}'),
            ),
            if (widget.bio.isNotEmpty)
              ListTile(
                title: const Text('Tiểu sử'),
                subtitle: Text(widget.bio),
              ),
            if (widget.city.isNotEmpty)
              ListTile(
                title: const Text('Thành phố'),
                subtitle: Text(widget.city),
              ),
            if (widget.workplace.isNotEmpty)
              ListTile(
                title: const Text('Nơi làm việc'),
                subtitle: Text(widget.workplace),
              ),
            if (widget.school.isNotEmpty)
              ListTile(
                title: const Text('Trường học'),
                subtitle: Text(widget.school),
              ),
            if (widget.email.isNotEmpty)
              ListTile(
                title: const Text('Email (chỉ bạn xem)'),
                subtitle: Text(widget.email),
              ),
          ] else ...[
            Text(
              '${friends.length} bạn bè',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            for (final friend in friends)
              Material(
                type: MaterialType.transparency,
                child: ListTile(
                  key: ValueKey('profile-friend-${friend['id']}'),
                  leading: UserAvatar(
                    name:
                        friend['displayName']?.toString() ??
                        friend['username']?.toString() ??
                        '',
                    username: friend['username']?.toString(),
                    size: 38,
                    fetchProfileImage: !widget.api.isDemo,
                  ),
                  title: Text(
                    friend['displayName']?.toString() ??
                        friend['username']?.toString() ??
                        '',
                  ),
                  onTap: widget.onViewFriend == null
                      ? null
                      : () => widget.onViewFriend!(
                          friend['username']?.toString() ?? '',
                        ),
                ),
              ),
            if (friends.isEmpty) const Text('Chưa có bạn bè trong danh bạ.'),
            TextButton.icon(
              key: const ValueKey('profile-open-contacts'),
              onPressed: widget.onOpenContacts,
              icon: const Icon(Icons.people_outline_rounded),
              label: const Text('Mở danh bạ'),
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

  Widget _profileDetails(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              tr(context, 'profile.details'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          IconButton(
            tooltip: tr(context, 'profile.editProfile'),
            onPressed: widget.onEditProfile,
            icon: const Icon(Icons.edit_outlined, size: 20),
          ),
        ],
      ),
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
                Icon(detail.$1, size: 20, color: socoMuted),
                const SizedBox(width: 8),
                Expanded(child: Text(detail.$2)),
              ],
            ),
          ),
      TextButton(
        onPressed: () => widget.onEditProfile?.call(),
        child: Text(tr(context, 'profile.editProfile')),
      ),
    ],
  );

  Widget _friendsPreview(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              tr(context, 'nav.contacts'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          TextButton(
            onPressed: widget.onOpenContacts,
            child: Text(tr(context, 'profile.allFriends')),
          ),
        ],
      ),
      Text(
        '${friends.length} ${tr(context, 'nav.contacts')}',
        style: const TextStyle(color: socoMuted),
      ),
      const SizedBox(height: 8),
      LayoutBuilder(
        builder: (context, constraints) {
          final width = (constraints.maxWidth - 16) / 3;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final friend in friends.take(6))
                SizedBox(
                  width: width,
                  child: InkWell(
                    onTap: widget.onViewFriend == null
                        ? null
                        : () => widget.onViewFriend!(
                            friend['username']?.toString() ?? '',
                          ),
                    child: Column(
                      children: [
                        UserAvatar(
                          name:
                              friend['displayName']?.toString() ??
                              friend['username']?.toString() ??
                              '',
                          username: friend['username']?.toString(),
                          size: width.clamp(44.0, 96.0).toDouble(),
                          fetchProfileImage: !widget.api.isDemo,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          friend['displayName']?.toString() ??
                              friend['username']?.toString() ??
                              '',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );
}
