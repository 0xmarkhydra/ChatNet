part of '../../../../feed_story_viewer.dart';

/// Gestures, canvas, interactions and reply feedback.
extension _StoryGestures on _FeedStoryViewerState {
  Widget _storyNavigationZone(int delta) {
    final target = index + delta;
    if (widget.referenceMode ||
        target < 0 ||
        busy ||
        sendingReply ||
        closing ||
        settling ||
        dragging) {
      return const SizedBox.expand();
    }
    return Semantics(
      container: true,
      button: true,
      label: tr(
        context,
        delta < 0
            ? 'story.previous'
            : target >= widget.stories.length
            ? 'story.finish'
            : 'story.next',
      ),
      onTap: () => _move(delta),
      child: const SizedBox.expand(),
    );
  }

  Widget _gestures() => LayoutBuilder(
    builder: (context, constraints) {
      const previousZone = 35;
      return GestureDetector(
        key: const ValueKey('story-gesture-surface'),
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTapUp: (details) {
          if (settling) return;
          if (details.localPosition.dx <
              constraints.maxWidth * previousZone / 100) {
            _move(-1);
          } else {
            _move(1);
          }
        },
        onLongPressStart: (_) {
          if (settling) return;
          _rebuild(() => holding = true);
          _playback();
        },
        onLongPressEnd: (_) {
          _rebuild(() => holding = false);
          _playback();
        },
        onLongPressCancel: () {
          if (holding) _rebuild(() => holding = false);
          _playback();
        },
        onPanStart: (_) {
          if (settling || busy || sendingReply) return;
          _rebuild(() => dragging = true);
          dragX = 0;
          dragY = 0;
          _playback();
        },
        onPanUpdate: (details) {
          if (!dragging || settling) return;
          dragX += details.delta.dx;
          dragY += details.delta.dy;
          if (groupOffset != 0 ||
              (dismissOffset == 0 && dragX.abs() > dragY.abs() * 1.3)) {
            final atStart = _groupTarget(-1) == null && dragX > 0;
            groupOffset = (dragX * (atStart ? .25 : 1)).clamp(
              -constraints.maxWidth,
              constraints.maxWidth,
            );
            canvasMotion.value++;
          } else if (dismissOffset != 0 || dragY > dragX.abs() * 1.3) {
            dismissOffset = dragY.clamp(0.0, constraints.maxHeight);
            canvasMotion.value++;
          }
        },
        onPanEnd: (details) => unawaited(
          _finishDrag(
            constraints.maxWidth,
            constraints.maxHeight,
            velocity: details.velocity.pixelsPerSecond,
          ),
        ),
        onPanCancel: () => unawaited(
          _finishDrag(
            constraints.maxWidth,
            constraints.maxHeight,
            cancel: true,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: previousZone, child: _storyNavigationZone(-1)),
            Expanded(flex: 100 - previousZone, child: _storyNavigationZone(1)),
          ],
        ),
      );
    },
  );

  Widget _adjacentPreview(Json item) {
    final attachment = item['attachment'];
    if (attachment is Map) {
      final media = object(attachment);
      if (media['kind'] == 'image') {
        return Center(
          child: Image.network(
            feedAttachmentImageUrl(media['url']?.toString() ?? ''),
            cacheWidth: _storyDecodeWidth(context),
            fit: BoxFit.contain,
            webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
            frameBuilder: DarkImageGuard.frame,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        );
      }
      return const Center(
        child: AppIcon(LucideIcons.play, color: Colors.white70, size: 36),
      );
    }
    return _textStoryContent(item);
  }

  Widget _canvas() => LayoutBuilder(
    builder: (context, constraints) {
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      final previous = _groupTarget(-1);
      final next = _groupTarget(1);
      final previewTarget = turnTarget;
      final previews = <int, Widget>{
        for (final target in {previous, next, previewTarget}.whereType<int>())
          target: RepaintBoundary(
            child: _adjacentPreview(widget.stories[target]),
          ),
      };
      return Stack(
        fit: StackFit.expand,
        children: [
          StoryCardStack(
            motion: canvasMotion,
            horizontalOffset: () => groupOffset,
            verticalOffset: () => dismissOffset,
            previous: previous,
            next: next,
            target: previewTarget,
            previews: previews,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(child: _content()),
                  if (media.isNotEmpty)
                    const Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 264,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color(0x000f172a),
                                Color(0xd80f172a),
                                Color(0xff0b1120),
                              ],
                              stops: [0, .4, 1],
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 0,
                    top: 0,
                    right: 0,
                    child: IgnorePointer(
                      ignoring: holding || dragging || settling,
                      child: AnimatedOpacity(
                        opacity: holding || dragging || settling ? 0 : 1,
                        duration: reduceMotion
                            ? Duration.zero
                            : SocoTokens.motionFast,
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xcc0f172a), Color(0x000f172a)],
                            ),
                          ),
                          child: _header(),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned.fill(
            top: holding || dragging || settling ? 0 : 58,
            child: _gestures(),
          ),
        ],
      );
    },
  );

  Widget _interaction() {
    if (widget.highlightMode) return const SizedBox.shrink();
    if (own) {
      return Padding(
        padding: const EdgeInsets.all(SocoTokens.space2),
        child: Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: busy ? null : _showViews,
            icon: const AppIcon(LucideIcons.eye, color: Colors.white),
            label: Text(
              tr(context, 'storyx.viewers'),
              style: TextStyle(color: Colors.white),
            ),
          ),
        ),
      );
    }
    final canSend = !busy && !sendingReply && reply.text.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              for (final item in reactionItems)
                Expanded(
                  child: _StoryReactionButton(
                    key: ValueKey('story-reaction-$item'),
                    emoji: item,
                    selected: emoji == item,
                    onPressed: busy || _reactionPending.contains(id)
                        ? null
                        : () => _react(item),
                  ),
                ),
            ],
          ),
          const SizedBox(height: SocoTokens.space2),
          DecoratedBox(
            key: const ValueKey('story-reply-pill'),
            decoration: BoxDecoration(
              color: const Color(0xb80b1222),
              border: Border.all(color: Colors.white24),
              borderRadius: BorderRadius.circular(28),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 50),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: reply,
                      focusNode: replyFocus,
                      enabled: !busy && !sendingReply,
                      onChanged: (_) {
                        _rebuild(() {
                          replyClientId = null;
                          replyFailed = false;
                          replyNotice = null;
                        });
                        _saveDraft();
                        _playback();
                      },
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: SocoTokens.body,
                      ),
                      decoration: InputDecoration(
                        hintText: tr(context, 'storyx.replyHint'),
                        hintStyle: const TextStyle(color: Colors.white70),
                        isDense: true,
                        filled: false,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        border: InputBorder.none,
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(28),
                          borderSide: const BorderSide(color: Colors.white70),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('story-reply-send'),
                    tooltip: tr(context, 'storyx.send'),
                    color: Colors.white,
                    style: IconButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size.square(SocoTokens.touch),
                    ),
                    onPressed: canSend ? _sendReply : null,
                    icon: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: canSend ? null : Colors.white12,
                        gradient: canSend
                            ? const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xff2563eb), Color(0xff4f46e5)],
                              )
                            : null,
                      ),
                      child: SizedBox.square(
                        dimension: 34,
                        child: Center(
                          child: AnimatedSwitcher(
                            duration: SocoTokens.motionFast,
                            child: sendingReply
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const AppIcon(LucideIcons.sendHorizontal),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _floatingEffects() => LayoutBuilder(
    builder: (context, constraints) => Stack(
      fit: StackFit.expand,
      children: [
        if (floatingReaction != null &&
            !MediaQuery.disableAnimationsOf(context))
          IgnorePointer(
            child: TweenAnimationBuilder<double>(
              key: ValueKey(reactionAnimationId),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 1250),
              builder: (context, t, child) {
                final rise = Curves.easeOutCubic.transform(t);
                final fade = t < .12
                    ? t / .12
                    : t > .65
                    ? (1 - t) / .35
                    : 1.0;
                final origin = (reactionOrigin + .5) / reactionItems.length;
                return Stack(
                  children: [
                    for (var i = 0; i < 5; i++)
                      Positioned(
                        left:
                            (constraints.maxWidth *
                                        (origin + (0.5 - origin) * rise * .8) -
                                    20 +
                                    (i - 2) * 22 * rise)
                                .clamp(
                                  0.0,
                                  math.max(0.0, constraints.maxWidth - 44),
                                ),
                        bottom:
                            8 + rise * constraints.maxHeight * (.35 + i * .09),
                        child: Opacity(
                          opacity: (fade * (i == 2 ? 1 : .75)).clamp(0.0, 1.0),
                          child: Transform.rotate(
                            angle: (i - 2) * .12 * rise,
                            child: Transform.scale(
                              scale:
                                  .55 +
                                  math.sin(math.pi * t) * (i == 2 ? 1.0 : .45),
                              child: Text(
                                floatingReaction!,
                                style: TextStyle(fontSize: i == 2 ? 44 : 28),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        Positioned(left: 12, right: 12, bottom: 12, child: _replyFeedback()),
      ],
    ),
  );

  Widget _replyFeedback() {
    final noticeKey = switch (replyNotice) {
      _StoryReplyNotice.unavailable => 'story.replyUnavailable',
      _StoryReplyNotice.tooLong => 'story.replyTooLong',
      _StoryReplyNotice.sending => 'story.replySending',
      _StoryReplyNotice.queued => 'story.replyQueued',
      _StoryReplyNotice.retry => 'story.replyRetry',
      null => null,
    };
    final text = noticeKey == null ? error : tr(context, noticeKey);
    final retry =
        replyNotice == _StoryReplyNotice.retry && replyFailed && !sendingReply;
    final corners = BorderRadius.circular(SocoTokens.radiusXl);
    return IgnorePointer(
      ignoring: !retry,
      child: AnimatedSwitcher(
        layoutBuilder: (current, outgoing) => Stack(
          alignment: Alignment.center,
          children: [
            for (final child in outgoing)
              ExcludeSemantics(child: IgnorePointer(child: child)),
            ?current,
          ],
        ),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : SocoTokens.motionNormal,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, .2),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: text.isEmpty
            ? const SizedBox.shrink(key: ValueKey('empty-notice'))
            : Align(
                key: ValueKey(replyNotice ?? error),
                alignment: Alignment.bottomCenter,
                child: Semantics(
                  key: const ValueKey('story-reply-feedback'),
                  container: true,
                  liveRegion: true,
                  button: retry,
                  label: text,
                  onTap: retry ? _sendReply : null,
                  excludeSemantics: true,
                  child: Material(
                    color: Colors.black87,
                    borderRadius: corners,
                    child: InkWell(
                      borderRadius: corners,
                      onTap: retry ? _sendReply : null,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: retry ? 44 : 0),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Text(
                            text,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: SocoTokens.caption,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
