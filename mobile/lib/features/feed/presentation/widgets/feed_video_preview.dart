import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../media/media.dart';

/// Feed previews use a small shared decoder budget. Fullscreen playback is
/// separate; queued previews show the existing play affordance without a player.
class FeedVideoPreview extends StatefulWidget {
  const FeedVideoPreview({
    super.key,
    required this.url,
    this.createVideoController,
  });
  final String url;
  final VideoPlayerController Function(Uri)? createVideoController;

  @override
  State<FeedVideoPreview> createState() => _FeedVideoPreviewState();
}

class _FeedVideoPreviewState extends State<FeedVideoPreview> {
  static const _maxPlayers = 3;
  static int _active = 0;
  static final _waiting = <_FeedVideoPreviewState>[];
  VideoPlayerController? _video;
  bool _ready = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _waiting.add(this);
    scheduleMicrotask(_drain);
  }

  static void _drain() {
    while (_active < _maxPlayers && _waiting.isNotEmpty) {
      final next = _waiting.removeAt(0);
      if (!next.mounted) continue;
      final uri = Uri.tryParse(next.widget.url);
      if (uri == null || !const {'http', 'https'}.contains(uri.scheme)) {
        next.setState(() => next._failed = true);
        continue;
      }
      _active++;
      unawaited(next._initialize(uri));
    }
  }

  Future<void> _initialize(Uri uri) async {
    try {
      final video =
          widget.createVideoController?.call(uri) ??
          VideoPlayerController.networkUrl(uri);
      _video = video;
      await video.initialize();
      if (!mounted || !identical(_video, video)) return;
      setState(() => _ready = true);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
      // Dispose only if this state still owns the slot.
      final video = _video;
      if (video != null) {
        _video = null;
        await _release(video);
      } else if (mounted) {
        _active--;
        scheduleMicrotask(_drain);
      }
    }
  }

  static Future<void> _release(VideoPlayerController video) async {
    try {
      await video.dispose();
    } catch (_) {
      // A failed platform disposal must not permanently consume a preview slot.
    } finally {
      _active--;
      scheduleMicrotask(_drain);
    }
  }

  @override
  void dispose() {
    _waiting.remove(this);
    final video = _video;
    _video = null;
    if (video != null) unawaited(_release(video));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final video = _video;
    final value = video?.value;
    return AspectRatio(
      // Keep feed layout stable while loading or waiting for a decoder.
      aspectRatio: 16 / 9,
      child: ColoredBox(
        color: Colors.black,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (_ready && video != null && value != null)
              Positioned.fill(
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: SizedBox(
                    width: value.size.width,
                    height: value.size.height,
                    child: VideoPlayer(video),
                  ),
                ),
              ),
            CircleAvatar(
              key: const ValueKey('feed-video-preview-badge'),
              radius: 22,
              backgroundColor: Colors.black54,
              child: AppIcon(
                _failed ? LucideIcons.videoOff : LucideIcons.play,
                color: Colors.white,
              ),
            ),
            if (_ready && value != null)
              Positioned(
                right: SocoTokens.space2,
                bottom: SocoTokens.space2,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SocoTokens.space2,
                      vertical: 2,
                    ),
                    child: Text(
                      videoTime(value.duration),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: SocoTokens.caption,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
