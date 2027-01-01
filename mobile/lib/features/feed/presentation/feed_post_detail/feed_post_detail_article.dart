part of '../../../../feed_post_detail.dart';

/// The post article, its actions, sorting and the thread view.
extension _PostDetailArticle on _FeedPostDetailState {
  void _openTopic(String topic) => Navigator.of(context).pushNamed(
    Uri(
      path: '/discover',
      queryParameters: {'tab': 'topics', 'topic': topic},
    ).toString(),
  );

  Widget _postArticle({bool ancestor = false}) {
    final author = post['author']?.toString() ?? '';
    final display = post['authorDisplayName']?.toString().isNotEmpty == true
        ? post['authorDisplayName'].toString()
        : author;
    final caption = PostExtras.parse(post['content']?.toString() ?? '').caption;
    final background = postBackgroundDecoration(
      post['background']?.toString() ?? '',
    );
    return Container(
      key: const ValueKey('post-detail-original-article'),
      color: context.sovo.bg,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (post['repostKind'] == 'quick')
            Padding(
              padding: EdgeInsets.only(bottom: 9),
              child: Row(
                children: [
                  AppIcon(
                    LucideIcons.repeat2,
                    size: SocoTokens.iconSm,
                    color: context.sovo.text2,
                  ),
                  SizedBox(width: 5),
                  Text(
                    tr(context, 'feed.reposted'),
                    style: TextStyle(
                      color: context.sovo.text2,
                      fontSize: SocoTokens.caption,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              UserAvatar(
                name: display,
                username: author,
                size: 44,
                circular: true,
                showShadow: false,
                fetchProfileImage: !widget.api.isDemo,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FeedPostAuthorLine(
                      name: display,
                      time: _relative(
                        post['createdAt'],
                      ).replaceFirst(' trước', ''),
                      visibility: post['visibility']?.toString(),
                      onAuthorTap: () => _visit(author),
                      authorKey: const ValueKey('post-detail-author'),
                    ),
                    PostSnapBadge(post: post),
                    TopicLinks(post: post, onOpen: _openTopic),
                    PublicPostLocationLink(post: post),
                    if (post['visibility'] == 'public' &&
                        post['publishLocation'] is Map &&
                        namedPostCheckIn(post).isNotEmpty)
                      PublicPostLocationLink(post: post, checkInOnly: true),
                  ],
                ),
              ),
              IconButton(
                tooltip: tr(context, 'feed.postOptions'),
                onPressed: () => widget.onPostAction(post, 'options'),
                icon: const AppIcon(
                  LucideIcons.ellipsis,
                  size: SocoTokens.iconSm,
                ),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  foregroundColor: context.sovo.text2,
                ),
              ),
            ],
          ),
          Padding(
            padding: EdgeInsets.only(left: ancestor ? 55 : 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (caption.trim().isNotEmpty) ...[
                  const SizedBox(height: 13),
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.all(background == null ? 0 : 20),
                    decoration: background,
                    child: TranslatedPostText(
                      text: caption,
                      api: widget.api,
                      cache: _translations,
                      target:
                          ref
                              .watch(preferencesProvider)
                              .value
                              ?.targetLanguage ??
                          '',
                      colored: background != null,
                      onOpen: () {},
                      maxLines: null,
                      fontSize: SocoTokens.body,
                      linkFontSize: SocoTokens.caption,
                    ),
                  ),
                ],
                PostExtrasView(content: post['content']),
                if (objects(post['attachments']).isNotEmpty) ...[
                  const SizedBox(height: 12),
                  FeedPostMedia(
                    items: objects(post['attachments']),
                    post: post,
                    onLike: liking
                        ? null
                        : () => _like(emoji: togglePostReactionEmoji(post)),
                    onAction: (action) async {
                      if (!mounted) return;
                      switch (action) {
                        case 'comment':
                          if (submitting) return;
                          _returnToPost();
                          commentFocus.requestFocus();
                        case 'repost':
                          await widget.onShare(post);
                        case 'share':
                          await widget.onPostAction(post, 'share');
                      }
                    },
                  ),
                ],
                // TH-04: the detail shows the whole self-thread in order.
                FeedThreadParts(
                  post: post,
                  fetchProfileImage: !widget.api.isDemo,
                ),
                if (post['originalPost'] is Map) ...[
                  const SizedBox(height: 12),
                  Container(
                    key: const ValueKey('post-detail-original-preview'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: context.sovo.surface2,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: context.sovo.line),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (post['originalPost'] as Map)['authorDisplayName']
                                  ?.toString() ??
                              (post['originalPost'] as Map)['author']
                                  ?.toString() ??
                              '',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          PostExtras.parse(
                            (post['originalPost'] as Map)['content']
                                    ?.toString() ??
                                '',
                          ).caption,
                          maxLines: 8,
                          overflow: TextOverflow.ellipsis,
                        ),
                        PostExtrasView(
                          content: (post['originalPost'] as Map)['content'],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    if (saving) return;
    _rebuild(() => saving = true);
    try {
      final updated = object(
        await widget.api.request('POST', '/api/posts/$postId/save'),
      );
      if (updated['saved'] is! bool) {
        throw ApiError(tr(context, 'feedx.saveFailed'));
      }
      _update({...post, ...updated});
    } catch (error) {
      _show(error.toString());
    } finally {
      if (mounted) _rebuild(() => saving = false);
    }
  }

  void _showActivity() {
    final likes = (post['likes'] as num?)?.toInt() ?? 0;
    final reactions = objects(post['reactions']);
    showReactionParticipants(
      context,
      api: widget.api,
      id: postId,
      isPost: true,
      reactions: reactions.isEmpty && likes > 0
          ? [
              {'emoji': '👍', 'count': likes},
            ]
          : reactions,
    );
  }

  Future<void> _chooseReaction() async {
    final current = post['myReaction']?.toString();
    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Center(
            heightFactor: 1,
            child: Material(
              color: Theme.of(ctx).colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(24),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 3,
                  runSpacing: 4,
                  children: [
                    for (final item in ['👍', '❤️', '😂', '😮', '😢', '😡'])
                      Semantics(
                        selected: item == current,
                        child: TextButton(
                          key: ValueKey('post-detail-reaction-$item'),
                          onPressed: () => Navigator.pop(ctx, item),
                          style: TextButton.styleFrom(
                            minimumSize: const Size.square(44),
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: const CircleBorder(),
                            backgroundColor: item == current
                                ? Theme.of(ctx).colorScheme.primaryContainer
                                : null,
                          ),
                          child: Text(
                            item,
                            style: TextStyle(
                              fontSize: item == current ? 26 : 22,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (mounted && selected != null) await _like(emoji: selected);
  }

  Widget _actions() {
    final reaction = post['myReaction']?.toString() ?? '';
    final liked = post['liked'] == true || reaction.isNotEmpty;
    final saved = post['saved'] == true;
    Widget action(
      String key,
      String label,
      IconData icon,
      int count,
      VoidCallback? tap, {
      Color? color,
      VoidCallback? longPress,
      bool selected = false,
    }) => Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        enabled: tap != null,
        child: InkWell(
          key: ValueKey(key),
          onTap: tap,
          onLongPress: longPress,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: SocoTokens.space2,
              vertical: SocoTokens.space3,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(
                  icon,
                  color: color ?? context.sovo.text2,
                  selected: selected,
                ),
                if (count > 0) ...[
                  const SizedBox(width: 5),
                  Text(
                    '$count',
                    style: TextStyle(
                      fontSize: SocoTokens.body,
                      color: context.sovo.text2,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (post['repostKind'] == 'quick') {
      return Align(
        alignment: Alignment.centerLeft,
        child: action(
          'post-detail-share',
          tr(context, 'feed.repost'),
          LucideIcons.repeat2,
          (post['repostCount'] as num?)?.toInt() ?? 0,
          () => widget.onShare(post),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
      color: context.sovo.bg,
      child: Wrap(
        spacing: 4,
        children: [
          action(
            'post-detail-like',
            tr(context, liked ? 'feed.unlike' : 'feed.like'),
            LucideIcons.heart,
            (post['likes'] as num?)?.toInt() ?? 0,
            liking
                ? null
                : () => _like(
                    emoji: reaction.isNotEmpty
                        ? reaction
                        : (liked ? '👍' : '❤️'),
                  ),
            color: liked ? SocoTokens.reactionLike : context.sovo.text2,
            longPress: liking ? null : _chooseReaction,
            selected: liked,
          ),
          action(
            'post-detail-focus-comment',
            tr(context, 'feed.comment'),
            LucideIcons.messageCircle,
            (post['commentCount'] as num?)?.toInt() ??
                objects(post['comments']).length,
            () {
              if (submitting) return;
              _returnToPost();
              commentFocus.requestFocus();
            },
          ),
          action(
            'post-detail-repost',
            tr(context, 'feed.repost'),
            LucideIcons.repeat2,
            (post['repostCount'] as num?)?.toInt() ?? 0,
            () => widget.onShare(post),
          ),
          action(
            'post-detail-share',
            tr(context, 'feed.share'),
            LucideIcons.send,
            0,
            () => widget.onPostAction(post, 'share'),
          ),
          action(
            'post-detail-save',
            tr(context, saved ? 'feed.unsavePost' : 'feed.savePost'),
            LucideIcons.bookmark,
            0,
            saving ? null : _save,
            selected: saved,
          ),
        ],
      ),
    );
  }

  /// Sort button sized to the selected label, like the web dropdown.
  Widget _sortMenu(String key) {
    const labels = {
      'newest': 'feed.newest',
      'oldest': 'feed.oldest',
      'engagement': 'feed.engagement',
    };
    return PopupMenuButton<String>(
      key: ValueKey(key),
      initialValue: commentSort,
      onSelected: (value) => _rebuild(() => commentSort = value),
      itemBuilder: (_) => [
        for (final entry in labels.entries)
          PopupMenuItem(
            value: entry.key,
            child: Text(tr(context, entry.value)),
          ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: SocoTokens.touch),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            const AppIcon(LucideIcons.arrowDownUp),
            Flexible(
              child: Text(
                tr(context, labels[commentSort]!),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: SocoTokens.body,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const AppIcon(LucideIcons.chevronDown, size: SocoTokens.iconSm),
          ],
        ),
      ),
    );
  }

  Widget _commentDetail(
    Json focused,
    List<Json> comments,
    Map<Object?, Json> byId,
    Map<Object?, int> replyCounts,
  ) {
    final ancestors = <Json>[];
    final seen = <Object?>{focused['id']};
    var parent = byId[focused['parentId']];
    while (parent != null && seen.add(parent['id'])) {
      ancestors.add(parent);
      parent = byId[parent['parentId']];
    }

    final children = <Object?, List<Json>>{};
    for (final comment in comments) {
      (children[comment['parentId']] ??= []).add(comment);
    }
    List<Json> ordered(Object? id) {
      return [...(children[id] ?? const <Json>[])]..sort((a, b) {
        if (commentSort == 'engagement') {
          final difference =
              ((b['likes'] as num?) ?? 0).toInt() -
              ((a['likes'] as num?) ?? 0).toInt();
          if (difference != 0) return difference;
        }
        final order = (a['id'] as num).compareTo(b['id'] as num);
        return newestFirst ? -order : order;
      });
    }

    final direct = ordered(
      focused['id'],
    ).where((comment) => !seen.contains(comment['id'])).toList();
    final hasReplies = direct.isNotEmpty;
    final initialLiked = focused['liked'] == true;
    final liked = _pendingCommentLikes[focused['id']] ?? initialLiked;
    final commentLikes =
        ((focused['likes'] as num?)?.toInt() ?? 0) +
        (liked ? 1 : 0) -
        (initialLiked ? 1 : 0);
    List<Json> branch(Json root) {
      final visited = <Object?>{...seen, root['id']};
      final result = <Json>[root];
      final queue = ordered(root['id']);
      while (queue.isNotEmpty) {
        final next = queue.removeAt(0);
        if (!visited.add(next['id'])) continue;
        result.add(next);
        queue.insertAll(0, ordered(next['id']));
      }
      return result;
    }

    return Column(
      key: const ValueKey('comment-detail-page'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final comment in ancestors.reversed)
          _commentTile(
            comment,
            replyCount: replyCounts[comment['id']] ?? 0,
            parent: byId[comment['parentId']],
            connectToReplies: true,
          ),
        _commentTile(
          focused,
          replyCount: replyCounts[focused['id']] ?? 0,
          parent: byId[focused['parentId']],
        ),
        if (hasReplies || commentLikes > 0) ...[
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space4),
            child: OverflowBar(
              alignment: hasReplies
                  ? MainAxisAlignment.spaceBetween
                  : MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              children: [
                if (hasReplies) _sortMenu('comment-detail-sort'),
                if (commentLikes > 0)
                  TextButton(
                    key: const ValueKey('comment-detail-reactions'),
                    onPressed: () => showReactionParticipants(
                      context,
                      api: widget.api,
                      id: (focused['id'] as num).toInt(),
                      isPost: true,
                      commentPostId: postId,
                      reactions: [
                        {'emoji': '❤️', 'count': commentLikes},
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          tr(context, 'feed.viewActivity'),
                          style: TextStyle(
                            fontSize: SocoTokens.caption,
                            color: context.sovo.text2,
                          ),
                        ),
                        AppIcon(
                          LucideIcons.chevronRight,
                          size: SocoTokens.iconSm,
                          color: context.sovo.text2,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (hasReplies) const Divider(height: 1),
          for (final root in direct) _commentGroup(branch(root), byId, replyCounts),
        ],
      ],
    );
  }

  Widget _composerTool(
    IconData icon,
    String label,
    VoidCallback? onTap, {
    Key? key,
    bool send = false,
  }) {
    return IconButton(
      key: key,
      tooltip: label,
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: Colors.transparent,
        foregroundColor: send ? context.sovo.accent : context.sovo.text2,
        disabledForegroundColor:
            (send ? context.sovo.accent : context.sovo.text2).withValues(
              alpha: .4,
            ),
        minimumSize: const Size(44, 44),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
      ),
      icon: AppIcon(icon, size: 18),
    );
  }

  Widget _thread() {
    final comments = objects(post['comments']);
    final (:byId, :replyCounts) = indexFeedCommentRelationships(comments);
    if (_focusedCommentId != null) {
      final focused = byId[_focusedCommentId];
      return focused == null
          ? Padding(
              padding: const EdgeInsets.all(SocoTokens.space4),
              child: Text(tr(context, 'feed.noComments')),
            )
          : _commentDetail(focused, comments, byId, replyCounts);
    }
    final threads = _commentThreads(comments);
    final hasComments = threads.isNotEmpty;
    final hasLikes = ((post['likes'] as num?)?.toInt() ?? 0) > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasComments || hasLikes)
          Container(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: Theme.of(context).dividerColor),
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            width: double.infinity,
            child: Wrap(
              alignment: hasComments
                  ? WrapAlignment.spaceBetween
                  : WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                if (hasComments) _sortMenu('post-comment-sort'),
                if (hasLikes)
                  TextButton(
                    key: const ValueKey('post-detail-reactions'),
                    onPressed: _showActivity,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          tr(context, 'feed.viewActivity'),
                          style: TextStyle(
                            fontSize: SocoTokens.caption,
                            color: context.sovo.text2,
                          ),
                        ),
                        AppIcon(
                          LucideIcons.chevronRight,
                          size: SocoTokens.iconSm,
                          color: context.sovo.text2,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),

        if (!hasComments)
          Padding(
            padding: const EdgeInsets.all(SocoTokens.space4),
            child: Text(
              tr(context, 'feed.noComments'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        for (final thread in threads) _commentGroup(thread, byId, replyCounts),
      ],
    );
  }
}
