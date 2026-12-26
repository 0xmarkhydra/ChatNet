import 'dart:math' as math;

import 'public_post_location.dart';
import 'features/feed/presentation/widgets/post_extras_view.dart';
import 'package:flutter/material.dart';

import 'api.dart';
import 'core/theme/soco_tokens.dart';
import 'core/widgets/app_icon.dart';
import 'core/widgets/sky_app_bar.dart';
import 'core/widgets/sky_scene.dart';
import 'core/widgets/sovo_card.dart';
import 'widgets.dart';
import 'localization.dart';
import 'presentation/mobile_header_search.dart';
import 'theme.dart';
import 'features/feed/presentation/widgets/feed_attachment_image.dart';
import 'core/theme/sovo_hues.dart';

const _heroAvatar = 68.0;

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
    } catch (_) {
      if (!mounted) return;
      setState(() {
        error = tr(context, 'visitor.loadFailed');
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

  void _show(String key) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(tr(context, key))));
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
    } catch (_) {
      _show('visitor.friendFailed');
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
    } catch (_) {
      _show('visitor.messageFailed');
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
    final media = [
      for (final post in visiblePosts)
        for (final item in objects(post['attachments']))
          if (item['kind'] == tab &&
              (item['url']?.toString().isNotEmpty ?? false))
            (post, item),
    ];
    final coverUrl =
        person?['coverUrl']?.toString() ??
        (person?['coverSet'] == true
            ? profileAssetUrl(
                resolvedUsername,
                'cover',
                version: person?['updatedAt'],
              )
            : '');
    return Scaffold(
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        scene: SkyScene.explore,
        title: '@$resolvedUsername',
        image: coverUrl.isEmpty
            ? null
            : Image.network(
                coverUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Image.asset(
                  'assets/travel/scenes/tokyo.jpg',
                  fit: BoxFit.cover,
                ),
              ),
        actions: [
          IconButton(
            key: const ValueKey('visitor-search-open'),
            tooltip: tr(context, 'common.search'),
            isSelected: _searchOpen,
            onPressed: () {
              setState(() {
                if (_searchOpen) {
                  _resetSearch();
                } else {
                  _searchOpen = true;
                }
              });
              if (!_searchOpen) return;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && _searchOpen) _searchFocus.requestFocus();
              });
            },
            icon: AppIcon(_searchOpen ? LucideIcons.x : LucideIcons.search),
          ),
          IconButton(
            tooltip: tr(context, 'visitor.refresh'),
            onPressed: loading ? null : _load,
            icon: const AppIcon(LucideIcons.refreshCw),
          ),
        ],
        bodyHeight: person == null ? 0 : _heroHeight(context, person),
        body: person == null
            ? null
            : _hero(context, person, name, resolvedUsername, relation),
      ),
      body: loading && person == null
          ? const Center(child: CircularProgressIndicator())
          : error.isNotEmpty && person == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(error, textAlign: TextAlign.center),
                  TextButton(
                    onPressed: _load,
                    child: Text(tr(context, 'common.retry')),
                  ),
                ],
              ),
            )
          : ListView(
              key: const ValueKey('visitor-profile-content'),
              padding: EdgeInsets.fromLTRB(
                SocoTokens.space4,
                SocoTokens.space2,
                SocoTokens.space4,
                SocoTokens.space6 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                SovoSegmented<String>(
                  items: {
                    'posts': tr(context, 'profile.posts'),
                    'image': tr(context, 'profile.photos'),
                    'video': tr(context, 'profile.videos'),
                  },
                  value: tab,
                  itemKey: (value) => ValueKey('visitor-tab-$value'),
                  onChanged: (value) {
                    if (tab == value) return;
                    setState(() {
                      _resetSearch();
                      tab = value;
                    });
                  },
                ),
                if (_searchOpen) ...[
                  const SizedBox(height: SocoTokens.space3),
                  MobileHeaderSearchField(
                    inputKey: const ValueKey('visitor-header-search'),
                    controller: _searchController,
                    focusNode: _searchFocus,
                    onChanged: (_) => setState(() {}),
                  ),
                ],
                const SizedBox(height: SocoTokens.space3),
                if (tab == 'posts') ...[
                  ..._details(context, person),
                  for (final post in visiblePosts)
                    _postCard(context, post, name),
                  if (!loading && visiblePosts.isEmpty)
                    _empty(context, 'visitor.noPosts'),
                ] else if (media.isEmpty)
                  _empty(
                    context,
                    tab == 'image' ? 'visitor.noPhotos' : 'visitor.noVideos',
                  )
                else
                  GridView.builder(
                    key: const ValueKey('visitor-media-grid'),
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: SocoTokens.space1,
                          crossAxisSpacing: SocoTokens.space1,
                        ),
                    itemCount: media.length,
                    itemBuilder: (_, index) {
                      final (post, item) = media[index];
                      return InkWell(
                        onTap: () => widget.onOpenPost?.call(post),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            SocoTokens.radiusMd,
                          ),
                          child: item['kind'] == 'image'
                              ? _image(item, BoxFit.cover)
                              : ColoredBox(
                                  color: context.sovo.surface2,
                                  child: Center(
                                    child: AppIcon(
                                      LucideIcons.circlePlay,
                                      color: context.sovo.accent,
                                    ),
                                  ),
                                ),
                        ),
                      );
                    },
                  ),
              ],
            ),
    );
  }

  List<String> _heroLines(BuildContext context, Json person) {
    final friendCount = person['friendCount'];
    return [
      person['bio']?.toString().trim() ?? '',
      [
        person['city']?.toString().trim() ?? '',
        if (friendCount is num && friendCount > 0)
          tr(context, 'visitor.friends').replaceAll('{count}', '$friendCount'),
      ].where((part) => part.isNotEmpty).join(' · '),
    ].where((line) => line.isNotEmpty).toList();
  }

  /// Larger text makes the name and its lines taller than the avatar.
  double _heroHeight(BuildContext context, Json person) {
    // SkyBar stops scaling at 1.3.
    final text = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    final identity =
        text.scale(SocoTokens.page) * 1.25 +
        _heroLines(context, person).length *
            text.scale(SocoTokens.caption) *
            1.4;
    return 136 + math.max(0, (identity - _heroAvatar).ceilToDouble());
  }

  Widget _hero(
    BuildContext context,
    Json person,
    String name,
    String username,
    String relation,
  ) {
    final lines = _heroLines(context, person);
    return Column(
      children: [
        Row(
          children: [
            UserAvatar(
              name: name,
              username: username,
              size: _heroAvatar,
              circular: true,
              online: person['online'] == true,
              imageUrl:
                  person['avatarUrl']?.toString() ??
                  (person['avatarSet'] == true
                      ? profileAssetUrl(
                          username,
                          'avatar',
                          version: person['updatedAt'],
                        )
                      : null),
              fetchProfileImage: !widget.api.isDemo,
            ),
            const SizedBox(width: SocoTokens.space3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: SkyColors.ink,
                      fontSize: SocoTokens.page,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  for (final line in lines)
                    Text(
                      line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SkyColors.inkSoft,
                        fontSize: SocoTokens.caption,
                        height: 1.4,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: SocoTokens.space3),
        Row(
          spacing: SocoTokens.space2,
          children: [
            if (username != widget.api.user['username'])
              Expanded(
                child: _heroButton(
                  icon: relation == 'accepted' || relation == 'outgoing'
                      ? LucideIcons.userMinus
                      : LucideIcons.userPlus,
                  label: tr(context, switch (relation) {
                    'accepted' => 'friend.unfriend',
                    'incoming' => 'visitor.accept',
                    'outgoing' => 'explore.friendCancel',
                    _ => 'explore.friendInvite',
                  }),
                  filled: relation == 'none' || relation == 'incoming',
                  onPressed:
                      busy ||
                          (relation == 'none' &&
                              person['allowFriendRequests'] == false)
                      ? null
                      : _friendAction,
                ),
              ),
            Expanded(
              child: _heroButton(
                icon: LucideIcons.messageCircle,
                label: tr(context, 'friend.message'),
                filled: relation == 'accepted' || relation == 'outgoing',
                onPressed: busy ? null : _message,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _heroButton({
    required IconData icon,
    required String label,
    required bool filled,
    required VoidCallback? onPressed,
  }) {
    final ink = filled ? SovoHues.blue700 : SkyColors.ink;
    return TextButton.icon(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: ink,
        disabledForegroundColor: ink.withValues(alpha: .6),
        backgroundColor: filled ? Colors.white : SkyColors.glassStrong,
        side: filled ? null : const BorderSide(color: SkyColors.glassLine),
        minimumSize: const Size(0, SocoTokens.touch),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontFamily: 'Be Vietnam Pro',
          fontSize: SocoTokens.label,
          fontWeight: FontWeight.w600,
        ),
      ),
      icon: AppIcon(icon, size: SocoTokens.iconSm),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }

  List<Widget> _details(BuildContext context, Json? person) {
    final rows = [
      for (final (icon, value) in [
        (LucideIcons.briefcase, person?['workplace']),
        (LucideIcons.graduationCap, person?['school']),
      ])
        if (value?.toString().trim().isNotEmpty == true)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: SocoTokens.space1),
            child: Row(
              children: [
                AppIcon(
                  icon,
                  color: context.sovo.text2,
                  size: SocoTokens.iconSm,
                ),
                const SizedBox(width: SocoTokens.space2),
                Expanded(
                  child: Text(
                    value.toString(),
                    style: TextStyle(color: context.sovo.text),
                  ),
                ),
              ],
            ),
          ),
    ];
    if (rows.isEmpty) return const [];
    return [
      SovoCard(
        padding: const EdgeInsets.symmetric(
          horizontal: SocoTokens.space4,
          vertical: SocoTokens.space2,
        ),
        child: Column(children: rows),
      ),
      const SizedBox(height: SocoTokens.space3),
    ];
  }

  Widget _empty(BuildContext context, String key) => Padding(
    padding: const EdgeInsets.all(SocoTokens.space6),
    child: Text(
      tr(context, key),
      textAlign: TextAlign.center,
      style: TextStyle(color: context.sovo.text2),
    ),
  );

  Widget _image(Json item, BoxFit fit) => FeedAttachmentImage(
    attachment: item,
    fit: fit,
    errorBuilder: (context, _, _) => ColoredBox(
      color: context.sovo.surface2,
      child: Center(
        child: AppIcon(LucideIcons.imageOff, color: context.sovo.text3),
      ),
    ),
  );

  Widget _postCard(BuildContext context, Json post, String name) {
    final sovo = context.sovo;
    final images = objects(
      post['attachments'],
    ).where((item) => item['kind'] == 'image');
    return Padding(
      padding: const EdgeInsets.only(bottom: SocoTokens.space3),
      child: SovoCard(
        padding: EdgeInsets.zero,
        child: InkWell(
          key: ValueKey('visitor-post-${post['id']}'),
          onTap: widget.onOpenPost == null
              ? null
              : () => widget.onOpenPost!(post),
          child: Padding(
            padding: const EdgeInsets.all(SocoTokens.space3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    color: sovo.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: SocoTokens.space1),
                Text(
                  postContentWithoutLocation(post),
                  maxLines: 8,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: sovo.text),
                ),
                PostExtrasView(content: post['content']),
                for (final item in images)
                  Padding(
                    padding: const EdgeInsets.only(top: SocoTokens.space2),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 440),
                        child: _image(item, BoxFit.contain),
                      ),
                    ),
                  ),
                const SizedBox(height: SocoTokens.space2),
                Row(
                  children: [
                    AppIcon(
                      LucideIcons.heart,
                      size: SocoTokens.iconSm,
                      color: sovo.text2,
                    ),
                    const SizedBox(width: SocoTokens.space1),
                    Text(
                      tr(
                        context,
                        'visitor.likes',
                      ).replaceAll('{count}', '${post['likes'] ?? 0}'),
                      style: TextStyle(
                        color: sovo.text2,
                        fontSize: SocoTokens.caption,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
