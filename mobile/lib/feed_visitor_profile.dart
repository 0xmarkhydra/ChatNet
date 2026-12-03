import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';
import 'widgets.dart';
import 'localization.dart';
import 'presentation/mobile_header_search.dart';
import 'features/feed/presentation/widgets/feed_attachment_image.dart';

/// Visitor page shared by post, comment, and story author actions.
/// Opening it after dismissing post detail prevents stacked modal backdrops.
class FeedVisitorProfile extends StatefulWidget {
  const FeedVisitorProfile({
    super.key,
    required this.api,
    required this.username,
    required this.onOpenConversation,
    this.onOpenPost,
  });

  final Api api;
  final String username;
  final ValueChanged<Json> onOpenConversation;
  final ValueChanged<Json>? onOpenPost;

  @override
  State<FeedVisitorProfile> createState() => _FeedVisitorProfileState();
}

class _FeedVisitorProfileState extends State<FeedVisitorProfile> {
  Json? profile;
  List<Json> posts = [];
  List<Json> friends = [];
  List<Json> requests = [];
  bool loading = true;
  bool busy = false;
  String error = '';
  String tab = 'posts';
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  bool _searchOpen = false;

  void _resetSearch() {
    _searchFocus.unfocus();
    _searchController.clear();
    _searchOpen = false;
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  List<Json> get visiblePosts => posts
      .where(
        (post) =>
            "${post['content'] ?? ''} ${post['author'] ?? ''} ${objects(post['attachments']).map((item) => item['name']).join(' ')}"
                .toLowerCase()
                .contains(_searchController.text.trim().toLowerCase()),
      )
      .toList();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final username = Uri.encodeComponent(widget.username);
      final response = object(
        await widget.api.request('GET', '/api/users/$username/profile'),
      );
      final author = Uri.encodeComponent(
        response['username']?.toString() ?? widget.username,
      );
      final timeline = objects(
        await widget.api.request('GET', '/api/posts?author=$author&limit=15'),
      );
      if (!mounted) return;
      setState(() {
        profile = response;
        posts = timeline;
        loading = false;
      });
      // Relationship is supplemental. If unavailable, keep the profile usable.
      try {
        final info = await Future.wait([
          widget.api.request('GET', '/api/friends'),
          widget.api.request('GET', '/api/friends/requests'),
        ]);
        if (!mounted) return;
        setState(() {
          friends = objects(info[0]);
          requests = objects(info[1]);
        });
      } catch (_) {}
    } catch (cause) {
      if (!mounted) return;
      setState(() {
        error = 'Không tải được hồ sơ: $cause';
        loading = false;
      });
    }
  }

  String get _relation {
    final id = profile?['id'];
    if (friends.any((item) => item['id'] == id)) return 'accepted';
    for (final item in requests) {
      if (item['id'] == id) {
        return item['direction'] == 'incoming' ? 'incoming' : 'outgoing';
      }
    }
    return 'none';
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _friendAction() async {
    final id = (profile?['id'] as num?)?.toInt();
    if (id == null || busy) return;
    setState(() => busy = true);
    try {
      final relation = _relation;
      if (relation == 'accepted' || relation == 'outgoing') {
        await widget.api.request('DELETE', '/api/friends/$id');
      } else if (relation == 'incoming') {
        await widget.api.request('POST', '/api/friends/$id/accept');
      } else {
        await widget.api.request('POST', '/api/friends/$id');
      }
      final data = await Future.wait([
        widget.api.request('GET', '/api/friends'),
        widget.api.request('GET', '/api/friends/requests'),
      ]);
      if (!mounted) return;
      setState(() {
        friends = objects(data[0]);
        requests = objects(data[1]);
      });
    } catch (cause) {
      _show('Không cập nhật được kết bạn: $cause');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _message() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final room = object(
        await widget.api.request('POST', '/api/conversations/direct', {
          'username': profile?['username']?.toString() ?? widget.username,
        }),
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.onOpenConversation(room);
    } catch (cause) {
      _show('Không thể mở hội thoại: $cause');
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final person = profile;
    final name = person?['displayName']?.toString().isNotEmpty == true
        ? person!['displayName'].toString()
        : widget.username;
    final relation = _relation;
    final resolvedUsername = person?['username']?.toString() ?? widget.username;
    final coverUrl = person?['coverSet'] == true
        ? profileAssetUrl(
            resolvedUsername,
            'cover',
            version: person?['updatedAt'],
          )
        : null;
    final media = [
      for (final post in visiblePosts)
        for (final item in objects(post['attachments']))
          if (item['kind'] == tab &&
              (item['url']?.toString().isNotEmpty ?? false))
            (post, item),
    ];
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: _searchOpen
            ? MobileHeaderSearchField(
                inputKey: const ValueKey('visitor-header-search'),
                controller: _searchController,
                focusNode: _searchFocus,
                onChanged: (_) => setState(() {}),
              )
            : const Text('Trang cá nhân'),
        backgroundColor: Colors.white,
        actions: [
          if (_searchOpen)
            MobileSearchAction(
              back: true,
              onPressed: () => setState(_resetSearch),
            )
          else ...[
            MobileSearchAction(
              key: const ValueKey('visitor-search-open'),
              onPressed: () {
                setState(() => _searchOpen = true);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _searchOpen) _searchFocus.requestFocus();
                });
              },
            ),
            IconButton(
              tooltip: 'Làm mới hồ sơ',
              onPressed: loading ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ],
      ),
      body: loading && person == null
          ? const Center(child: CircularProgressIndicator())
          : error.isNotEmpty && person == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(error, textAlign: TextAlign.center),
                  TextButton(onPressed: _load, child: const Text('Thử lại')),
                ],
              ),
            )
          : ListView(
              key: const ValueKey('visitor-profile-content'),
              children: [
                Container(
                  color: Colors.white,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Stack(
                        alignment: Alignment.topCenter,
                        children: [
                          SizedBox(
                            height: 250,
                            width: double.infinity,
                            child: DecoratedBox(
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    Color(0xFF2870F5),
                                    Color(0xFF8156F0),
                                  ],
                                ),
                              ),
                              child: coverUrl == null
                                  ? null
                                  : FeedAttachmentImage(
                                      attachment: {'url': coverUrl},
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) =>
                                          const SizedBox.shrink(),
                                    ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(top: 222),
                            child: Container(
                              height: 92,
                              width: double.infinity,
                              decoration: const BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.vertical(
                                  top: Radius.circular(28),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 134,
                            child: Container(
                              key: const ValueKey('visitor-profile-avatar'),
                              height: 180,
                              width: 180,
                              padding: const EdgeInsets.all(5),
                              decoration: const BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                              ),
                              child: UserAvatar(
                                name: name,
                                username: resolvedUsername,
                                size: 170,
                                circular: true,
                                online: person?['online'] == true,
                                fetchProfileImage: !widget.api.isDemo,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              name,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: socoNavy,
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '@$resolvedUsername',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: socoMuted),
                            ),
                            if (person?['bio']?.toString().isNotEmpty == true)
                              Padding(
                                padding: const EdgeInsets.only(top: 9),
                                child: Text(
                                  person!['bio'].toString(),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            if ((person?['friendCount'] as num? ?? 0) > 0)
                              Text(
                                '${person!['friendCount']} người bạn',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            const SizedBox(height: 14),
                            Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                FilledButton.icon(
                                  onPressed: busy ? null : _message,
                                  icon: const Icon(
                                    Icons.chat_bubble_outline_rounded,
                                  ),
                                  label: const Text('Nhắn tin'),
                                ),
                                if (resolvedUsername !=
                                    widget.api.user['username'])
                                  OutlinedButton.icon(
                                    onPressed:
                                        busy ||
                                            (relation == 'none' &&
                                                person?['allowFriendRequests'] ==
                                                    false)
                                        ? null
                                        : _friendAction,
                                    icon: Icon(
                                      relation == 'accepted'
                                          ? Icons.person_remove_alt_1_outlined
                                          : Icons.person_add_alt_1_outlined,
                                    ),
                                    label: Text(switch (relation) {
                                      'accepted' => 'Hủy kết bạn',
                                      'incoming' => 'Chấp nhận kết bạn',
                                      'outgoing' => 'Hủy lời mời',
                                      _ => 'Kết bạn',
                                    }),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      for (final item in [
                        ('posts', 'Bài viết'),
                        ('image', 'Ảnh'),
                        ('video', 'Video'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: TextButton(
                            key: ValueKey('visitor-tab-${item.$1}'),
                            onPressed: () {
                              if (tab == item.$1) return;
                              setState(() {
                                _resetSearch();
                                tab = item.$1;
                              });
                            },
                            style: TextButton.styleFrom(
                              backgroundColor: tab == item.$1
                                  ? const Color(0xFFE2ECFF)
                                  : Colors.transparent,
                              foregroundColor: tab == item.$1
                                  ? socoBlue
                                  : socoNavy,
                              minimumSize: const Size(0, 44),
                              shape: const StadiumBorder(),
                            ),
                            child: Text(item.$2),
                          ),
                        ),
                    ],
                  ),
                ),
                if (tab == 'posts') ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr(context, 'profile.personalInfo'),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        for (final detail in [
                          (Icons.location_on_outlined, person?['city']),
                          (Icons.work_outline, person?['workplace']),
                          (Icons.school_outlined, person?['school']),
                        ])
                          if (detail.$2?.toString().trim().isNotEmpty == true)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Row(
                                children: [
                                  Icon(detail.$1, color: socoMuted, size: 20),
                                  const SizedBox(width: 10),
                                  Expanded(child: Text(detail.$2.toString())),
                                ],
                              ),
                            ),
                      ],
                    ),
                  ),
                  const Divider(thickness: 6, color: socoCanvas),
                  for (final post in visiblePosts)
                    InkWell(
                      key: ValueKey('visitor-post-${post['id']}'),
                      onTap: widget.onOpenPost == null
                          ? null
                          : () => widget.onOpenPost!(post),
                      child: Container(
                        padding: const EdgeInsets.all(15),
                        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          border: Border.all(color: socoLine),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: const TextStyle(
                                color: socoNavy,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              post['content']?.toString() ?? '',
                              maxLines: 8,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (objects(post['attachments']).isNotEmpty) ...[
                              const SizedBox(height: 8),
                              for (final item in objects(post['attachments']))
                                if (item['kind'] == 'image')
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxHeight: 440,
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: FeedAttachmentImage(
                                          attachment: item,
                                          fit: BoxFit.contain,
                                          errorBuilder: (_, _, _) => const Icon(
                                            Icons.broken_image_outlined,
                                            color: socoMuted,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                            ],
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Text(
                                  '${post['likes'] ?? 0} lượt thích',
                                  style: const TextStyle(
                                    color: socoMuted,
                                    fontSize: 12,
                                  ),
                                ),
                                const Spacer(),
                                const Icon(
                                  Icons.open_in_new_rounded,
                                  color: socoBlue,
                                  size: 15,
                                ),
                                const SizedBox(width: 4),
                                const Text(
                                  'Xem bài viết',
                                  style: TextStyle(
                                    color: socoBlue,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (!loading && visiblePosts.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Text(
                          'Người này chưa có bài viết để hiển thị.',
                          style: TextStyle(color: socoMuted),
                        ),
                      ),
                    ),
                ] else if (media.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      tab == 'image' ? 'Chưa có ảnh.' : 'Chưa có video.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: GridView.builder(
                      key: const ValueKey('visitor-media-grid'),
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 6,
                            crossAxisSpacing: 6,
                          ),
                      itemCount: media.length,
                      itemBuilder: (_, index) {
                        final item = media[index];
                        return InkWell(
                          onTap: () => widget.onOpenPost?.call(item.$1),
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
                                      child: Icon(Icons.play_circle_outline),
                                    ),
                                  ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
    );
  }
}
