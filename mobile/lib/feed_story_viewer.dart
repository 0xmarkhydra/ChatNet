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

part 'features/feed/presentation/story_viewer/story_viewer_playback.dart';
part 'features/feed/presentation/story_viewer/story_viewer_actions.dart';
part 'features/feed/presentation/story_viewer/story_viewer_gestures.dart';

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
  /// Part files extend this state; they rebuild through here because
  /// setState is protected.
  void _rebuild(VoidCallback fn) => setState(fn);

  late int index = widget.initialIndex;
  int revision = 0;
  int reactionRevision = 0;
  Timer? timer;
  Timer? referenceTimer;
  Timer? expiryTimer;
  bool expired = false;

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
  late final Api _viewerApi;
  late final int _viewerEpoch;
  late final String? _viewerScope;
  bool get _currentVisit =>
      mounted &&
      identical(widget.api, _viewerApi) &&
      _viewerApi.generation == _viewerEpoch &&
      _viewerApi.chatStateStorageKey == _viewerScope;
  late final _replyState = ChatLocalState.shared(_viewerApi);

  StreamSubscription<Json?>? _replyChanges;
  bool sendingReply = false;
  bool replyFailed = false;
  _StoryReplyNotice? replyNotice;
  String? floatingReaction;
  int reactionAnimationId = 0;
  int reactionOrigin = 0;

  Timer? reactionTimer;
  Timer? noticeTimer;
  bool paused = false, foreground = true, failed = false;

  @override
  void initState() {
    super.initState();
    _viewerApi = widget.api;
    _viewerEpoch = _viewerApi.generation;
    _viewerScope = _viewerApi.chatStateStorageKey;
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
      if (!_currentVisit || !_replyState.current || sendingReply || closing) return;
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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (foreground && widget.referenceMode) unawaited(_validateReference());
    _playback();
  }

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

const reactionItems = ['👍', '❤️', '😂', '😮', '😢', '😡'];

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
  const _StoryViews({
    required this.api,
    required this.id,
    required this.isCurrent,
  });
  final Api api;
  final int id;
  final bool Function() isCurrent;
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
    if (loading || !widget.isCurrent()) return;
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
      if (!mounted || !widget.isCurrent()) return;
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
      if (mounted && widget.isCurrent()) {
        setState(() => error = tr(context, 'storyx.viewersFailed'));
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => !widget.isCurrent()
      ? const SizedBox.shrink()
      : SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .6,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  tr(
                    context,
                    'storyx.viewerCount',
                  ).replaceFirst('{n}', '$total'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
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
