part of '../../../../feed_screen.dart';

/// A post card in the feed.
extension _FeedPost on _FeedScreenState {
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
