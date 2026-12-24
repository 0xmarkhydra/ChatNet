import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../localization.dart';
import '../../../state/app_providers.dart';
import '../../../widgets.dart';
import '../../../core/theme/sovo_hues.dart';

/// Inbox stories as stops on a flight path: "Đăng tin" plus one stop per
/// author. Sits on the chat scene, so its colours do not follow dark mode.
class InboxStoriesStrip extends ConsumerStatefulWidget {
  const InboxStoriesStrip({super.key, required this.onOpen});

  final VoidCallback onOpen;

  static const height = 136.0;

  /// Vertical offset of the path at [x] on a strip [width] wide.
  static double arc(double x, double width) {
    final t = ((x + 10) / (width + 20)).clamp(0.0, 1.0);
    return 60 - 92 * t * (1 - t);
  }

  @override
  ConsumerState<InboxStoriesStrip> createState() => _InboxStoriesStripState();
}

class _InboxStoriesStripState extends ConsumerState<InboxStoriesStrip> {
  static const _ring = 62.0;
  static const _step = 76.0;
  static const _lead = 6.0;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stories = ref.watch(storiesProvider).value ?? const [];
    final statuses = ref.watch(avatarStoryStatusesProvider);
    final authors = <String, String>{};
    final now = DateTime.now();
    for (final story in stories) {
      // Hide authors whose only stories have expired since the list loaded.
      final expiry = DateTime.tryParse(story.expiresAt);
      if (expiry != null && !expiry.isAfter(now)) continue;
      authors.putIfAbsent(
        story.author,
        () => story.authorDisplayName ?? story.author,
      );
    }
    final entries = authors.entries.toList();
    return SizedBox(
      key: const ValueKey('inbox-stories-strip'),
      height: InboxStoriesStrip.height,
      child: LayoutBuilder(
        builder: (context, box) => CustomPaint(
          painter: FlightPathPainter(
            (size) => Path()
              ..moveTo(-10, 60)
              ..quadraticBezierTo(size.width / 2, 14, size.width + 10, 60),
            color: SovoHues.whiteAB3,
          ),
          child: ListView.builder(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: _lead),
            itemExtent: _step,
            itemCount: entries.length + 1,
            itemBuilder: (context, index) {
              final entry = index == 0 ? null : entries[index - 1];
              final stop = _stop(
                key: entry == null
                    ? const ValueKey('inbox-story-add')
                    : ValueKey('inbox-story-${entry.key}'),
                label: entry?.value ?? tr(context, 'feed.createStory'),
                child: entry == null
                    ? const _AddStop(size: _ring)
                    : UserAvatar(
                        name: entry.value,
                        username: entry.key,
                        size: _ring - 6,
                        circular: true,
                        showShadow: false,
                        storyStatus:
                            statuses[entry.key] ?? AvatarStoryStatus.none,
                        fetchProfileImage: false,
                      ),
              );
              return AnimatedBuilder(
                animation: _scroll,
                child: stop,
                builder: (context, child) {
                  final offset = _scroll.hasClients ? _scroll.offset : 0.0;
                  final x = _lead + _step * (index + .5) - offset;
                  return Padding(
                    padding: EdgeInsets.only(
                      top: (InboxStoriesStrip.arc(x, box.maxWidth) - _ring / 2)
                          .clamp(0.0, _ring),
                    ),
                    child: child,
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _stop({
    required Key key,
    required String label,
    required Widget child,
  }) => Align(
    alignment: Alignment.topCenter,
    child: InkWell(
      key: key,
      onTap: widget.onOpen,
      borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
      child: SizedBox(
        width: 74,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: _ring,
              child: Center(child: child),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: SocoTokens.caption,
                height: 1.25,
                fontWeight: FontWeight.w600,
                color: SkyColors.ink,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _AddStop extends StatelessWidget {
  const _AddStop({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: FlightPathPainter(
      (size) => Path()..addOval((Offset.zero & size).deflate(1)),
    ),
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: SkyColors.glassStrong,
      ),
      child: const AppIcon(LucideIcons.plus, color: SkyColors.ink, size: 24),
    ),
  );
}
