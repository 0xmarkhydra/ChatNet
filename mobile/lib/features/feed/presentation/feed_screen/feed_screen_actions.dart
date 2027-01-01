part of '../../../../feed_screen.dart';

/// Posting, stories, reactions, comments and post navigation.
extension _FeedActions on _FeedScreenState {
  ({Api api, bool Function() isCurrent}) _captureFeedVisit() {
    final api = widget.api;
    final epoch = api.generation;
    final scope = api.chatStateStorageKey;
    bool isCurrent() =>
        mounted &&
        identical(widget.api, api) &&
        api.generation == epoch &&
        api.chatStateStorageKey == scope;
    return (api: api, isCurrent: isCurrent);
  }

  void _applyUpdatedPost(Json updated) {
    if (!mounted) return;
    final id = updated['id'];
    _rebuild(() {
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
    if (!mounted || uploading || posting) return null;
    final (:api, :isCurrent) = _captureFeedVisit();
    _rebuild(() => uploading = true);
    try {
      final picked = selectedFile != null
          ? <PlatformFile>[selectedFile]
          : multiple
          ? await FilePicker.pickFiles(type: FileType.media)
          : <PlatformFile>[];
      if (!multiple && selectedFile == null) {
        final file = await FilePicker.pickFile(type: FileType.media);
        if (file != null) picked.add(file);
      }
      if (picked.isEmpty || !isCurrent()) return null;
      Json? first;
      for (final file in picked.take(scope == 'feed' ? 12 : 1)) {
        if (!isCurrent()) return null;
        final bytes = await file.readAsBytes();
        if (!isCurrent()) return null;
        final uploaded = await api.upload(
          scope,
          file.name,
          lookupMimeType(file.name, headerBytes: bytes) ??
              'application/octet-stream',
          bytes,
        );
        if (!isCurrent()) return null;
        first ??= uploaded;
        if (scope == 'feed') attachments.add(uploaded);
      }
      if (isCurrent()) _rebuild(() {});
      return first;
    } catch (value) {
      if (isCurrent()) _show(value.toString());
      return null;
    } finally {
      if (mounted) _rebuild(() => uploading = false);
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
    if (posting || uploading || (content.isEmpty && attachments.isEmpty)) {
      return false;
    }
    if (content.runes.length > 5000) {
      _show(tr(context, 'feedx.tooLong'));
      return false;
    }
    final topics = postTopic == null ? null : List<String>.of(postTopic!);
    if (topics != null &&
        (topics.isEmpty ||
            topics.length > 5 ||
            topics.any(
              (name) => name.trim().isEmpty || name.runes.length > 80,
            ))) {
      _show(tr(context, 'feedx.topicNeeded'));
      return false;
    }
    final visibility = topics == null ? postVisibility : 'public';
    final payloadAttachments = List<Json>.of(attachments);
    final background = postBackground;
    _rebuild(() => posting = true);
    try {
      final location = visibility == 'public'
          ? await capturePublicPostLocation()
          : null;
      if (!mounted) return false;
      final post = object(
        await widget.api.request('POST', '/api/posts', {
          'content': content,
          'attachments': payloadAttachments,
          'visibility': visibility,
          'background': background,
          'topics': ?topics,
          'publishLocation': ?location,
        }),
      );
      if (!mounted) return false;
      _rebuild(() {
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
    } on PublicPostLocationPermissionDenied {
      rethrow;
    } catch (value) {
      _show(value.toString());
      return false;
    } finally {
      if (mounted) _rebuild(() => posting = false);
    }
  }

  Future<bool> _publishMediaStory(PlatformFile file) async {
    if (!mounted) return false;
    final (:api, :isCurrent) = _captureFeedVisit();
    final failedText = tr(context, 'feedx.storyFailed');
    final media = await _pickAndUpload('story', selectedFile: file);
    if (!isCurrent() || media == null) return false;
    try {
      final story = object(
        await api.request('POST', '/api/stories', {'attachment': media}),
      );
      if (!isCurrent()) return false;
      _rebuild(() => stories = [story, ...stories]);
      ref.invalidate(storiesProvider);
      return true;
    } catch (_) {
      if (isCurrent()) _show(failedText);
      return false;
    }
  }

  Future<bool> _publishTextStory(String text, String background) async {
    if (!mounted) return false;
    final (:api, :isCurrent) = _captureFeedVisit();
    final failedText = tr(context, 'feedx.storyFailed');
    try {
      final story = object(
        await api.request('POST', '/api/stories', {
          'text': text.trim(),
          'background': background,
        }),
      );
      if (!isCurrent()) return false;
      _rebuild(() => stories = [story, ...stories]);
      ref.invalidate(storiesProvider);
      return true;
    } catch (_) {
      if (isCurrent()) _show(failedText);
      return false;
    }
  }

  Future<void> _createStory() async {
    if (!mounted) return;
    final visit = _captureFeedVisit();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => FeedStoryCreateSheet(
          onCreateMedia: (file) async {
            if (!visit.isCurrent()) return false;
            return _publishMediaStory(file);
          },
          onCreateText: (text, background) async {
            if (!visit.isCurrent()) return false;
            return _publishTextStory(text, background);
          },
        ),
      ),
    );
  }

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

    bool on(Json fields) =>
        fields['liked'] == true ||
        (fields['myReaction'] ?? '').toString().isNotEmpty;
    final turningOn = !on(current) && on({...current, ...optimistic});
    _rebuild(() {
      _pendingReactions.add(id);
      _likeBursts.removeWhere(
        (_, start) => DateTime.now().difference(start) > SovoBurst.duration,
      );
      if (turningOn) _likeBursts[id] = DateTime.now();
    });
    if (turningOn) unawaited(HapticFeedback.lightImpact());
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
        throw ApiError(tr(context, 'feedx.reactionFailed'));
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
      if (isCurrent()) _rebuild(() => _pendingReactions.remove(id));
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
        onReact: (emoji) => _like(_latestReactionPost(post), emoji: emoji),
        onToggleSave: () => _postAction(_latestReactionPost(post), 'save'),
      ),
    );
  }

  Future<void> _openOriginalPost(Json original) async {
    final id = (original['id'] as num?)?.toInt();
    if (!mounted || id == null) return;
    final (:api, :isCurrent) = _captureFeedVisit();
    final failedText = tr(context, 'feedx.originalGone');
    try {
      final post = object(await api.request('GET', '/api/posts/$id'));
      if (isCurrent()) await _openPostDetail(post);
    } catch (_) {
      if (isCurrent()) _show(failedText);
    }
  }

  Future<void> _openPostDetail(Json post) async {
    if (!mounted) return;
    final (:api, :isCurrent) = _captureFeedVisit();
    final profileName = await showDialog<String>(
      context: context,
      useSafeArea: false,
      barrierDismissible: true,
      builder: (_) => FeedPostDetail(
        key: ValueKey('post-detail-${post['id']}'),
        api: api,
        initialPost: post,
        onUpdate: (updated) {
          if (isCurrent()) _applyUpdatedPost(updated);
        },
        onReaction: (emoji, onPatch) async {
          if (!isCurrent()) return;
          await _like(_latestReactionPost(post), emoji: emoji, onPatch: onPatch);
        },
        onShare: (detail) async {
          if (isCurrent()) await _sharePost(detail);
        },
        onPostAction: (detail, action) async {
          if (!isCurrent()) return;
          if (action == 'options') {
            await _showPostOptions(detail);
          } else {
            await _postAction(detail, action);
          }
        },
        onCommentAction: (detail, comment, action) async {
          if (!isCurrent()) return null;
          return _manageComment(detail, comment, action);
        },
      ),
    );
    if (!isCurrent() || profileName == null || profileName.isEmpty) return;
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
    const tilts = [-3.0, 2.0, -2.0, 3.0];
    return Align(
      alignment: Alignment.topCenter,
      heightFactor: 1,
      child: SizedBox(
        height: StoryPostcard.height + 10,
        child: ListView(
          key: const PageStorageKey('feed-story-tray'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
          children: [
            StoryPostcard(
              key: const ValueKey('story-create-card'),
              label: tr(context, 'feed.createStory'),
              onTap: uploading ? null : _createStory,
              create: true,
              busy: uploading,
              author: user['username']?.toString() ?? '',
              displayName: user['displayName']?.toString() ?? '',
            ),
            for (final (index, group) in groups.indexed)
              StoryPostcard(
                key: ValueKey('story-group-${group.first['author']}'),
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
                tilt: tilts[index % tilts.length],
                fetchProfileImage: !widget.api.isDemo,
                unseen: group.any((story) => !seen.contains(story['id'])),
                onTap: () => _showStory(
                  group.firstWhere(
                    (story) => !seen.contains(story['id']),
                    orElse: () => group.first,
                  ),
                ),
                media: _storyPhoto(group.last),
                text: group.last['text']?.toString() ?? '',
                colors:
                    storyBackgrounds[group.last['background']] ??
                    storyBackgrounds['indigo']!,
              ),
          ],
        ),
      ),
    );
  }

  Widget? _storyPhoto(Json story) {
    final media = story['attachment'];
    if (media is! Map || media['kind'] != 'image') return null;
    return FeedAttachmentImage(
      attachment: object(media),
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) =>
          const ColoredBox(color: SovoHues.postcardIndigo),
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
            title: Text(tr(context, 'feedx.storyDelete')),
            content: Text(tr(context, 'feedx.storyDeleteBody')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr(context, 'common.cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr(context, 'ui.delete')),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    try {
      await widget.api.request('DELETE', '/api/stories/${story['id']}');
      if (mounted) {
        _rebuild(
          () => stories.removeWhere((item) => item['id'] == story['id']),
        );
        ref.invalidate(storiesProvider);
      }
    } catch (value) {
      _show(value.toString());
    }
  }

  Future<Json?> _manageComment(Json post, Json comment, String action) async {
    final (:api, :isCurrent) = _captureFeedVisit();
    if (!isCurrent()) return null;
    final postId = (post['id'] as num).toInt();
    final commentId = (comment['id'] as num).toInt();
    if (action == 'report') {
      await _reportFeedTarget(
        targetType: 'comment',
        targetId: commentId,
        title: tr(context, 'feed.reportComment'),
      );
      return null;
    }
    if (action == 'delete') {
      final confirmed =
          await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(tr(context, 'feedx.commentDelete')),
              content: Text(tr(context, 'feedx.commentDeleteBody')),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(tr(context, 'common.cancel')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(tr(context, 'ui.delete')),
                ),
              ],
            ),
          ) ??
          false;
      if (!confirmed || !isCurrent()) return null;
      try {
        final updated = object(
          await api.request(
            'DELETE',
            '/api/posts/$postId/comments/$commentId',
          ),
        );
        return isCurrent() ? updated : null;
      } catch (err) {
        if (isCurrent()) _show(err.toString());
        return null;
      }
    }
    if (action == 'edit') {
      var draftText = comment['content']?.toString() ?? '';
      final content = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr(context, 'feedx.commentEdit')),
          content: TextFormField(
            initialValue: draftText,
            onChanged: (value) => draftText = value,
            minLines: 2,
            maxLines: 5,
            maxLength: 1000,
            decoration: InputDecoration(
              hintText: tr(context, 'feedx.commentHint'),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr(context, 'common.cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, draftText.trim()),
              child: Text(tr(context, 'places.save')),
            ),
          ],
        ),
      );
      if (content == null || content.isEmpty || !isCurrent()) return null;
      try {
        final updated = object(
          await api.request(
            'PATCH',
            '/api/posts/$postId/comments/$commentId',
            {'content': content},
          ),
        );
        return isCurrent() ? updated : null;
      } catch (err) {
        if (isCurrent()) _show(err.toString());
        return null;
      }
    }
    return null;
  }
}
