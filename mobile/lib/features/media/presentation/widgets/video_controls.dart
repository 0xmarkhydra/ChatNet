import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';

String videoTime(Duration time) =>
    '${time.inMinutes}:${(time.inSeconds % 60).toString().padLeft(2, '0')}';

class VideoControls extends StatelessWidget {
  const VideoControls({
    super.key,
    required this.video,
    required this.onInteraction,
  });

  final VideoPlayerController video;
  final VoidCallback onInteraction;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: video,
      builder: (context, value, _) {
        final style = IconButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          minimumSize: const Size.square(SocoTokens.touch),
        );
        return Row(
          children: [
            IconButton(
              tooltip: tr(
                context,
                value.isPlaying ? 'media.pause' : 'media.play',
              ),
              onPressed: () {
                onInteraction();
                value.isPlaying ? video.pause() : video.play();
              },
              icon: AppIcon(
                value.isPlaying ? LucideIcons.pause : LucideIcons.play,
              ),
              style: style,
            ),
            Text(
              '${videoTime(value.position)} / ${videoTime(value.duration)}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: SocoTokens.caption,
              ),
            ),
            const SizedBox(width: SocoTokens.space2),
            Expanded(
              child: VideoProgressIndicator(
                video,
                allowScrubbing: true,
                colors: const VideoProgressColors(
                  playedColor: Colors.white,
                  bufferedColor: Colors.white38,
                  backgroundColor: Colors.white24,
                ),
              ),
            ),
            IconButton(
              tooltip: tr(
                context,
                value.volume == 0 ? 'media.unmute' : 'media.mute',
              ),
              icon: AppIcon(
                value.volume == 0 ? LucideIcons.volumeX : LucideIcons.volume2,
              ),
              style: style,
              onPressed: () {
                onInteraction();
                video.setVolume(value.volume == 0 ? 1 : 0);
              },
            ),
          ],
        );
      },
    );
  }
}
