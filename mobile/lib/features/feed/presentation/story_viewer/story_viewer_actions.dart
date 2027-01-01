part of '../../../../feed_story_viewer.dart';

/// Reactions, replies, sharing, story content and the header.
extension _StoryActions on _FeedStoryViewerState {
  Future<void> _act(Future<void> Function() work) async {
    if (!_currentVisit || busy || sendingReply || closing) return;
    _rebuild(() {
      busy = true;
      error = '';
    });
    _playback();
    try {
      await work();
    } catch (_) {
      if (_currentVisit) _rebuild(() => error = tr(context, 'storyx.failed'));
    } finally {
      if (_currentVisit) {
        _rebuild(() => busy = false);
        _playback();
      }
    }
  }

  Future<void> _react(String selected) async {
    if (!_currentVisit || closing) return;
    final storyId = id;
    if (!_reactionPending.add(storyId)) return;
    reactionRevision++;
    final previous = emoji;
    final next = selected == previous ? '' : selected;
    _rebuild(() {
      emoji = next;
      _reactions[storyId] = next;
      floatingReaction = next.isEmpty ? null : next;
      if (next.isNotEmpty) {
        reactionOrigin = reactionItems.indexOf(selected);
        reactionAnimationId++;
      }
    });
    reactionTimer?.cancel();
    if (next.isNotEmpty) {
      reactionTimer = Timer(const Duration(milliseconds: 1350), () {
        if (_currentVisit) _rebuild(() => floatingReaction = null);
      });
    }
    try {
      await _viewerApi.request(
        next.isEmpty ? 'DELETE' : 'PUT',
        '/api/stories/$storyId/like',
        next.isEmpty ? null : {'emoji': next},
      );
    } catch (_) {
      if (!_currentVisit) return;
      _reactions[storyId] = previous;
      if (_currentVisit && id == storyId) {
        _rebuild(() {
          emoji = previous;
          floatingReaction = null;
          error = tr(context, 'storyx.reactionFailed');
        });
      }
    } finally {
      _reactionPending.remove(storyId);
      if (_currentVisit && id == storyId) _rebuild(() {});
    }
  }

  Future<void> _sendReply() async {
    final message = reply.text.trim();
    if (!_currentVisit ||
        message.isEmpty ||
        own ||
        sendingReply ||
        busy ||
        closing ||
        !_replyState.current) {
      return;
    }
    if (_discardAcceptedDraft()) return;
    final storyId = id;
    final author = story['author'];
    if (author is! String || author.trim().isEmpty) {
      _rebuild(() => error = tr(context, 'storyx.noRecipient'));
      return;
    }
    final createdAt = story['createdAt'];
    final expiry = DateTime.tryParse(story['expiresAt']?.toString() ?? '');
    final structured = const bool.fromEnvironment('STORY_REPLY_REFERENCE');
    final text = structured
        ? message
        : '↪️ Trả lời Story (${displayDateTime(context, createdAt)})\n$message';
    if (expiry == null || !expiry.isAfter(widget.replyNow())) {
      _rebuild(() => replyNotice = _StoryReplyNotice.unavailable);
      return;
    }
    if (utf8.encode(text).length > 4000) {
      _rebuild(() => replyNotice = _StoryReplyNotice.tooLong);
      return;
    }
    if (!_replyState.storyReplyInFlight.add(storyId)) return;
    final clientId = replyClientId ??= ChatLocalState.clientId();
    _saveDraft();
    noticeTimer?.cancel();
    _rebuild(() {
      sendingReply = true;
      replyFailed = false;
      replyNotice = _StoryReplyNotice.sending;
    });
    replyFocus.unfocus();
    _playback();
    try {
      final state = _replyState;
      final roomId = await state.resolveStoryReplyRoom(author);
      if (!_currentVisit || closing || id != storyId || !state.current) return;
      if (!expiry.isAfter(widget.replyNow())) {
        _rebuild(() => replyNotice = _StoryReplyNotice.unavailable);
        return;
      }
      await state.enqueue({
        'clientId': clientId,
        'roomId': roomId,
        'channelId': 0,
        'storyReply': true,
        'body': {
          'text': text,
          'clientId': clientId,
          if (structured) 'replyToStoryId': storyId,
        },
      });
      unawaited(
        state
            .drain(
              foreground: () =>
                  WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed,
            )
            .catchError((Object _) {}),
      );
      if (_replyState.current && _replyDrafts[storyId]?.clientId == clientId) {
        _replyDrafts.remove(storyId);
        _replyState.changes.add(null);
      }
      if (!_currentVisit || id != storyId || !_replyState.current) return;
      _rebuild(() {
        reply.clear();
        replyClientId = null;
        replyNotice = _StoryReplyNotice.queued;
      });
      replyFocus.unfocus();
      noticeTimer = Timer(const Duration(seconds: 2), () {
        if (_currentVisit && id == storyId) _rebuild(() => replyNotice = null);
      });
    } catch (_) {
      if (_currentVisit && id == storyId && _replyState.current) {
        final expired = !expiry.isAfter(widget.replyNow());
        _rebuild(() {
          replyFailed = !expired;
          replyNotice = expired
              ? _StoryReplyNotice.unavailable
              : _StoryReplyNotice.retry;
        });
        _saveDraft();
      }
    } finally {
      _replyState.storyReplyInFlight.remove(storyId);
      if (mounted && id == storyId) {
        _rebuild(() {
          sendingReply = false;
          if (!_currentVisit) replyNotice = null;
        });
        if (_currentVisit) _playback();
      }
    }
  }

  void _shareStory() => _act(() async {
    final text = story['text']?.toString().trim() ?? '';
    final url = media['url']?.toString() ?? '';
    final content = text.isNotEmpty ? text : url;
    if (content.isEmpty) {
      throw ApiError(tr(context, 'storyx.nothingToShare'));
    }
    final box = context.findRenderObject() as RenderBox?;
    final origin = box == null || !box.hasSize
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    try {
      await SharePlus.instance.share(
        ShareParams(text: content, sharePositionOrigin: origin),
      );
    } on UnsupportedError {
      if (!_currentVisit) return;
      await Clipboard.setData(ClipboardData(text: content));
      if (_currentVisit) _rebuild(() => error = tr(context, 'storyx.copied'));
    }
  });

  void _reportStory() => _act(() async {
    final storyId = id;
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _StoryReportDialog(),
    );
    if (!_currentVisit || reason == null) return;
    await _viewerApi.request('POST', '/api/feed/reports', {
      'targetType': 'story',
      'targetId': storyId,
      'reason': reason,
    });
    if (_currentVisit) _rebuild(() => error = tr(context, 'storyx.reported'));
  });

  void _showViews() => _act(() async {
    final storyId = id;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _StoryViews(
        api: _viewerApi,
        id: storyId,
        isCurrent: () => _currentVisit,
      ),
    );
  });

  void _highlight() => _act(() async {
    final storyId = id;
    final title = await showDialog<String>(
      context: context,
      builder: (_) => const _HighlightTitle(),
    );
    if (!_currentVisit || title == null) return;
    await _viewerApi.request('PUT', '/api/stories/$storyId/highlight', {
      'title': title,
    });
    if (_currentVisit) {
      _rebuild(() => error = tr(context, 'storyx.highlighted'));
    }
  });

  Widget _content() {
    if (isVideo) {
      final v = video;
      if (failed) {
        return Center(
          child: Text(
            tr(context, 'storyx.videoFailed'),
            style: TextStyle(color: Colors.white),
          ),
        );
      }
      if (!mediaReady || v == null || !v.value.isInitialized) {
        return const Center(child: CircularProgressIndicator());
      }
      return Center(
        child: AspectRatio(
          aspectRatio: v.value.aspectRatio,
          child: DarkImageGuard(child: VideoPlayer(v)),
        ),
      );
    }
    if (media.isNotEmpty) {
      final attempt = revision;
      final url = feedAttachmentImageUrl(media['url']?.toString() ?? '');
      return Center(
        child: Image.network(
          url,
          key: ValueKey(id),
          cacheWidth: _storyDecodeWidth(context),
          fit: BoxFit.contain,
          webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
          frameBuilder: (context, child, frame, synchronous) {
            if (synchronous || frame != null) {
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => _imageReady(attempt),
              );
              return DarkImageGuard.frame(context, child, frame, synchronous);
            }
            return const Center(
              child: CircularProgressIndicator(color: Colors.white),
            );
          },
          errorBuilder: (_, _, _) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppIcon(
                  LucideIcons.imageOff,
                  color: Colors.white70,
                  size: 32,
                ),
                TextButton(
                  onPressed: () => _move(1),
                  child: Text(
                    tr(context, 'feed.interestSkip'),
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return _textStoryContent(story, active: true);
  }

  Widget _textStoryContent(Json item, {bool active = false}) => Container(
    key: active
        ? const ValueKey('feed-text-story-viewer')
        : ValueKey('story-preview-${item['id']}'),
    alignment: Alignment.center,
    padding: const EdgeInsets.all(30),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors:
            storyBackgrounds[item['background']?.toString() ?? 'berry'] ??
            storyBackgrounds['berry']!,
      ),
    ),
    child: SingleChildScrollView(
      child: Text(
        item['text']?.toString() ?? '',
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 26,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );

  Future<void> _toggleVolume() async {
    final v = video;
    if (!hasAudio || v == null || !mediaReady || changingVolume || closing) {
      return;
    }
    final attempt = revision;
    final previous = muted;
    _rebuild(() {
      muted = !muted;
      changingVolume = true;
    });
    try {
      await v.setVolume(muted ? 0 : 1);
    } catch (_) {
      if (mounted && attempt == revision && video == v) {
        _rebuild(() => muted = previous);
      }
    } finally {
      if (mounted && attempt == revision && video == v) {
        _rebuild(() => changingVolume = false);
      }
    }
  }

  Widget _storyProgress() {
    final start = groupStart;
    final end = groupEnd;
    final currentIndex = index;
    Widget bar(double value, {bool active = false}) => LinearProgressIndicator(
      key: active ? const ValueKey('story-active-progress') : null,
      value: value,
      backgroundColor: Colors.white30,
      color: Colors.white,
      minHeight: 3,
    );

    return Row(
      children: [
        for (var i = start; i < end; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: i == currentIndex
                    ? ValueListenableBuilder<double>(
                        valueListenable: progress,
                        builder: (_, value, _) => bar(value, active: true),
                      )
                    : bar(i < currentIndex ? 1 : 0),
              ),
            ),
          ),
      ],
    );
  }

  Widget _header() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: _storyProgress(),
      ),
      Row(
        children: [
          const SizedBox(width: 12),
          InkWell(
            key: const ValueKey('story-author-profile'),
            onTap: widget.referenceMode
                ? null
                : () {
                    final author = story['author'].toString();
                    _close();
                    widget.onProfile(author);
                  },
            child: UserAvatar(
              name:
                  story['authorDisplayName']?.toString() ??
                  story['author'].toString(),
              username: story['author']?.toString(),
              size: 36,
              circular: true,
              showShadow: false,
              fetchProfileImage: !widget.api.isDemo,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  story['authorDisplayName']?.toString() ??
                      story['author'].toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: SocoTokens.body,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (relativeTime.isNotEmpty)
                  Text(
                    relativeTime,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: SocoTokens.caption,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            key: const ValueKey('story-pause'),
            tooltip: paused
                ? tr(context, 'storyx.resume')
                : tr(context, 'media.pause'),
            color: Colors.white,
            style: IconButton.styleFrom(backgroundColor: Colors.transparent),
            onPressed: () {
              _rebuild(() => paused = !paused);
              _playback();
            },
            icon: AppIcon(paused ? LucideIcons.play : LucideIcons.pause),
          ),
          if (hasAudio)
            IconButton(
              key: const ValueKey('story-toggle-sound'),
              tooltip: muted
                  ? tr(context, 'media.unmute')
                  : tr(context, 'media.mute'),
              color: Colors.white,
              style: IconButton.styleFrom(backgroundColor: Colors.transparent),
              onPressed: mediaReady && !changingVolume ? _toggleVolume : null,
              icon: AppIcon(muted ? LucideIcons.volumeX : LucideIcons.volume2),
            ),
          PopupMenuButton<String>(
            key: const ValueKey('story-owner-menu'),
            iconColor: Colors.white,
            icon: const AppIcon(LucideIcons.ellipsisVertical, size: 24),
            style: IconButton.styleFrom(backgroundColor: Colors.transparent),
            enabled: !busy && !sendingReply,
            onOpened: () {
              menuOpen = true;
              _playback();
            },
            onCanceled: () {
              menuOpen = false;
              _playback();
            },
            onSelected: (value) {
              menuOpen = false;
              if (value == 'share') _shareStory();
              if (value == 'report' && !own) _reportStory();
              if (value == 'views' && own) _showViews();
              if (value == 'highlight' && own) _highlight();
              if (value == 'delete' && own) {
                final current = story;
                Navigator.pop(context);
                widget.onDelete(current);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'share',
                child: Text(tr(context, 'storyx.share')),
              ),
              if (!widget.highlightMode && own) ...[
                PopupMenuItem(
                  value: 'views',
                  child: Text(tr(context, 'storyx.viewers')),
                ),
                PopupMenuItem(
                  value: 'highlight',
                  child: Text(tr(context, 'storyx.highlight')),
                ),
                if (!widget.referenceMode)
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(tr(context, 'storyx.delete')),
                  ),
              ] else if (!widget.highlightMode)
                PopupMenuItem(
                  value: 'report',
                  child: Text(tr(context, 'storyx.report')),
                ),
            ],
          ),
          IconButton(
            key: const ValueKey('feed-story-viewer-close'),
            tooltip: tr(context, 'common.close'),
            color: Colors.white,
            style: IconButton.styleFrom(backgroundColor: Colors.transparent),
            onPressed: _close,
            icon: const AppIcon(LucideIcons.x, size: 24),
          ),
        ],
      ),
    ],
  );
}
