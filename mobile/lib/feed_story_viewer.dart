import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:video_player/video_player.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'data/chat_local_state.dart';
import 'feed_story_create_sheet.dart';
import 'core/theme/dark_mode.dart';
import 'core/theme/soco_tokens.dart';
import 'core/widgets/app_icon.dart';
import 'features/feed/presentation/widgets/feed_attachment_image.dart';
import 'features/feed/presentation/widgets/story_card_stack.dart';
import 'localization.dart';
import 'widgets.dart';

enum _StoryReplyNotice { unavailable, tooLong, sending, queued, retry }

class FeedStoryViewer extends StatefulWidget {
  const FeedStoryViewer({
    super.key,
    required this.api,
    required this.stories,
    required this.initialIndex,
    required this.onSeen,
    required this.onDelete,
    required this.onProfile,
    this.onConversation,
    this.highlightMode = false,
    this.referenceMode = false,
    this.validateReference,
    this.replyNow = DateTime.now,
  });
  final Api api;
  final bool highlightMode;
  final bool referenceMode;
  final Future<bool> Function()? validateReference;
  final DateTime Function() replyNow;
  final List<Json> stories;
  final int initialIndex;
  final ValueChanged<int> onSeen;
  final ValueChanged<Json> onDelete;
  final ValueChanged<String> onProfile;
  final ValueChanged<Json>? onConversation;
  @override
  State<FeedStoryViewer> createState() => _FeedStoryViewerState();
}

class _FeedStoryViewerState extends State<FeedStoryViewer>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late int index = widget.initialIndex;
  int revision = 0;
  int reactionRevision = 0;
  Timer? timer;
  Timer? referenceTimer;
  Timer? expiryTimer;
  bool expired = false;

  DateTime? _expiry(Json item) => widget.highlightMode
      ? null
      : DateTime.tryParse(item['expiresAt']?.toString() ?? '');
  bool _expired(Json item) =>
      _expiry(item)?.isAfter(widget.replyNow()) == false;

  bool checkingReference = false;
  VideoPlayerController? video;
  bool muted = true;
  bool changingVolume = false;
  final progress = ValueNotifier<double>(0);
  final _seenIds = <int>{};
  final _reactionPending = <int>{};
  final _reactions = <int, String>{};
  bool holding = false, mediaReady = false, closing = false;
  double dismissOffset = 0;
  double dragX = 0, dragY = 0;
  bool dragging = false;
  bool settling = false;
  double groupOffset = 0;
  final canvasMotion = ValueNotifier<int>(0);
  final _preloadingImages = <String>{};
  int? turnTarget;
  late final AnimationController motion;
  double motionFrom = 0, motionTo = 0;
  bool horizontalMotion = false;
  Stopwatch? playbackClock;
  bool busy = false, menuOpen = false;
  String emoji = '', error = '';
  final reply = TextEditingController();
  final replyFocus = FocusNode();
  String? replyClientId;
  late final _replyState = ChatLocalState.shared(widget.api);
  Map<int, ({String text, String? clientId, bool failed})> get _replyDrafts =>
      _replyState.storyReplyDrafts;
  StreamSubscription<Json?>? _replyChanges;
  bool sendingReply = false;
  bool replyFailed = false;
  _StoryReplyNotice? replyNotice;
  String? floatingReaction;
  int reactionAnimationId = 0;
  int reactionOrigin = 0;
  static const reactionItems = ['👍', '❤️', '😂', '😮', '😢', '😡'];
  Timer? reactionTimer;
  Timer? noticeTimer;
  bool paused = false, foreground = true, failed = false;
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

  @override
  void initState() {
    super.initState();
    motion = AnimationController(vsync: this, duration: SocoTokens.motionNormal)
      ..addListener(() {
        final value =
            motionFrom +
            (motionTo - motionFrom) *
                Curves.easeOutCubic.transform(motion.value);
        if (horizontalMotion) {
          groupOffset = value;
        } else {
          dismissOffset = value;
        }
        canvasMotion.value++;
      });
    WidgetsBinding.instance.addObserver(this);
    replyFocus.addListener(_playback);
    if (!widget.referenceMode) {
      while (index + 1 < widget.stories.length && _expired(story)) {
        index++;
      }
    }
    _start();
    _replyChanges = _replyState.changes.stream.listen((_) {
      if (!mounted || !_replyState.current || sendingReply || closing) return;
      _discardAcceptedDraft();
    });
    if (widget.referenceMode) {
      referenceTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => unawaited(_validateReference()),
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _preload();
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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (foreground && widget.referenceMode) unawaited(_validateReference());
    _playback();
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
        setState(() {
          expired = true;
          revision++;
        });
        replyFocus.unfocus();
        _playback();
      });
    }
    emoji = _reactions[id] ?? '';
    error = '';
    final draft = _replyState.current ? _replyDrafts[id] : null;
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
    if (!own &&
        !widget.highlightMode &&
        !_reactions.containsKey(storyId) &&
        !_reactionPending.contains(storyId)) {
      unawaited(
        widget.api.request('GET', '/api/stories/$storyId/like').then<void>((
          value,
        ) {
          if (mounted &&
              attempt == revision &&
              reactionAttempt == reactionRevision) {
            final data = object(value);
            setState(() {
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
            setState(() => mediaReady = true);
            _markSeen();
            _playback();
          },
          onError: (Object _) {
            if (mounted && attempt == revision) setState(() => failed = true);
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
    final storyId = id;
    if (!_seenIds.add(storyId)) return;
    widget.onSeen(storyId);
    if (!own && !widget.highlightMode) {
      unawaited(
        widget.api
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
    setState(() => mediaReady = true);
    _markSeen();
    _playback();
  }

  // A reopened viewer may still hold a draft accepted by the previous route.
  bool _discardAcceptedDraft() {
    if (replyClientId == null || _replyDrafts[id]?.clientId == replyClientId) {
      return false;
    }
    setState(() {
      reply.clear();
      replyClientId = null;
      replyFailed = false;
      replyNotice = null;
    });
    _playback();
    return true;
  }

  void _saveDraft() {
    if (!_replyState.current) return;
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
      setState(() {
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
        setState(() => turnTarget = target);
        await _animateOffset(-delta * width, horizontal: true);
        if (!mounted) return;
        if (target == null) {
          _close();
          return;
        }
        _saveDraft();
        replyFocus.unfocus();
        setState(() {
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
        setState(() {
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
    setState(() {
      index = next;
      _start();
    });
    return true;
  }

  Future<void> _turnTo(int next, int direction, double width) async {
    if (settling || closing) return;
    setState(() {
      settling = true;
      turnTarget = next;
    });
    _playback();
    try {
      await _animateOffset(-direction * width, horizontal: true);
      if (!mounted || closing) return;
      _saveDraft();
      setState(() {
        index = next;
        _start();
        groupOffset = 0;
        turnTarget = null;
      });
    } on TickerCanceled {
      return;
    } finally {
      if (mounted && !closing) {
        setState(() {
          settling = false;
          turnTarget = null;
          groupOffset = 0;
        });
        _playback();
      }
    }
  }

  Future<void> _act(Future<void> Function() work) async {
    if (busy || sendingReply || closing) return;
    setState(() {
      busy = true;
      error = '';
    });
    _playback();
    try {
      await work();
    } catch (_) {
      if (mounted) setState(() => error = tr(context, 'storyx.failed'));
    } finally {
      if (mounted) {
        setState(() => busy = false);
        _playback();
      }
    }
  }

  Future<void> _react(String selected) async {
    final storyId = id;
    if (!_reactionPending.add(storyId)) return;
    reactionRevision++;
    final previous = emoji;
    final next = selected == previous ? '' : selected;
    setState(() {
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
        if (mounted) setState(() => floatingReaction = null);
      });
    }
    try {
      await widget.api.request(
        next.isEmpty ? 'DELETE' : 'PUT',
        '/api/stories/$storyId/like',
        next.isEmpty ? null : {'emoji': next},
      );
    } catch (_) {
      _reactions[storyId] = previous;
      if (mounted && id == storyId) {
        setState(() {
          emoji = previous;
          floatingReaction = null;
          error = tr(context, 'storyx.reactionFailed');
        });
      }
    } finally {
      _reactionPending.remove(storyId);
      if (mounted && id == storyId) setState(() {});
    }
  }

  Future<void> _sendReply() async {
    final message = reply.text.trim();
    if (message.isEmpty ||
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
      setState(() => error = tr(context, 'storyx.noRecipient'));
      return;
    }
    final createdAt = story['createdAt'];
    final expiry = DateTime.tryParse(story['expiresAt']?.toString() ?? '');
    final structured = const bool.fromEnvironment('STORY_REPLY_REFERENCE');
    final text = structured
        ? message
        : '↪️ Trả lời Story (${displayDateTime(context, createdAt)})\n$message';
    if (expiry == null || !expiry.isAfter(widget.replyNow())) {
      setState(() => replyNotice = _StoryReplyNotice.unavailable);
      return;
    }
    if (utf8.encode(text).length > 4000) {
      setState(() => replyNotice = _StoryReplyNotice.tooLong);
      return;
    }
    if (!_replyState.storyReplyInFlight.add(storyId)) return;
    final clientId = replyClientId ??= ChatLocalState.clientId();
    _saveDraft();
    noticeTimer?.cancel();
    setState(() {
      sendingReply = true;
      replyFailed = false;
      replyNotice = _StoryReplyNotice.sending;
    });
    replyFocus.unfocus();
    _playback();
    try {
      final state = _replyState;
      final roomId = await state.resolveStoryReplyRoom(author);
      if (!mounted || closing || id != storyId || !state.current) return;
      if (!expiry.isAfter(widget.replyNow())) {
        setState(() => replyNotice = _StoryReplyNotice.unavailable);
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
      if (!mounted || id != storyId || !_replyState.current) return;
      setState(() {
        reply.clear();
        replyClientId = null;
        replyNotice = _StoryReplyNotice.queued;
      });
      replyFocus.unfocus();
      noticeTimer = Timer(const Duration(seconds: 2), () {
        if (mounted && id == storyId) setState(() => replyNotice = null);
      });
    } catch (_) {
      if (mounted && id == storyId) {
        final expired = !expiry.isAfter(widget.replyNow());
        setState(() {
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
        setState(() => sendingReply = false);
        _playback();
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
      await Clipboard.setData(ClipboardData(text: content));
      if (mounted) setState(() => error = tr(context, 'storyx.copied'));
    }
  });

  void _reportStory() => _act(() async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _StoryReportDialog(),
    );
    if (!mounted || reason == null) return;
    await widget.api.request('POST', '/api/feed/reports', {
      'targetType': 'story',
      'targetId': id,
      'reason': reason,
    });
    if (mounted) setState(() => error = tr(context, 'storyx.reported'));
  });

  void _showViews() => _act(() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _StoryViews(api: widget.api, id: id),
    );
  });

  void _highlight() => _act(() async {
    final title = await showDialog<String>(
      context: context,
      builder: (_) => const _HighlightTitle(),
    );
    if (!mounted || title == null) return;
    await widget.api.request('PUT', '/api/stories/$id/highlight', {
      'title': title,
    });
    if (mounted) setState(() => error = tr(context, 'storyx.highlighted'));
  });

  @override
  void dispose() {
    unawaited(_replyChanges?.cancel());
    replyFocus.removeListener(_playback);
    replyFocus.dispose();
    reply.dispose();
    revision++;
    timer?.cancel();
    reactionTimer?.cancel();
    noticeTimer?.cancel();
    referenceTimer?.cancel();
    expiryTimer?.cancel();
    motion.dispose();
    canvasMotion.dispose();
    progress.dispose();
    WidgetsBinding.instance.removeObserver(this);
    video?.removeListener(_videoProgress);
    video?.dispose();
    super.dispose();
  }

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
    setState(() {
      muted = !muted;
      changingVolume = true;
    });
    try {
      await v.setVolume(muted ? 0 : 1);
    } catch (_) {
      if (mounted && attempt == revision && video == v) {
        setState(() => muted = previous);
      }
    } finally {
      if (mounted && attempt == revision && video == v) {
        setState(() => changingVolume = false);
      }
    }
  }

  Widget _header() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: ValueListenableBuilder<double>(
          valueListenable: progress,
          builder: (_, value, _) => Row(
            children: [
              for (var i = groupStart; i < groupEnd; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        key: i == index
                            ? const ValueKey('story-active-progress')
                            : null,
                        value: i < index
                            ? 1
                            : i == index
                            ? value
                            : 0,
                        backgroundColor: Colors.white30,
                        color: Colors.white,
                        minHeight: 3,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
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
              setState(() => paused = !paused);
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
          setState(() => holding = true);
          _playback();
        },
        onLongPressEnd: (_) {
          setState(() => holding = false);
          _playback();
        },
        onLongPressCancel: () {
          if (holding) setState(() => holding = false);
          _playback();
        },
        onPanStart: (_) {
          if (settling || busy || sendingReply) return;
          setState(() => dragging = true);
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
                        setState(() {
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

  @override
  Widget build(BuildContext context) => expired
      ? Dialog.fullscreen(
          backgroundColor: const Color(0xff0b1222),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Container(
                  key: const ValueKey('story-expired'),
                  constraints: const BoxConstraints(maxWidth: 340),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white10,
                    borderRadius: BorderRadius.circular(SocoTokens.radiusXl),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const AppIcon(
                        LucideIcons.clock,
                        size: 32,
                        color: Colors.white,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        tr(context, 'group.invites.expired'),
                        textAlign: TextAlign.center,
                        style: Theme.of(
                          context,
                        ).textTheme.titleLarge?.copyWith(color: Colors.white),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        tr(context, 'story.replyUnavailable'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: 16),
                      if (own && !widget.highlightMode)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: FilledButton.icon(
                            key: const ValueKey('story-expired-highlight'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(44, 44),
                            ),
                            onPressed: busy ? null : _highlight,
                            icon: const AppIcon(LucideIcons.bookmark),
                            label: Text(tr(context, 'story.saveToHighlight')),
                          ),
                        ),
                      if (story['author'] case final String author
                          when author.isNotEmpty)
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            minimumSize: const Size(44, 44),
                          ),
                          onPressed: () {
                            _close();
                            widget.onProfile(author);
                          },
                          icon: const AppIcon(LucideIcons.userRound),
                          label: Text('@$author'),
                        ),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          minimumSize: const Size(44, 44),
                        ),
                        onPressed: _close,
                        child: Text(tr(context, 'common.close')),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        )
      : Dialog.fullscreen(
          backgroundColor: const Color(0xff0b1120),
          child: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [_canvas(), _floatingEffects()],
                  ),
                ),
                if (!widget.highlightMode)
                  SizedBox(
                    height:
                        122 +
                        (MediaQuery.textScalerOf(
                                      context,
                                    ).scale(SocoTokens.body) -
                                    SocoTokens.body)
                                .clamp(0.0, 48.0) *
                            2,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: IgnorePointer(
                        ignoring: holding || dragging || settling,
                        child: AnimatedOpacity(
                          opacity: holding || dragging || settling ? 0 : 1,
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : SocoTokens.motionFast,
                          child: _interaction(),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
}

class _StoryReactionButton extends StatefulWidget {
  const _StoryReactionButton({
    super.key,
    required this.emoji,
    required this.selected,
    required this.onPressed,
  });
  final String emoji;
  final bool selected;
  final VoidCallback? onPressed;
  @override
  State<_StoryReactionButton> createState() => _StoryReactionButtonState();
}

class _StoryReactionButtonState extends State<_StoryReactionButton> {
  bool pressed = false;
  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : SocoTokens.motionFast;
    final labelKey = switch (widget.emoji) {
      '👍' => 'story.reactionLike',
      '❤️' => 'story.reactionLove',
      '😂' => 'story.reactionLaugh',
      '😮' => 'story.reactionWow',
      '😢' => 'story.reactionSad',
      '😡' => 'story.reactionAngry',
      _ => null,
    };
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      selected: widget.selected,
      label: labelKey == null ? widget.emoji : tr(context, labelKey),
      enabled: widget.onPressed != null,
      onTap: widget.onPressed,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.onPressed == null
            ? null
            : (_) => setState(() => pressed = true),
        onTapCancel: () => setState(() => pressed = false),
        onTapUp: (_) => setState(() => pressed = false),
        onTap: widget.onPressed,
        child: SizedBox(
          height: 48,
          child: Center(
            child: AnimatedScale(
              scale: pressed
                  ? .82
                  : widget.selected
                  ? 1.14
                  : 1,
              duration: duration,
              curve: Curves.easeOutBack,
              child: AnimatedContainer(
                duration: duration,
                width: SocoTokens.touch,
                height: SocoTokens.touch,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.selected
                      ? Colors.white24
                      : const Color(0x990b1222),
                ),
                child: Text(widget.emoji, style: const TextStyle(fontSize: 25)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HighlightTitle extends StatefulWidget {
  const _HighlightTitle();
  @override
  State<_HighlightTitle> createState() => _HighlightTitleState();
}

class _HighlightTitleState extends State<_HighlightTitle> {
  final controller = TextEditingController();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr(context, 'storyx.highlight')),
    content: TextField(
      controller: controller,
      maxLength: 80,
      decoration: InputDecoration(hintText: tr(context, 'profile.travelTitle')),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr(context, 'common.cancel')),
      ),
      FilledButton(
        onPressed: () {
          if (controller.text.trim().isNotEmpty) {
            Navigator.pop(context, controller.text.trim());
          }
        },
        child: Text(tr(context, 'places.save')),
      ),
    ],
  );
}

class _StoryViews extends StatefulWidget {
  const _StoryViews({required this.api, required this.id});
  final Api api;
  final int id;
  @override
  State<_StoryViews> createState() => _StoryViewsState();
}

class _StoryViewsState extends State<_StoryViews> {
  List<Json> viewers = [];
  int total = 0;
  int? next;
  bool loading = false;
  String error = '';
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool append = false}) async {
    if (loading) return;
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final result = object(
        await widget.api.request(
          'GET',
          '/api/stories/${widget.id}/views${append && next != null ? '?after=$next' : ''}',
        ),
      );
      if (!mounted) return;
      final seen = append ? viewers.map((v) => v['id']).toSet() : <Object?>{};
      setState(() {
        viewers = [
          ...(append ? viewers : <Json>[]),
          ...objects(result['viewers']).where((v) => seen.add(v['id'])),
        ];
        total = (result['total'] as num?)?.toInt() ?? viewers.length;
        final cursor = (result['next'] as num?)?.toInt();
        next = cursor == next ? null : cursor;
      });
    } catch (_) {
      if (mounted) setState(() => error = tr(context, 'storyx.viewersFailed'));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .6,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            tr(context, 'storyx.viewerCount').replaceFirst('{n}', '$total'),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          for (final viewer in viewers)
            ListTile(
              title: Text(
                viewer['displayName']?.toString() ??
                    viewer['username'].toString(),
              ),
              subtitle: Text('@${viewer['username']}'),
              trailing: Text(viewer['emoji']?.toString() ?? ''),
            ),
          if (loading) const Center(child: CircularProgressIndicator()),
          if (error.isNotEmpty)
            TextButton(
              onPressed: () => _load(append: viewers.isNotEmpty),
              child: Text('$error ${tr(context, 'ui.retry')}'),
            ),
          if (next != null && !loading && error.isEmpty)
            TextButton(
              onPressed: () => _load(append: true),
              child: Text(tr(context, 'feed.communityLoadMore')),
            ),
        ],
      ),
    ),
  );
}

class _StoryReportDialog extends StatefulWidget {
  const _StoryReportDialog();
  @override
  State<_StoryReportDialog> createState() => _StoryReportDialogState();
}

class _StoryReportDialogState extends State<_StoryReportDialog> {
  final controller = TextEditingController();
  bool get valid =>
      controller.text.trim().runes.length >= 5 &&
      controller.text.trim().runes.length <= 500;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr(context, 'storyx.report')),
    content: TextField(
      controller: controller,
      minLines: 3,
      maxLines: 5,
      maxLength: 500,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(hintText: tr(context, 'storyx.reasonHint')),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr(context, 'common.cancel')),
      ),
      FilledButton(
        onPressed: valid
            ? () => Navigator.pop(context, controller.text.trim())
            : null,
        child: Text(tr(context, 'friend.reportSend')),
      ),
    ],
  );
}
