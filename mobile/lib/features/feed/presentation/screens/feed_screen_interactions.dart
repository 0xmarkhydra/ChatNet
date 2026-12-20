part of '../../../../feed_screen.dart';

/// Reactions, sharing and navigation from a post to its author, topic or detail.
mixin _FeedPostInteractions on _FeedScreenBase {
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

    setState(() => _pendingReactions.add(id));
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
        throw const ApiError('Không cập nhật được cảm xúc.');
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

  @override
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

  void _openDiscovery([String? topic]) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FeedDiscoveryPage(
          api: widget.api,
          topic: topic,
          onOpenPost: (id) => _openOriginalPost({'id': id}),
        ),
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
        onOpenTopic: _openDiscovery,
        onOpenPlacePost: (id) => _openOriginalPost({'id': id}),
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
}
