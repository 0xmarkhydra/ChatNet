part of '../../../../feed_post_detail.dart';

/// Comment threads and comment tiles.
extension _PostDetailComments on _FeedPostDetailState {
  Future<void> _commentAction(Json comment, String action) async {
    if (action == 'translate') {
      await _toggleCommentTranslation(comment);
      return;
    }
    final updated = await widget.onCommentAction(post, comment, action);
    if (!mounted || updated == null) return;
    _update(updated);
  }

  List<List<Json>> _commentThreads(List<Json> comments) {
    int id(Json comment) => (comment['id'] as num?)?.toInt() ?? 0;

    final threads = <int, List<Json>>{};
    final rootsById = <int, int>{};
    final ordered = [...comments]..sort((a, b) => id(a).compareTo(id(b)));
    for (final comment in ordered) {
      final commentId = id(comment);
      final parentId = (comment['parentId'] as num?)?.toInt();
      final rootId = rootsById[parentId] ?? commentId;
      rootsById[commentId] = rootId;
      (threads[rootId] ??= []).add(comment);
    }
    return threads.values.toList()..sort((left, right) {
      final a = left.first;
      final b = right.first;
      if (commentSort == 'engagement') {
        int score(List<Json> thread) =>
            ((thread.first['likes'] as num?)?.toInt() ?? 0) +
            ((thread.first['threadReplyCount'] as num?)?.toInt() ??
                thread.length - 1);
        final difference = score(right) - score(left);
        if (difference != 0) return difference;
      }
      final aDate = DateTime.tryParse(a['createdAt']?.toString() ?? '');
      final bDate = DateTime.tryParse(b['createdAt']?.toString() ?? '');
      final byDate = aDate != null && bDate != null
          ? aDate.compareTo(bDate)
          : 0;
      final order = byDate == 0 ? id(a).compareTo(id(b)) : byDate;
      return newestFirst ? -order : order;
    });
  }

  Widget _commentTile(
    Json comment, {
    required int replyCount,
    bool reply = false,
    bool connectToReplies = false,
    bool hasNextReply = false,
    bool connectToPreview = false,
    Json? parent,
  }) {
    final username = comment['author']?.toString() ?? '';
    final display = _authorName(comment);
    final mine = username == widget.api.user['username'];
    final initialLiked = comment['liked'] == true;
    final pendingLike = _pendingCommentLikes[comment['id']];
    final liked = pendingLike ?? initialLiked;
    final count =
        ((comment['likes'] as num?)?.toInt() ?? (initialLiked ? 1 : 0)) +
        (liked ? 1 : 0) -
        (initialLiked ? 1 : 0);
    final content = comment['content']?.toString() ?? '';
    final translation = _commentTranslations[comment['id']];
    final translated = translation?.source == content
        ? translation?.value
        : null;
    final parentAuthor = parent?['author']?.toString() ?? '';
    final mention = '@$parentAuthor';
    final hasMention =
        parentAuthor.isNotEmpty &&
        (content == mention || content.startsWith('$mention '));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final connectorColor = theme.dividerColor;
    final muted = context.sovo.text2;
    final accent = context.sovo.accent;
    final reaction = dark ? scheme.error : SocoTokens.reactionLike;
    return Stack(
      key: ValueKey('post-comment-${comment['id']}'),
      children: [
        if (connectToReplies && !reply)
          Positioned(
            left: _rootRailLeft,
            top: SocoTokens.space3 + _rootAvatarSize + 6,
            bottom: 0,
            width: 2,
            child: ColoredBox(color: connectorColor),
          ),
        if (reply) ...[
          if (hasNextReply)
            Positioned(
              left: _rootRailLeft,
              top: 0,
              bottom: 0,
              width: 2,
              child: ColoredBox(color: connectorColor),
            ),
          Positioned(
            left: _rootRailLeft,
            top: 0,
            width: _replyInset - _rootRailLeft - 6,
            height: SocoTokens.space3 + _replyAvatarSize / 2 + 1,
            child: CustomPaint(
              painter: _CommentConnectorPainter(connectorColor),
            ),
          ),
        ],
        if (connectToPreview)
          Positioned(
            left: _replyAvatarCenter - 1,
            top: SocoTokens.space3 + _replyAvatarSize + SocoTokens.space1,
            bottom: 0,
            width: 2,
            child: ColoredBox(color: connectorColor),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            reply ? _replyInset : _commentInset,
            12,
            16,
            12,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: () => _visit(username),
                child: SizedBox.square(
                  dimension: SocoTokens.touch,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: UserAvatar(
                      name: display,
                      username: username,
                      size: reply ? _replyAvatarSize : _rootAvatarSize,
                      circular: true,
                      showShadow: false,
                      fetchProfileImage: !widget.api.isDemo,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: SocoTokens.space1),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.start,
                            spacing: 8,
                            children: [
                              InkWell(
                                onTap: () => _visit(username),
                                child: Text(
                                  display,
                                  style: TextStyle(
                                    fontSize: SocoTokens.body,
                                    fontWeight: FontWeight.w600,
                                    height: 1.3,
                                  ),
                                ),
                              ),
                              Text(
                                _relative(comment['createdAt']),
                                style: TextStyle(
                                  fontSize: SocoTokens.caption,
                                  color: muted,
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        PopupMenuButton<String>(
                          key: ValueKey('post-comment-menu-${comment['id']}'),
                          tooltip: tr(context, 'feed.commentOptions'),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 150),
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            foregroundColor: muted,
                            minimumSize: const Size.square(SocoTokens.touch),
                            maximumSize: const Size.square(SocoTokens.touch),
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            visualDensity: VisualDensity.standard,
                          ),
                          icon: const AppIcon(
                            LucideIcons.ellipsis,
                            size: SocoTokens.iconSm,
                          ),
                          onSelected: (value) => _commentAction(comment, value),
                          itemBuilder: (_) => [
                            if (content.trim().isNotEmpty)
                              PopupMenuItem(
                                value: 'translate',
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const AppIcon(
                                      LucideIcons.languages,
                                      size: SocoTokens.iconMd,
                                    ),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        tr(
                                          context,
                                          translated != null
                                              ? 'feed.commentOriginal'
                                              : 'feed.translateComment',
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (mine) ...[
                              PopupMenuItem(
                                value: 'edit',
                                child: Text(tr(context, 'feed.editComment')),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text(tr(context, 'feed.deleteComment')),
                              ),
                            ] else
                              PopupMenuItem(
                                value: 'report',
                                child: Text(tr(context, 'feed.reportComment')),
                              ),
                          ],
                        ),
                      ],
                    ),
                    if (content.isNotEmpty)
                      Text.rich(
                        TextSpan(
                          children: [
                            if (hasMention)
                              TextSpan(
                                text: _authorName(parent!),
                                style: TextStyle(
                                  color: accent,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            TextSpan(
                              text: hasMention
                                  ? content.substring(mention.length)
                                  : content,
                            ),
                          ],
                        ),
                        style: const TextStyle(
                          fontSize: SocoTokens.body,
                          height: 1.4,
                        ),
                      ),
                    if (_commentTranslating.contains((comment['id'], content)))
                      const SocoCommentTranslationSkeleton(),
                    if (translated != null)
                      Container(
                        key: ValueKey(
                          'post-comment-translation-${comment['id']}',
                        ),
                        margin: const EdgeInsets.only(top: 6),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: dark
                              ? context.sovo.primarySoft.withAlpha(0x40)
                              : SocoTokens.accentSoft,
                          borderRadius: const BorderRadius.horizontal(
                            right: Radius.circular(10),
                          ),
                          border: Border(
                            left: BorderSide(color: accent, width: 3),
                          ),
                        ),
                        child: Text(
                          translated,
                          style: TextStyle(
                            fontSize: SocoTokens.body,
                            height: 1.4,
                          ),
                        ),
                      ),
                    if (objects(comment['attachments']).isNotEmpty) ...[
                      const SizedBox(height: 8),
                      FeedPostMedia(items: objects(comment['attachments'])),
                    ],
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        InkWell(
                          key: ValueKey('post-comment-like-${comment['id']}'),
                          onTap: pendingLike == null
                              ? () => _toggleCommentLike(comment)
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                AppIcon(
                                  LucideIcons.heart,
                                  selected: liked,
                                  color: liked ? reaction : muted,
                                ),
                                if (count > 0) ...[
                                  const SizedBox(width: 4),
                                  Text(
                                    '$count',
                                    style: TextStyle(
                                      color: muted,
                                      fontSize: SocoTokens.caption,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 20),
                        Tooltip(
                          message: tr(context, 'feed.reply'),
                          child: InkWell(
                            key: ValueKey(
                              'post-comment-reply-${comment['id']}',
                            ),
                            onTap: submitting
                                ? null
                                : () => _openCommentThread(comment),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  AppIcon(
                                    LucideIcons.messageCircle,
                                    color: muted,
                                  ),
                                  if (replyCount > 0) ...[
                                    const SizedBox(width: 4),
                                    Text(
                                      '$replyCount',
                                      style: TextStyle(
                                        fontSize: SocoTokens.caption,
                                        color: muted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _commentGroup(
    List<Json> thread,
    Map<Object?, Json> byId,
    Map<Object?, int> replyCounts,
  ) {
    final root = thread.first;
    final replies = thread.skip(1).toList();
    final rootId = root['id'];
    final expanded = _expandedThreads.contains(rootId);
    final visible = expanded ? replies : replies.take(1).toList();
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _commentTile(
          root,
          replyCount: replyCounts[root['id']] ?? 0,
          parent: byId[root['parentId']],
          connectToReplies: visible.isNotEmpty,
        ),
        for (var index = 0; index < visible.length; index++)
          _commentTile(
            visible[index],
            replyCount: replyCounts[visible[index]['id']] ?? 0,
            parent: byId[visible[index]['parentId']],
            reply: true,
            hasNextReply: index < visible.length - 1,
            connectToPreview: !expanded && replies.length > 1,
          ),
        if (replies.length > 1)
          _replyToggle(rootId, expanded ? null : replies[1]),
      ],
    );
    return Container(
      key: ValueKey('post-comment-group-$rootId'),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: MediaQuery.disableAnimationsOf(context)
          ? content
          : AnimatedSize(
              duration: SocoTokens.motionNormal,
              alignment: Alignment.topCenter,
              curve: Curves.easeOut,
              child: content,
            ),
    );
  }

  Widget _replyToggle(Object? rootId, Json? preview) {
    final expanded = preview == null;
    final colors = Theme.of(context).colorScheme;
    return Stack(
      children: [
        if (preview != null)
          Positioned(
            left: _replyAvatarCenter - 1,
            top: 0,
            height: (SocoTokens.touch - _replyPreviewSize) / 2,
            width: 2,
            child: ColoredBox(color: Theme.of(context).dividerColor),
          ),
        Padding(
          padding: const EdgeInsets.only(
            left: _replyAvatarCenter - _replyPreviewSize / 2,
            right: SocoTokens.space4,
          ),
          child: Semantics(
            expanded: expanded,
            child: TextButton(
              key: ValueKey('post-comment-replies-$rootId'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(SocoTokens.touch, SocoTokens.touch),
                foregroundColor: context.sovo.text2,
                textStyle: const TextStyle(
                  fontFamily: kSovoFontFamily,
                  fontSize: SocoTokens.label,
                  fontWeight: FontWeight.w400,
                ),
              ),
              onPressed: () => _rebuild(() {
                if (!_expandedThreads.remove(rootId)) {
                  _expandedThreads.add(rootId);
                }
              }),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ExcludeSemantics(
                    child: SizedBox(
                      width: 34,
                      child: preview == null
                          ? const AppIcon(
                              LucideIcons.chevronUp,
                              size: SocoTokens.iconSm,
                            )
                          : Stack(
                              key: ValueKey(
                                'post-comment-reply-preview-$rootId',
                              ),
                              alignment: Alignment.centerLeft,
                              children: [
                                UserAvatar(
                                  name: _authorName(preview),
                                  username: preview['author']?.toString(),
                                  size: _replyPreviewSize,
                                  circular: true,
                                  showShadow: false,
                                  fetchProfileImage: !widget.api.isDemo,
                                ),
                                Positioned(
                                  right: 0,
                                  child: Container(
                                    width: _replyPreviewSize,
                                    height: _replyPreviewSize,
                                    decoration: BoxDecoration(
                                      color: colors.onSurface,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: colors.surface),
                                    ),
                                    alignment: Alignment.center,
                                    child: AppIcon(
                                      LucideIcons.arrowDown,
                                      size: SocoTokens.caption,
                                      color: colors.surface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                  const SizedBox(width: SocoTokens.space2),
                  Flexible(
                    child: Text(
                      tr(
                        context,
                        expanded ? 'feed.hideReplies' : 'feed.showMoreReplies',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
