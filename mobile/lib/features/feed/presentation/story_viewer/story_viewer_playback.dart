part of '../../../../feed_story_viewer.dart';

/// Story state, preloading, playback and navigation.
extension _StoryPlayback on _FeedStoryViewerState {
  DateTime? _expiry(Json item) => widget.highlightMode
      ? null
      : DateTime.tryParse(item['expiresAt']?.toString() ?? '');

  bool _expired(Json item) =>
      _expiry(item)?.isAfter(widget.replyNow()) == false;

  Map<int, ({String text, String? clientId, bool failed})> get _replyDrafts =>
      _replyState.storyReplyDrafts;

  Json get story => widget.stories[index];

  int get id => (story['id'] as num).toInt();

  bool get own => story['author'] == widget.api.user['username'];

  Json get media => story['attachment'] is Map
      ? object(story['attachment'])
      : <String, dynamic>{};

  bool get isVideo => media['kind'] == 'video';

  bool get hasAudio =>
      isVideo && media['hasAudio'] != false && story['hasAudio'] != false;

  bool get stopped =>
      expired ||
      paused ||
      holding ||
      dragging ||
      settling ||
      closing ||
      !foreground ||
      busy ||
      sendingReply ||
      replyFailed ||
      reply.text.trim().isNotEmpty ||
      menuOpen ||
      replyFocus.hasFocus ||
      !mediaReady;

  int get groupStart {
    var start = index;
    while (start > 0 &&
        widget.stories[start - 1]['author'] == story['author']) {
      start--;
    }
    return start;
  }

  int get groupEnd {
    var end = index + 1;
    while (end < widget.stories.length &&
        widget.stories[end]['author'] == story['author']) {
      end++;
    }
    return end;
  }

  String get relativeTime {
    final date = DateTime.tryParse(story['createdAt']?.toString() ?? '');
    if (date == null) return '';
    final elapsed = DateTime.now().difference(date);
    if (elapsed.inMinutes < 1) return tr(context, 'contacts.justNow');
    if (elapsed.inHours < 1)
      return tr(
        context,
        'feedx.minutesShort',
      ).replaceFirst('{n}', '${elapsed.inMinutes}');
    if (elapsed.inDays < 1)
      return tr(
        context,
        'feedx.hoursShort',
      ).replaceFirst('{n}', '${elapsed.inHours}');
    return tr(
      context,
      'feedx.daysShort',
    ).replaceFirst('{n}', '${elapsed.inDays}');
  }

  int? _storyDecodeWidth(BuildContext context) {
    if (kIsWeb) return null;
    return (MediaQuery.sizeOf(context).width *
            MediaQuery.devicePixelRatioOf(context))
        .ceil()
        .clamp(1, 1600);
  }

  ImageProvider _storyImageProvider(BuildContext context, String url) =>
      ResizeImage.resizeIfNeeded(
        _storyDecodeWidth(context),
        null,
        NetworkImage(url),
      );

  void _preload() {
    if (expired) return;
    final previous = _groupTarget(-1);
    final candidates = {
      ...widget.stories
          .skip(index + 1)
          .where((item) => !_expired(item))
          .take(2)
          .map((item) => item['attachment']),
      if (previous != null && !_expired(widget.stories[previous]))
        widget.stories[previous]['attachment'],
    };
    for (final attachment in candidates) {
      if (attachment is! Map || attachment['kind'] != 'image') continue;
      final url = feedAttachmentImageUrl(attachment['url']?.toString() ?? '');
      if (url.isEmpty ||
          _preloadingImages.length >= 3 ||
          !_preloadingImages.add(url)) {
        continue;
      }
      unawaited(
        precacheImage(
          _storyImageProvider(context, url),
          context,
          onError: (_, _) {},
        ).whenComplete(() => _preloadingImages.remove(url)),
      );
    }
  }

  void _playback() {
    if (stopped) {
      playbackClock?.stop();
      timer?.cancel();
      timer = null;
    } else {
      playbackClock?.start();
      if (!isVideo && timer == null) {
        final attempt = revision;
        final duration = media.isEmpty ? 15000 : 5000;
        timer = Timer.periodic(const Duration(milliseconds: 32), (_) {
          if (!mounted || stopped || attempt != revision) return;
          progress.value =
              ((playbackClock?.elapsedMilliseconds ?? 0) / duration).clamp(
                0.0,
                1.0,
              );
          if (progress.value >= 1) _move(1);
        });
      }
    }
    final v = video;
    if (mediaReady && v != null && v.value.isInitialized) {
      final shouldPlay = !stopped;
      if (v.value.isPlaying != shouldPlay) {
        unawaited(
          (shouldPlay ? v.play() : v.pause()).catchError((Object _) {}),
        );
      }
    }
  }

  void _start() {
    final attempt = ++revision;
    final reactionAttempt = ++reactionRevision;
    timer?.cancel();
    timer = null;
    final old = video;
    video = null;
    muted = true;
    changingVolume = false;
    if (old != null) {
      old.removeListener(_videoProgress);
      unawaited(old.dispose());
    }
    expiryTimer?.cancel();
    final expiry = _expiry(story);
    expired = _expired(story) || (widget.referenceMode && expiry == null);
    if (expired) {
      mediaReady = false;
      return;
    }
    if (expiry != null) {
      expiryTimer = Timer(expiry.difference(widget.replyNow()), () {
        if (!mounted || closing) return;
        if (!widget.referenceMode &&
            foreground &&
            !menuOpen &&
            !replyFocus.hasFocus &&
            reply.text.trim().isEmpty &&
            ModalRoute.of(context)?.isCurrent == true &&
            _move(1, animateGroup: false)) {
          return;
        }
        _rebuild(() {
          expired = true;
          revision++;
        });
        replyFocus.unfocus();
        _playback();
      });
    }
    emoji = _reactions[id] ?? '';
    error = '';
    final draft = _currentVisit && _replyState.current ? _replyDrafts[id] : null;
    reply.text = draft?.text ?? '';
    replyClientId = draft?.clientId;
    replyFailed = draft?.failed ?? false;
    replyNotice = replyFailed ? _StoryReplyNotice.retry : null;
    noticeTimer?.cancel();
    floatingReaction = null;
    reactionTimer?.cancel();
    progress.value = 0;
    playbackClock = Stopwatch();
    paused = false;
    holding = false;
    dragging = false;
    dismissOffset = 0;
    groupOffset = 0;
    failed = false;
    mediaReady = !isVideo && media.isEmpty;
    final storyId = id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && attempt == revision) {
        _preload();
        _playback();
      }
    });
    if (_currentVisit &&
        !own &&
        !widget.highlightMode &&
        !_reactions.containsKey(storyId) &&
        !_reactionPending.contains(storyId)) {
      unawaited(
        _viewerApi.request('GET', '/api/stories/$storyId/like').then<void>((
          value,
        ) {
          if (_currentVisit &&
              attempt == revision &&
              reactionAttempt == reactionRevision) {
            final data = object(value);
            _rebuild(() {
              emoji = data['liked'] == true
                  ? data['emoji']?.toString() ?? '👍'
                  : '';
              _reactions[storyId] = emoji;
            });
          }
        }, onError: (Object _) {}),
      );
    }
    if (isVideo) {
      final uri = Uri.tryParse(
        feedAttachmentImageUrl(media['url']?.toString() ?? ''),
      );
      if (uri == null || !uri.hasScheme) {
        failed = true;
        return;
      }
      final v = VideoPlayerController.networkUrl(uri);
      video = v;
      unawaited(
        (() async {
          await v.initialize();
          if (!mounted || attempt != revision || video != v) return;
          await v.setVolume(0);
        })().then<void>(
          (_) {
            if (!mounted || attempt != revision || video != v) return;
            v.addListener(_videoProgress);
            _rebuild(() => mediaReady = true);
            _markSeen();
            _playback();
          },
          onError: (Object _) {
            if (mounted && attempt == revision) _rebuild(() => failed = true);
          },
        ),
      );
    } else {
      if (mediaReady) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && attempt == revision) _markSeen();
        });
      }
    }
  }

  void _videoProgress() {
    final v = video?.value;
    if (!mounted ||
        v == null ||
        !v.isInitialized ||
        v.duration.inMilliseconds <= 0) {
      return;
    }
    final next = (v.position.inMilliseconds / v.duration.inMilliseconds).clamp(
      0.0,
      1.0,
    );
    if (next != progress.value) progress.value = next;
    if (v.isCompleted && !stopped) {
      final attempt = revision;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && attempt == revision && !stopped) _move(1);
      });
    }
  }

  void _markSeen() {
    if (!_currentVisit) return;
    final storyId = id;
    if (!_seenIds.add(storyId)) return;
    widget.onSeen(storyId);
    if (_currentVisit && !own && !widget.highlightMode) {
      unawaited(
        _viewerApi
            .request('PUT', '/api/stories/$storyId/view')
            .then<void>(
              (_) {},
              onError: (Object _) {
                _seenIds.remove(storyId);
              },
            ),
      );
    }
  }

  void _imageReady(int attempt) {
    if (!mounted || revision != attempt || mediaReady) return;
    _rebuild(() => mediaReady = true);
    _markSeen();
    _playback();
  }

  // A reopened viewer may still hold a draft accepted by the previous route.
  bool _discardAcceptedDraft() {
    if (!_currentVisit || !_replyState.current) return false;
    if (replyClientId == null || _replyDrafts[id]?.clientId == replyClientId) {
      return false;
    }
    _rebuild(() {
      reply.clear();
      replyClientId = null;
      replyFailed = false;
      replyNotice = null;
    });
    _playback();
    return true;
  }

  void _saveDraft() {
    if (!_currentVisit || !_replyState.current) return;
    if (reply.text.trim().isEmpty) {
      _replyDrafts.remove(id);
    } else {
      _replyDrafts[id] = (
        text: reply.text,
        clientId: replyClientId,
        failed: replyFailed,
      );
    }
  }

  int? _groupTarget(int delta) {
    var target = delta > 0 ? groupEnd : groupStart - 1;
    while (target >= 0 &&
        target < widget.stories.length &&
        _expired(widget.stories[target])) {
      target += delta.sign;
    }
    if (target < 0 || target >= widget.stories.length) return null;
    var start = target;
    if (delta < 0) {
      while (start > 0 &&
          !_expired(widget.stories[start - 1]) &&
          widget.stories[start - 1]['author'] ==
              widget.stories[target]['author']) {
        start--;
      }
    }
    return start;
  }

  Future<void> _animateOffset(double to, {required bool horizontal}) async {
    horizontalMotion = horizontal;
    motionFrom = horizontal ? groupOffset : dismissOffset;
    motionTo = to;
    if (MediaQuery.disableAnimationsOf(context)) {
      _rebuild(() {
        if (horizontal) {
          groupOffset = to;
        } else {
          dismissOffset = to;
        }
      });
      return;
    }
    await motion.forward(from: 0).orCancel;
  }

  Future<void> _finishDrag(
    double width,
    double height, {
    bool cancel = false,
    Offset velocity = Offset.zero,
  }) async {
    if (!dragging || settling) return;
    settling = true;
    dragging = false;
    final horizontal = groupOffset != 0;
    final delta = groupOffset < 0 ? 1 : -1;
    final target = horizontal ? _groupTarget(delta) : null;
    final complete =
        !cancel &&
        (horizontal
            ? groupOffset.abs() > width * .18 ||
                  (velocity.dx.abs() > 650 &&
                      velocity.dx.sign == groupOffset.sign)
            : dismissOffset > height * .16 ||
                  (dismissOffset > 0 && velocity.dy > 650));
    try {
      if (horizontal && complete && (target != null || delta > 0)) {
        _rebuild(() => turnTarget = target);
        await _animateOffset(-delta * width, horizontal: true);
        if (!mounted) return;
        if (target == null) {
          _close();
          return;
        }
        _saveDraft();
        replyFocus.unfocus();
        _rebuild(() {
          index = target;
          _start();
          groupOffset = 0;
          turnTarget = null;
        });
      } else if (!horizontal && complete) {
        await _animateOffset(height, horizontal: false);
        if (mounted) _close();
      } else {
        await _animateOffset(0, horizontal: horizontal);
      }
    } on TickerCanceled {
      return;
    } finally {
      if (mounted && !closing) {
        _rebuild(() {
          settling = false;
          turnTarget = null;
          dismissOffset = 0;
          groupOffset = 0;
        });
        _playback();
      }
    }
  }

  Future<void> _validateReference() async {
    final validate = widget.validateReference;
    if (validate == null ||
        checkingReference ||
        closing ||
        !mounted ||
        !foreground) {
      return;
    }
    checkingReference = true;
    try {
      if (!await validate() && mounted && !closing) _closeReference();
    } catch (_) {
      if (mounted && !closing) _closeReference();
    } finally {
      checkingReference = false;
    }
  }

  void _closeReference() {
    if (closing || !mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    closing = true;
    timer?.cancel();
    _playback();
    Navigator.of(context).removeRoute(route);
  }

  void _close() {
    if (closing) return;
    closing = true;
    timer?.cancel();
    _playback();
    Navigator.pop(context);
  }

  bool _move(int delta, {bool animateGroup = true}) {
    if (busy || sendingReply || closing || settling || dragging || delta == 0) {
      return false;
    }
    replyFocus.unfocus();
    var next = index + delta;
    while (next >= 0 &&
        next < widget.stories.length &&
        _expired(widget.stories[next])) {
      next += delta.sign;
    }
    if (next >= widget.stories.length) {
      _close();
      return true;
    }
    if (next < 0) return false;
    if (animateGroup && widget.stories[next]['author'] != story['author']) {
      final width = context.size?.width ?? MediaQuery.sizeOf(context).width;
      unawaited(_turnTo(next, delta.sign, width));
      return true;
    }
    if (!_discardAcceptedDraft()) _saveDraft();
    _rebuild(() {
      index = next;
      _start();
    });
    return true;
  }

  Future<void> _turnTo(int next, int direction, double width) async {
    if (settling || closing) return;
    _rebuild(() {
      settling = true;
      turnTarget = next;
    });
    _playback();
    try {
      await _animateOffset(-direction * width, horizontal: true);
      if (!mounted || closing) return;
      _saveDraft();
      _rebuild(() {
        index = next;
        _start();
        groupOffset = 0;
        turnTarget = null;
      });
    } on TickerCanceled {
      return;
    } finally {
      if (mounted && !closing) {
        _rebuild(() {
          settling = false;
          turnTarget = null;
          groupOffset = 0;
        });
        _playback();
      }
    }
  }
}
