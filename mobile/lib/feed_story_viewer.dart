import 'dart:async';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/services.dart';
import 'api.dart';
import 'data/chat_local_state.dart';
import 'feed_story_create_sheet.dart';
import 'media_viewer.dart';
import 'widgets.dart';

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
  });
  final Api api;
  final bool highlightMode;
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
    with WidgetsBindingObserver {
  late int index = widget.initialIndex;
  int revision = 0;
  int reactionRevision = 0;
  Timer? timer;
  VideoPlayerController? video;
  double progress = 0;
  bool busy = false, menuOpen = false;
  String emoji = '', error = '';
  final reply = TextEditingController();
  final replyFocus = FocusNode();
  String? replyClientId;
  bool paused = false, foreground = true, failed = false;
  Json get story => widget.stories[index];
  int get id => (story['id'] as num).toInt();
  bool get own => story['author'] == widget.api.user['username'];
  Json get media => story['attachment'] is Map
      ? object(story['attachment'])
      : <String, dynamic>{};
  bool get isVideo => media['kind'] == 'video';
  bool get stopped =>
      paused || !foreground || busy || menuOpen || replyFocus.hasFocus;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    replyFocus.addListener(_playback);
    _start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    _playback();
  }

  void _playback() {
    final v = video;
    if (v != null && v.value.isInitialized) {
      unawaited((stopped ? v.pause() : v.play()).catchError((Object _) {}));
    }
  }

  void _start() {
    final attempt = ++revision;
    final reactionAttempt = ++reactionRevision;
    timer?.cancel();
    final old = video;
    video = null;
    if (old != null) {
      old.removeListener(_videoProgress);
      unawaited(old.dispose());
    }
    emoji = '';
    error = '';
    reply.clear();
    replyClientId = null;
    progress = 0;
    paused = false;
    failed = false;
    final storyId = id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && attempt == revision) widget.onSeen(storyId);
    });
    if (!own && !widget.highlightMode) {
      unawaited(
        widget.api.request('GET', '/api/stories/$storyId/like').then<void>((
          value,
        ) {
          if (mounted &&
              attempt == revision &&
              reactionAttempt == reactionRevision) {
            final data = object(value);
            setState(
              () => emoji = data['liked'] == true
                  ? data['emoji']?.toString() ?? '👍'
                  : '',
            );
          }
        }, onError: (Object _) {}),
      );
      unawaited(
        widget.api
            .request('PUT', '/api/stories/$storyId/view')
            .then<void>((_) {}, onError: (Object _) {}),
      );
    }
    if (isVideo) {
      final uri = Uri.tryParse(media['url']?.toString() ?? '');
      if (uri == null || !uri.hasScheme) {
        failed = true;
        return;
      }
      final v = VideoPlayerController.networkUrl(uri);
      video = v;
      unawaited(
        v.initialize().then<void>(
          (_) {
            if (!mounted || attempt != revision) return;
            v.addListener(_videoProgress);
            setState(() {});
            _playback();
          },
          onError: (Object _) {
            if (mounted && attempt == revision) setState(() => failed = true);
          },
        ),
      );
    } else {
      final duration = media.isEmpty ? 15000 : 5000;
      timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (!mounted || stopped) return;
        setState(() => progress = (progress + 250 / duration).clamp(0.0, 1.0));
        if (progress >= 1) _move(1);
      });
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
    if (next != progress) setState(() => progress = next);
    if (v.isCompleted && !stopped) {
      final attempt = revision;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && attempt == revision && !stopped) _move(1);
      });
    }
  }

  void _move(int delta) {
    if (busy) return;
    replyFocus.unfocus();
    final next = index + delta;
    if (next >= widget.stories.length) {
      timer?.cancel();
      Navigator.pop(context);
      return;
    }
    if (next < 0) return;
    setState(() {
      index = next;
      _start();
    });
  }

  Future<void> _act(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    _playback();
    try {
      await work();
    } catch (_) {
      if (mounted) setState(() => error = 'Không thể thực hiện. Hãy thử lại.');
    } finally {
      if (mounted) {
        setState(() => busy = false);
        _playback();
      }
    }
  }

  void _react(String selected) => _act(() async {
    reactionRevision++;
    final next = selected == emoji ? '' : selected;
    await widget.api.request(
      next.isEmpty ? 'DELETE' : 'PUT',
      '/api/stories/$id/like',
      next.isEmpty ? null : {'emoji': next},
    );
    if (mounted) setState(() => emoji = next);
  });

  void _sendReply() {
    final message = reply.text.trim();
    if (message.isEmpty || own) return;
    _act(() async {
      final room = object(
        await widget.api.request('POST', '/api/conversations/direct', {
          'username': story['author'],
        }),
      );
      if (!mounted) return;
      final roomId = room['id'];
      if (roomId is! num) throw const ApiError('Không mở được hội thoại.');
      final sent = object(
        await widget.api.request('POST', '/api/conversations/$roomId/messages', {
          'text':
              '↪️ Trả lời Story (${displayDateTime(story['createdAt'])})\n$message',
          'clientId': replyClientId ??= ChatLocalState.clientId(),
        }),
      );
      if (!mounted) return;
      if (sent['id'] is! num) {
        throw const ApiError('Chưa xác nhận gửi phản hồi.');
      }
      Navigator.pop(context);
      widget.onConversation?.call(room);
    });
  }

  void _shareStory() => _act(() async {
    final text = story['text']?.toString().trim() ?? '';
    final url = media['url']?.toString() ?? '';
    final content = text.isNotEmpty ? text : url;
    if (content.isEmpty) {
      throw const ApiError('Không có nội dung Story để chia sẻ.');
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
      if (mounted) setState(() => error = 'Đã sao chép nội dung Story.');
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
    if (mounted) setState(() => error = 'Đã gửi báo cáo Story.');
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
    if (mounted) setState(() => error = 'Đã thêm vào Tin nổi bật.');
  });

  @override
  void dispose() {
    replyFocus.removeListener(_playback);
    replyFocus.dispose();
    reply.dispose();
    revision++;
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    video?.removeListener(_videoProgress);
    video?.dispose();
    super.dispose();
  }

  Widget _content() {
    if (isVideo) {
      final v = video;
      if (failed) {
        return const Center(
          child: Text(
            'Không thể phát video.',
            style: TextStyle(color: Colors.white),
          ),
        );
      }
      if (v == null || !v.value.isInitialized) {
        return const Center(child: CircularProgressIndicator());
      }
      return Center(
        child: AspectRatio(
          aspectRatio: v.value.aspectRatio,
          child: VideoPlayer(v),
        ),
      );
    }
    if (media.isNotEmpty) {
      return AttachmentView(key: ValueKey(id), attachment: media);
    }
    return Container(
      key: const ValueKey('feed-text-story-viewer'),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(30),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors:
              storyBackgrounds[story['background']?.toString() ?? 'berry'] ??
              storyBackgrounds['berry']!,
        ),
      ),
      child: SingleChildScrollView(
        child: Text(
          story['text']?.toString() ?? '',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    backgroundColor: Colors.black,
    child: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Row(
              children: [
                for (var i = 0; i < widget.stories.length; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: LinearProgressIndicator(
                        key: i == index
                            ? const ValueKey('story-active-progress')
                            : null,
                        value: i < index
                            ? 1
                            : i == index
                            ? progress
                            : 0,
                        backgroundColor: Colors.white30,
                        color: Colors.white,
                        minHeight: 3,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Row(
            children: [
              const SizedBox(width: 12),
              UserAvatar(
                name:
                    story['authorDisplayName']?.toString() ??
                    story['author'].toString(),
                username: story['author']?.toString(),
                size: 40,
                fetchProfileImage: !widget.api.isDemo,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: InkWell(
                  key: const ValueKey('story-author-profile'),
                  onTap: () {
                    final author = story['author'].toString();
                    Navigator.pop(context);
                    widget.onProfile(author);
                  },
                  child: Text(
                    story['authorDisplayName']?.toString() ??
                        story['author'].toString(),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('story-pause'),
                tooltip: paused ? 'Tiếp tục' : 'Tạm dừng',
                color: Colors.white,
                onPressed: () {
                  setState(() => paused = !paused);
                  _playback();
                },
                icon: Icon(paused ? Icons.play_arrow : Icons.pause),
              ),
              PopupMenuButton<String>(
                key: const ValueKey('story-owner-menu'),
                iconColor: Colors.white,
                enabled: !busy,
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
                  const PopupMenuItem(
                    value: 'share',
                    child: Text('Chia sẻ Story'),
                  ),
                  if (!widget.highlightMode && own) ...const [
                    PopupMenuItem(value: 'views', child: Text('Người đã xem')),
                    PopupMenuItem(
                      value: 'highlight',
                      child: Text('Thêm vào Tin nổi bật'),
                    ),
                    PopupMenuItem(value: 'delete', child: Text('Xóa story')),
                  ] else if (!widget.highlightMode)
                    const PopupMenuItem(
                      value: 'report',
                      child: Text('Báo cáo Story'),
                    ),
                ],
              ),
              IconButton(
                key: const ValueKey('feed-story-viewer-close'),
                tooltip: 'Đóng',
                color: Colors.white,
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                _content(),
                if (index > 0)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: IconButton(
                      tooltip: 'Story trước',
                      onPressed: () => _move(-1),
                      color: Colors.white,
                      icon: const Icon(Icons.chevron_left, size: 36),
                    ),
                  ),
                if (index < widget.stories.length - 1)
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      tooltip: 'Story tiếp theo',
                      onPressed: () => _move(1),
                      color: Colors.white,
                      icon: const Icon(Icons.chevron_right, size: 36),
                    ),
                  ),
              ],
            ),
          ),
          if (error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(error, style: const TextStyle(color: Colors.white)),
            ),
          if (!own && !widget.highlightMode)
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                for (final item in ['👍', '❤️', '😂', '😮', '😢', '😡'])
                  TextButton(
                    key: ValueKey('story-reaction-$item'),
                    onPressed: busy ? null : () => _react(item),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(42, 42),
                      padding: const EdgeInsets.all(4),
                      backgroundColor: emoji == item ? Colors.white30 : null,
                    ),
                    child: Text(item, style: const TextStyle(fontSize: 22)),
                  ),
              ],
            ),
          if (!own && !widget.highlightMode)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: reply,
                      focusNode: replyFocus,
                      enabled: !busy,
                      onChanged: (_) => replyClientId = null,
                      style: const TextStyle(color: Colors.white),
                      decoration: const InputDecoration(
                        hintText: 'Trả lời Story...',
                        hintStyle: TextStyle(color: Colors.white70),
                        filled: true,
                        fillColor: Colors.white12,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('story-reply-send'),
                    tooltip: 'Gửi',
                    color: Colors.white,
                    onPressed: busy ? null : _sendReply,
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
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
    title: const Text('Thêm vào Tin nổi bật'),
    content: TextField(
      controller: controller,
      maxLength: 80,
      decoration: const InputDecoration(hintText: 'Tiêu đề'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(
        onPressed: () {
          if (controller.text.trim().isNotEmpty) {
            Navigator.pop(context, controller.text.trim());
          }
        },
        child: const Text('Lưu'),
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
      if (mounted) setState(() => error = 'Không thể tải lượt xem.');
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
            '$total người đã xem',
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
              child: Text('$error Thử lại'),
            ),
          if (next != null && !loading && error.isEmpty)
            TextButton(
              onPressed: () => _load(append: true),
              child: const Text('Tải thêm'),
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
    title: const Text('Báo cáo Story'),
    content: TextField(
      controller: controller,
      minLines: 3,
      maxLines: 5,
      maxLength: 500,
      onChanged: (_) => setState(() {}),
      decoration: const InputDecoration(
        hintText: 'Lý do báo cáo (5–500 ký tự)',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(
        onPressed: valid
            ? () => Navigator.pop(context, controller.text.trim())
            : null,
        child: const Text('Gửi báo cáo'),
      ),
    ],
  );
}
